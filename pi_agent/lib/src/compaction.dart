/// Context compaction utilities.
library;

import 'dart:async';
import 'dart:convert';

import 'types.dart';
import 'agent_loop.dart';
import 'conversion.dart' as conversion;
import 'llm_client.dart';

/// Default compaction settings.
const CompactionSettings defaultCompactionSettings = CompactionSettings();

/// Characters budgeted for one image block in the chars/4 estimate.
///
/// Upstream's `ESTIMATED_IMAGE_CHARS` (`compaction.ts`): image payloads are
/// not decoded, so a fixed size stands in for the tokens the provider bills.
const int _estimatedImageChars = 4800;

/// Calculates context tokens from a [Usage] object.
///
/// Port of `calculateContextTokens` in `compaction.ts`: cache reads and writes
/// are part of the context a provider bills and are counted when the upstream
/// summary field is absent — dropping them under-reports a cached conversation
/// and delays compaction until the context window overflows.
///
/// Upstream short-circuits on `usage.totalTokens` when the provider reports a
/// total. That short-circuit is intentionally omitted here: the Dart [Usage]
/// type does not model a `totalTokens` field, so the component sum is the only
/// available count. If a provider ever populates a total that differs from the
/// component sum, the two implementations would disagree.
int calculateContextTokens(Usage usage) =>
    usage.inputTokens +
    usage.outputTokens +
    (usage.cacheReadInputTokens ?? 0) +
    (usage.cacheCreationInputTokens ?? 0);

/// Returns [message]'s usage when it is a valid context anchor.
///
/// Port of `getAssistantUsage` in `compaction.ts`: an assistant message that
/// aborted, failed, or reported all-zero usage carries no trustworthy context
/// size, so it never anchors the estimate.
Usage? _getAssistantUsage(AgentMessage message) {
  if (message is! AssistantMessage) return null;
  final usage = message.usage;
  if (usage == null) return null;
  if (message.stopReason == StopReason.aborted ||
      message.stopReason == StopReason.error) {
    return null;
  }
  return calculateContextTokens(usage) > 0 ? usage : null;
}

/// Finds the last valid assistant message usage in session [entries].
///
/// Port of `getLastAssistantUsage` in `compaction.ts`.
Usage? getLastAssistantUsage(List<SessionTreeEntry> entries) {
  for (var i = entries.length - 1; i >= 0; i--) {
    final entry = entries[i];
    if (entry is MessageEntry) {
      final usage = _getAssistantUsage(entry.message);
      if (usage != null) return usage;
    }
  }
  return null;
}

/// A context-size estimate anchored on the last usage the provider reported.
///
/// Port of `ContextUsageEstimate` in `compaction.ts`: [tokens] is
/// [usageTokens] (the anchor's billed size) plus [trailingTokens] (the chars/4
/// estimate of everything after it), so a conversation with a real usage
/// reading is not re-estimated from scratch.
class ContextUsageEstimate {
  /// Total estimated context tokens.
  final int tokens;

  /// Tokens reported by the anchor usage, zero when there is no anchor.
  final int usageTokens;

  /// Tokens estimated for the messages after the anchor.
  final int trailingTokens;

  /// Index of the anchor message, or null when no usage anchored the estimate.
  final int? lastUsageIndex;

  /// Creates a context usage estimate.
  const ContextUsageEstimate({
    required this.tokens,
    required this.usageTokens,
    required this.trailingTokens,
    required this.lastUsageIndex,
  });
}

/// Estimates context tokens from a list of messages.
///
/// Port of `estimateContextTokens` in `compaction.ts`: the last valid
/// assistant usage anchors the count and only the messages after it are
/// estimated with the chars/4 heuristic.
ContextUsageEstimate estimateContextTokens(List<AgentMessage> messages) {
  var lastUsageIndex = -1;
  for (var i = messages.length - 1; i >= 0; i--) {
    if (_getAssistantUsage(messages[i]) != null) {
      lastUsageIndex = i;
      break;
    }
  }

  if (lastUsageIndex < 0) {
    var estimated = 0;
    for (final message in messages) {
      estimated += estimateTokens(message);
    }
    return ContextUsageEstimate(
      tokens: estimated,
      usageTokens: 0,
      trailingTokens: estimated,
      lastUsageIndex: null,
    );
  }

  final usageTokens =
      calculateContextTokens(_getAssistantUsage(messages[lastUsageIndex])!);
  var trailingTokens = 0;
  for (var i = lastUsageIndex + 1; i < messages.length; i++) {
    trailingTokens += estimateTokens(messages[i]);
  }

  return ContextUsageEstimate(
    tokens: usageTokens + trailingTokens,
    usageTokens: usageTokens,
    trailingTokens: trailingTokens,
    lastUsageIndex: lastUsageIndex,
  );
}

/// Checks if compaction should be triggered at [contextTokens].
///
/// Port of `shouldCompact` in `compaction.ts`: the threshold is the context
/// window minus the tokens reserved for the response to come.
bool shouldCompact(
  int contextTokens,
  int contextWindow, {
  CompactionSettings settings = defaultCompactionSettings,
}) {
  if (!settings.enabled) return false;
  return contextTokens > contextWindow - settings.reserveTokens;
}

/// Sums the characters [content] contributes to the token estimate.
///
/// Port of `estimateTextAndImageContentChars` in `compaction.ts`: text blocks
/// count their length and an image block counts a fixed
/// [_estimatedImageChars], because the payload is neither decoded nor sent as
/// text.
int _estimateContentChars(List<ContentBlock> content) {
  var chars = 0;
  for (final block in content) {
    switch (block) {
      case TextBlock(:final text):
        chars += text.length;
      case ImageBlock():
        chars += _estimatedImageChars;
    }
  }
  return chars;
}

/// Estimates the token count for one [message] with a chars/4 heuristic.
///
/// Port of `estimateTokens` in `compaction.ts`. The estimate is deliberately
/// conservative (it overestimates) so a cut point is chosen before the context
/// window overflows. An assistant message counts thinking text and tool-call
/// argument JSON, not only visible text; its own `usage` is ignored here
/// because the caller anchors on it separately.
///
/// Upstream also handles `system`, `bashExecution`, `branchSummary`, and
/// `compactionSummary` variants. The Dart [AgentMessage] union has no
/// `system`/`bashExecution` variants, so those cases are not applicable.
/// Branch and compaction summaries are modeled as [CustomMessage] (see
/// [_entryContextMessages], which builds them with `display` set to the raw
/// summary text), so `display.length` here matches upstream's `summary.length`.
int estimateTokens(AgentMessage message) {
  final chars = switch (message) {
    UserMessage(:final content) => _estimateContentChars(content),
    ToolResultMessage(:final content) => _estimateContentChars(content),
    CustomMessage(:final display) => display.length,
    AssistantMessage(:final content) => content.fold<int>(0, (sum, block) {
        return sum +
            switch (block) {
              TextBlock(:final text) => text.length,
              ThinkingBlock(:final text) => text.length,
              ToolCallBlock(:final name, :final arguments) =>
                name.length + jsonEncode(arguments).length,
              _ => 0,
            };
      }),
  };
  return (chars / 4).ceil();
}

/// The entry an earlier compaction or branch summary keeps as its first entry.
///
/// Port of `CutPointResult` in `compaction.ts`: [firstKeptEntryIndex] is the
/// entry index to start keeping from, and a cut inside a turn also names the
/// entry that starts that turn so the summary knows the prefix belongs to the
/// turn it splits.
class CutPointResult {
  /// Index of the first entry to keep.
  final int firstKeptEntryIndex;

  /// Index of the entry that starts the turn being split, or -1.
  final int turnStartIndex;

  /// Whether this cut splits a turn (the cut point is not a turn start).
  final bool isSplitTurn;

  /// Creates a cut point result.
  const CutPointResult({
    required this.firstKeptEntryIndex,
    required this.turnStartIndex,
    required this.isSplitTurn,
  });
}

/// The messages [entry] contributes to the LLM context.
///
/// Port of `sessionEntryToContextMessages` in `session-manager.ts`. A message
/// entry contributes its message, a custom message entry contributes the
/// message it carries, and a branch summary or compaction entry contributes its
/// summary. Every other entry (model change, thinking level, label, plain
/// custom) is display/state only and contributes nothing.
List<AgentMessage> _entryContextMessages(SessionTreeEntry entry) {
  switch (entry) {
    case MessageEntry(:final message):
      return [message];
    case CustomMessageEntry(:final content):
      return [content];
    case BranchSummaryEntry(:final summary):
      return [
        CustomMessage(type: 'branchSummary', display: summary, data: const {}),
      ];
    case CompactionEntry(:final summary, :final tokensBefore):
      return [
        CustomMessage(
          type: 'compactionSummary',
          display: summary,
          data: {'tokensBefore': tokensBefore},
        ),
      ];
    default:
      return const [];
  }
}

/// Whether a message may be cut at: user-like and assistant messages, never a
/// tool result (it must follow its tool call).
bool _isCutPointMessage(AgentMessage message) => message is! ToolResultMessage;

/// Whether a message starts a turn: a user-like message, never an assistant or
/// a tool result.
bool _isTurnStartMessage(AgentMessage message) => switch (message) {
      UserMessage() => true,
      CustomMessage() => true,
      _ => false,
    };

/// Whether [entry] starts a turn. A compaction entry never does — its summary
/// is a checkpoint, not user input.
bool _isTurnStartEntry(SessionTreeEntry entry) {
  if (entry is CompactionEntry) return false;
  return _entryContextMessages(entry).any(_isTurnStartMessage);
}

/// Finds the valid cut points in `entries[startIndex, endIndex)`.
List<int> _findValidCutPoints(
  List<SessionTreeEntry> entries,
  int startIndex,
  int endIndex,
) {
  final cutPoints = <int>[];
  for (var i = startIndex; i < endIndex; i++) {
    final entry = entries[i];
    if (entry is CompactionEntry) continue;
    if (_entryContextMessages(entry).any(_isCutPointMessage)) {
      cutPoints.add(i);
    }
  }
  return cutPoints;
}

/// Finds the entry that starts the turn containing [entryIndex].
///
/// Port of `findTurnStartIndex` in `compaction.ts`. Returns -1 when no turn
/// start exists in `[startIndex, entryIndex]`.
int findTurnStartIndex(
  List<SessionTreeEntry> entries,
  int entryIndex,
  int startIndex,
) {
  for (var i = entryIndex; i >= startIndex; i--) {
    if (_isTurnStartEntry(entries[i])) return i;
  }
  return -1;
}

/// Finds the cut point in `entries[startIndex, endIndex)` that keeps
/// approximately [keepRecentTokens] recent tokens.
///
/// Port of `findCutPoint` in `compaction.ts`. It walks backwards from newest,
/// accumulating each entry's estimated context size, and stops at the first
/// valid cut point that reaches the budget. Tool results are never cut points,
/// so an assistant message with tool calls keeps its results. A cut that lands
/// on a non-turn-start entry reports the turn it splits through
/// [CutPointResult.turnStartIndex] and [CutPointResult.isSplitTurn].
CutPointResult findCutPoint(
  List<SessionTreeEntry> entries,
  int startIndex,
  int endIndex,
  int keepRecentTokens,
) {
  final cutPoints = _findValidCutPoints(entries, startIndex, endIndex);

  if (cutPoints.isEmpty) {
    return CutPointResult(
      firstKeptEntryIndex: startIndex,
      turnStartIndex: -1,
      isSplitTurn: false,
    );
  }

  var accumulatedTokens = 0;
  var cutIndex = cutPoints.first;

  for (var i = endIndex - 1; i >= startIndex; i--) {
    final messageTokens = _entryContextMessages(
      entries[i],
    ).fold<int>(0, (sum, message) => sum + estimateTokens(message));
    if (messageTokens == 0) continue;
    accumulatedTokens += messageTokens;

    if (accumulatedTokens >= keepRecentTokens) {
      // Prefer the closest valid cut point at or after this entry. If trailing
      // tool results exceed the budget by themselves, keep their preceding
      // assistant tool call instead of falling back to the first message.
      cutIndex =
          cutPoints.where((point) => point >= i).firstOrNull ?? cutPoints.last;
      break;
    }
  }

  // Include adjacent metadata entries that do not affect context, so the kept
  // range starts on a meaningful entry. Stop at a compaction boundary or any
  // entry that is context-visible.
  while (cutIndex > startIndex) {
    final prevEntry = entries[cutIndex - 1];
    if (prevEntry is CompactionEntry ||
        _entryContextMessages(prevEntry).isNotEmpty) {
      break;
    }
    cutIndex--;
  }

  final startsTurn = _isTurnStartEntry(entries[cutIndex]);
  final turnStartIndex =
      startsTurn ? -1 : findTurnStartIndex(entries, cutIndex, startIndex);

  return CutPointResult(
    firstKeptEntryIndex: cutIndex,
    turnStartIndex: turnStartIndex,
    isSplitTurn: !startsTurn && turnStartIndex != -1,
  );
}

/// Serializes messages to text for summarization.
String serializeConversation(List<AgentMessage> messages) {
  final buffer = StringBuffer();
  for (final msg in messages) {
    final role = switch (msg) {
      UserMessage() => 'User',
      AssistantMessage() => 'Assistant',
      ToolResultMessage() => 'Tool',
      CustomMessage() => 'System',
    };
    final text = switch (msg) {
      UserMessage(:final content) =>
        content.whereType<TextBlock>().map((b) => b.text).join(),
      AssistantMessage(:final content) =>
        content.whereType<TextBlock>().map((b) => b.text).join(),
      ToolResultMessage(:final content) =>
        content.whereType<TextBlock>().map((b) => b.text).join(),
      CustomMessage(:final display) => display,
    };
    buffer.writeln('$role: $text');
    buffer.writeln();
  }
  return buffer.toString();
}

/// Prepares compaction by identifying the cut point and categorizing entries.
///
/// [keepTokens] is the recent window to keep. A caller that also knows the
/// context-visible end of the branch passes it as [endIndex], exactly as
/// upstream's `prepareCompaction` does.
CompactionPreparation prepareCompaction(
  List<SessionTreeEntry> entries,
  int keepTokens, {
  int startIndex = 0,
  int? endIndex,
  String? previousSummary,
}) {
  final cut = findCutPoint(
    entries,
    startIndex,
    endIndex ?? entries.length,
    keepTokens,
  );
  final cutIndex = cut.firstKeptEntryIndex;
  final tokensCut = cutIndex <= startIndex
      ? 0
      : entries
          .sublist(startIndex, cutIndex)
          .fold<int>(0, (sum, entry) => sum + _entryTokens(entry));

  return CompactionPreparation(
    cutIndex: cutIndex,
    tokensCut: tokensCut,
    keptEntries: entries.sublist(cutIndex),
    cutEntries: entries.sublist(0, cutIndex),
    previousSummary: previousSummary,
  );
}

/// Sums the estimated tokens [entry] contributes to the context.
int _entryTokens(SessionTreeEntry entry) => _entryContextMessages(
      entry,
    ).fold<int>(0, (sum, message) => sum + estimateTokens(message));

/// Runs full compaction: find cut point, generate summary, return result.
///
/// The entries before the cut point are summarized by [model] through
/// [loopStreamFn] — the same canonical summarization path
/// [summarizeMessagesWithUsage] provides for the durable conversation harness,
/// so the two compaction entry points cannot diverge semantically.
///
/// A [previousSummary] switches the request to the update prompt and is
/// carried in `<previous-summary>` tags; [customInstructions] is appended as an
/// additional focus.
///
/// When [loopStreamFn] is the default [streamLLM] and [apiKey] is null, a
/// [getApiKey] callback — called with [Model.provider] — is used to resolve the
/// credential, the same way [Conversation.compact] does, so both entry points
/// share one credential story.
///
/// Throws a [StateError] when there is nothing to summarize — no entries fall
/// before the cut point — or when the model response cannot be persisted as a
/// summary: a provider error, an aborted request, a response capped at the
/// token limit, a response that attempted a tool call, or one whose text is
/// empty.
Future<CompactionResult> compact(
  List<SessionTreeEntry> entries,
  Model model, {
  LoopStreamFn loopStreamFn = streamLLM,
  String? apiKey,
  Future<String?> Function(String provider)? getApiKey,
  CompactionSettings? settings,
  String? customInstructions,
  String? previousSummary,
  Completer<void>? abortSignal,
}) async {
  settings ??= defaultCompactionSettings;
  final preparation = prepareCompaction(
    entries,
    settings.keepRecentTokens,
    previousSummary: previousSummary,
  );

  final messages = preparation.cutEntries
      .whereType<MessageEntry>()
      .map((e) => e.message)
      .toList();

  // Nothing before the cut point: a zero-work call must not be persisted as a
  // checkpoint. `Conversation.compact` returns `false` for this case; the
  // exported `compact()` throws, because an empty summary is otherwise
  // indistinguishable from a finished one and gets written into the session
  // log permanently.
  if (messages.isEmpty) {
    throw StateError('Compaction found nothing to summarize: no entries '
        'fall before the cut point');
  }

  final summarized = await summarizeMessagesWithUsage(
    messages,
    model,
    loopStreamFn: loopStreamFn,
    apiKey: apiKey ?? await getApiKey?.call(model.provider),
    customInstructions: customInstructions,
    previousSummary: preparation.previousSummary,
    abortSignal: abortSignal,
  );

  final firstKeptEntryId = preparation.keptEntries.isNotEmpty
      ? preparation.keptEntries.first.id
      : '';

  return CompactionResult(
    summary: summarized.text,
    firstKeptEntryId: firstKeptEntryId,
    tokensBefore: preparation.tokensCut,
    usage: summarized.usage,
  );
}

/// System prompt for a summarization request ([SUMMARIZATION_SYSTEM_PROMPT]).
const String summarizationSystemPrompt =
    'You are a context summarization assistant. Your task is to read a '
    'conversation between a user and an AI assistant, then produce a '
    'structured summary following the exact format specified.\n\n'
    'Do NOT continue the conversation. Do NOT respond to any questions in the '
    'conversation. ONLY output the structured summary.';

/// Instructions for an initial compaction summary ([SUMMARIZATION_PROMPT]).
const String defaultCompactionInstructions = '''
The messages above are a conversation to summarize. Create a structured context checkpoint summary that another LLM will use to continue the work.

Use this EXACT format:

## Goal
[What is the user trying to accomplish? Can be multiple items if the session covers different tasks.]

## Constraints & Preferences
- [Any constraints, preferences, or requirements mentioned by user]
- [Or "(none)" if none were mentioned]

## Progress
### Done
- [x] [Completed tasks/changes]

### In Progress
- [ ] [Current work]

### Blocked
- [Issues preventing progress, if any]

## Key Decisions
- **[Decision]**: [Brief rationale]

## Next Steps
1. [Ordered list of what should happen next]

## Critical Context
- [Any data, examples, or references needed to continue]
- [Or "(none)" if not applicable]

Keep each section concise. Preserve exact file paths, function names, and error messages.''';

/// Instructions for updating an existing summary ([UPDATE_SUMMARIZATION_PROMPT]).
const String updateCompactionInstructions = '''
The messages above are NEW conversation messages to incorporate into the existing summary provided in <previous-summary> tags.

Update the existing structured summary with new information. RULES:
- PRESERVE all existing information from the previous summary
- ADD new progress, decisions, and context from the new messages
- UPDATE the Progress section: move items from "In Progress" to "Done" when completed
- UPDATE "Next Steps" based on what was accomplished
- PRESERVE exact file paths, function names, and error messages
- If something is no longer relevant, you may remove it

Use this EXACT format:

## Goal
[Preserve existing goals, add new ones if the task expanded]

## Constraints & Preferences
- [Preserve existing, add new ones discovered]

## Progress
### Done
- [x] [Include previously done items AND newly completed items]

### In Progress
- [ ] [Current work - update based on progress]

### Blocked
- [Current blockers - remove if resolved]

## Key Decisions
- **[Decision]**: [Brief rationale] (preserve all previous, add new)

## Next Steps
1. [Update based on current state]

## Critical Context
- [Preserve important context, add new if needed]

Keep each section concise. Preserve exact file paths, function names, and error messages.''';

/// A generated summary plus the token usage of the request that produced it.
class SummaryResult {
  /// The summary text.
  final String text;

  /// Usage reported by the summarizing response, when the provider sent any.
  final Usage? usage;

  /// Creates a summary result.
  const SummaryResult({required this.text, this.usage});
}

/// Returns a diagnostic when a summarization [response] cannot be persisted.
///
/// A response that failed at the provider, was aborted, or hit the token cap
/// carries no trustworthy summary: the text is either absent or a partial
/// generation, so persisting it as a checkpoint would silently lie about the
/// context ([summarizationFailure]).
String? summarizationFailure(AssistantMessage response) {
  switch (response.stopReason) {
    case StopReason.error:
      return 'Summarization failed: ${response.errorMessage ?? 'Unknown error'}';
    case StopReason.aborted:
      return 'Summarization aborted';
    case StopReason.maxTokens:
      return 'Summarization failed: generation hit the token cap and the '
          'summary is incomplete';
    default:
      return null;
  }
}

/// Summarizes [messages] into a compact context summary using [loopStreamFn].
///
/// Returns an empty string for an empty transcript. Throws a [StateError] for a
/// response [summarizationFailure] rejects, an empty-text response, or one that
/// attempted a tool call.
///
/// [customInstructions] is appended to the summarization instructions as an
/// additional focus; it does not replace them. (The parameter was previously
/// named `instructions`, which suggested replacement; no in-repo caller passed
/// it, and the exported symbol is renamed to match the lower layer and its
/// append semantics.)
Future<String> summarizeMessages(
  List<AgentMessage> messages,
  Model model, {
  required LoopStreamFn loopStreamFn,
  String? apiKey,
  String? customInstructions,
  String? previousSummary,
  Completer<void>? abortSignal,
}) async {
  final result = await summarizeMessagesWithUsage(
    messages,
    model,
    loopStreamFn: loopStreamFn,
    apiKey: apiKey,
    customInstructions: customInstructions,
    previousSummary: previousSummary,
    abortSignal: abortSignal,
  );
  return result.text;
}

/// Generates or updates a conversation summary and returns its usage.
///
/// The transcript is serialized into `<conversation>` tags and sent as a single
/// user prompt; a [previousSummary] is carried in `<previous-summary>` tags and
/// selects the update instructions. [customInstructions] is appended as
/// "Additional focus".
///
/// Returns an empty result for an empty transcript. Throws a [StateError] when
/// the response cannot be persisted as a summary — see
/// [summarizationFailure] — when it produced empty text, or when it attempted a
/// tool call. The stream must end with a terminal `MessageEnd` event (the
/// default [streamLLM] always does); an injector that emits only `MessageUpdate`
/// events, without a final `MessageEnd`, is rejected as "no response".
Future<SummaryResult> summarizeMessagesWithUsage(
  List<AgentMessage> messages,
  Model model, {
  required LoopStreamFn loopStreamFn,
  String? apiKey,
  String? previousSummary,
  String? customInstructions,
  Completer<void>? abortSignal,
}) async {
  if (messages.isEmpty) return const SummaryResult(text: '');

  var basePrompt = previousSummary == null
      ? defaultCompactionInstructions
      : updateCompactionInstructions;
  if (customInstructions != null && customInstructions.trim().isNotEmpty) {
    basePrompt = '$basePrompt\n\nAdditional focus: $customInstructions';
  }

  final transcript = serializeConversation(messages);
  final buffer =
      StringBuffer('<conversation>\n$transcript\n</conversation>\n\n');
  if (previousSummary != null) {
    buffer
        .write('<previous-summary>\n$previousSummary\n</previous-summary>\n\n');
  }
  buffer.write(basePrompt);

  final context = AgentContext(
    systemPrompt: summarizationSystemPrompt,
    messages: [UserMessage.text(buffer.toString())],
    tools: null,
  );
  final config = AgentLoopConfig(
    model: model,
    convertToLlm: conversion.convertToLlm,
  );

  AssistantMessage? response;
  await for (final event in loopStreamFn(
    context: context,
    config: config,
    apiKey: apiKey ?? '',
    abortSignal: abortSignal,
  )) {
    if (event case MessageEnd(message: final AssistantMessage message)) {
      response = message;
    }
  }

  if (response == null) {
    throw StateError('Summarization failed: the model produced no response');
  }
  final failure = summarizationFailure(response);
  if (failure != null) throw StateError(failure);
  if (response.toolCalls.isNotEmpty) {
    throw StateError('Summarization attempted to call a tool');
  }
  if (response.text.trim().isEmpty) {
    throw StateError('Summarization produced an empty summary');
  }

  return SummaryResult(text: response.text, usage: response.usage);
}
