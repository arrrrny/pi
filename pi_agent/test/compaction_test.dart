import 'dart:async';

import 'package:test/test.dart';
import 'package:pi/src/types.dart';
import 'package:pi/src/agent_loop.dart';
import 'package:pi/src/compaction.dart';

void main() {
  group('calculateContextTokens', () {
    test('sums input and output tokens', () {
      final usage = Usage(inputTokens: 100, outputTokens: 50);
      expect(calculateContextTokens(usage), 150);
    });
  });

  group('estimateContextTokens', () {
    test('estimates tokens from messages', () {
      final messages = [
        UserMessage.text('hello world'),
        AssistantMessage(content: [const TextBlock('hi there')]),
      ];
      final tokens = estimateContextTokens(messages);
      expect(tokens.tokens, greaterThan(0));
    });

    test('empty messages return zero', () {
      expect(estimateContextTokens([]).tokens, 0);
    });

    test('uses chars/4 heuristic', () {
      final text = 'a' * 40;
      final tokens = estimateContextTokens([UserMessage.text(text)]);
      expect(tokens.tokens, 10);
    });
  });

  group('shouldCompact', () {
    test('returns true when tokens exceed threshold', () {
      final messages = List.generate(
        100,
        (_) => UserMessage.text('a' * 1000),
      );
      expect(
        shouldCompact(
          estimateContextTokens(messages).tokens,
          10000,
          settings: const CompactionSettings(),
        ),
        isTrue,
      );
    });

    test('returns false when tokens within threshold', () {
      expect(
        shouldCompact(
            estimateContextTokens([UserMessage.text('short')]).tokens, 100000),
        isFalse,
      );
    });

    test('returns false when compaction disabled', () {
      final messages = List.generate(
        100,
        (_) => UserMessage.text('a' * 1000),
      );
      expect(
        shouldCompact(
          estimateContextTokens(messages).tokens,
          10000,
          settings: const CompactionSettings(enabled: false),
        ),
        isFalse,
      );
    });
  });

  group('findCutPoint', () {
    MessageEntry userEntry(int i, {int chars = 40}) => MessageEntry(
          id: 'e$i',
          parentId: i > 0 ? 'e${i - 1}' : '',
          timestamp: DateTime.now(),
          role: 'user',
          message: UserMessage.text('a' * chars),
        );

    test('finds a cut point on a message entry', () {
      final entries = [for (var i = 0; i < 10; i++) userEntry(i)];

      final cutPoint = findCutPoint(entries, 0, entries.length, 40);
      expect(entries[cutPoint.firstKeptEntryIndex], isA<MessageEntry>());
      expect(cutPoint.firstKeptEntryIndex, lessThan(entries.length));
    });

    test('keeps everything when the budget exceeds the whole range', () {
      final entries = [userEntry(0, chars: 4), userEntry(1, chars: 4)];

      final cutPoint = findCutPoint(entries, 0, entries.length, 100000);
      expect(cutPoint.firstKeptEntryIndex, 0);
      expect(cutPoint.turnStartIndex, -1);
      expect(cutPoint.isSplitTurn, isFalse);
    });

    test('returns startIndex when the range holds no valid cut point', () {
      final entries = <SessionTreeEntry>[
        ThinkingLevelChangeEntry(
          id: 'e0',
          parentId: '',
          timestamp: DateTime.now(),
          level: ThinkingLevel.high,
        ),
      ];

      final cutPoint = findCutPoint(entries, 0, entries.length, 1);
      expect(cutPoint.firstKeptEntryIndex, 0);
      expect(cutPoint.isSplitTurn, isFalse);
    });

    test('backs up over leading non-context metadata entries', () {
      final entries = <SessionTreeEntry>[
        ThinkingLevelChangeEntry(
          id: 'e0',
          parentId: '',
          timestamp: DateTime.now(),
          level: ThinkingLevel.high,
        ),
        userEntry(1, chars: 400),
      ];

      // The budget is reached at the message, but the metadata entry above it
      // contributes no context, so the kept range starts at it (upstream's
      // `findCutPoint` scan).
      final cutPoint = findCutPoint(entries, 0, entries.length, 100);
      expect(cutPoint.firstKeptEntryIndex, 0);
    });

    test('splits a turn when the cut lands on an assistant message', () {
      final entries = <SessionTreeEntry>[
        userEntry(0, chars: 40),
        MessageEntry(
          id: 'e1',
          parentId: 'e0',
          timestamp: DateTime.now(),
          role: 'assistant',
          message: AssistantMessage(content: [TextBlock('b' * 4000)]),
        ),
      ];

      final cutPoint = findCutPoint(entries, 0, entries.length, 500);
      expect(cutPoint.firstKeptEntryIndex, 1);
      expect(cutPoint.turnStartIndex, 0);
      expect(cutPoint.isSplitTurn, isTrue);
    });
  });

  group('serializeConversation', () {
    test('serializes user messages', () {
      final result = serializeConversation([UserMessage.text('hello')]);
      expect(result, contains('User: hello'));
    });

    test('serializes assistant messages', () {
      final result = serializeConversation([
        AssistantMessage(content: [const TextBlock('response')])
      ]);
      expect(result, contains('Assistant: response'));
    });

    test('serializes tool result messages', () {
      final result = serializeConversation([
        ToolResultMessage(
          toolCallId: 'tc1',
          toolName: 'read',
          content: [const TextBlock('file content')],
        )
      ]);
      expect(result, contains('Tool: file content'));
    });

    test('serializes custom messages', () {
      final result = serializeConversation([
        CustomMessage(type: 'note', data: {}, display: 'a note'),
      ]);
      expect(result, contains('System: a note'));
    });
  });

  group('prepareCompaction', () {
    test('identifies cut and kept entries', () {
      final now = DateTime.now();
      final entries = List.generate(
        10,
        (i) => MessageEntry(
          id: 'e$i',
          parentId: i > 0 ? 'e${i - 1}' : '',
          timestamp: now,
          role: 'user',
          message: UserMessage.text('a' * 40),
        ),
      );

      final prep = prepareCompaction(entries, 40);
      expect(prep.cutIndex, greaterThanOrEqualTo(0));
      expect(prep.cutEntries.length + prep.keptEntries.length, 10);
      expect(prep.tokensCut, greaterThan(0));
    });

    test('preserves previous summary', () {
      final now = DateTime.now();
      final entries = [
        MessageEntry(
          id: 'e0',
          parentId: '',
          timestamp: now,
          role: 'user',
          message: UserMessage.text('a' * 100),
        ),
      ];

      final prep = prepareCompaction(
        entries,
        10,
        previousSummary: 'old summary',
      );
      expect(prep.previousSummary, 'old summary');
    });
  });

  group('compact', () {
    SessionTreeEntry userEntry(int i) => MessageEntry(
          id: 'e$i',
          parentId: i > 0 ? 'e${i - 1}' : '',
          timestamp: DateTime.now(),
          role: 'user',
          message: UserMessage.text('older message $i'),
        );

    LoopStreamFn scripted(
      List<AgentEvent> Function() events, {
      void Function(AgentContext context)? onCall,
      void Function(String apiKey)? onApiKey,
    }) {
      return ({
        required context,
        required config,
        required apiKey,
        required abortSignal,
      }) {
        onCall?.call(context);
        onApiKey?.call(apiKey);
        return Stream<AgentEvent>.fromIterable(events());
      };
    }

    AgentEvent endWith(
      AssistantMessage message,
    ) =>
        MessageEnd(message: message);

    test('summarizes through the model and returns its text', () async {
      AgentContext? seen;
      final result = await compact(
        [for (var i = 0; i < 4; i++) userEntry(i)],
        const Model(
            provider: 'openai', modelId: 'gpt-4o', contextWindow: 128000),
        settings: const CompactionSettings(keepRecentTokens: 0),
        loopStreamFn: scripted(
          () => [
            endWith(AssistantMessage(
              content: [const TextBlock('MODEL SUMMARY')],
              stopReason: StopReason.endTurn,
              usage: const Usage(inputTokens: 30, outputTokens: 7),
            )),
          ],
          onCall: (ctx) => seen = ctx,
        ),
      );

      expect(result.summary, 'MODEL SUMMARY');
      expect(result.firstKeptEntryId, isNotEmpty);
      expect(result.tokensBefore, greaterThan(0));
      expect(result.usage?.outputTokens, 7);

      final prompt = (seen!.messages.single as UserMessage)
          .content
          .whereType<TextBlock>()
          .single
          .text;
      expect(prompt, contains('<conversation>'));
      expect(prompt, contains('older message 0'));
      expect(prompt, contains('older message 2'));
      expect(seen!.systemPrompt, summarizationSystemPrompt);
    });

    test('throws when there is nothing before the cut point', () async {
      // Default keepRecentTokens (20000) keeps the whole short transcript, so
      // no entry falls before the cut point. A zero-work call must not be
      // mistaken for a finished compaction and persisted as an empty
      // checkpoint (finding 1).
      var called = false;
      await expectLater(
        compact(
          [userEntry(0), userEntry(1)],
          const Model(
              provider: 'openai', modelId: 'gpt-4o', contextWindow: 128000),
          loopStreamFn: scripted(
            () => [
              endWith(AssistantMessage(
                content: [const TextBlock('S')],
                stopReason: StopReason.endTurn,
              )),
            ],
            onCall: (_) => called = true,
          ),
        ),
        throwsA(isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('nothing to summarize'),
        )),
      );
      expect(called, isFalse,
          reason: 'the model stream must not be touched when nothing to cut');
    });

    test('rejects an empty-text response', () async {
      await expectLater(
        compact(
          [userEntry(0), userEntry(1)],
          const Model(
              provider: 'openai', modelId: 'gpt-4o', contextWindow: 128000),
          settings: const CompactionSettings(keepRecentTokens: 0),
          loopStreamFn: scripted(
            () => [
              endWith(AssistantMessage(
                content: const [],
                stopReason: StopReason.endTurn,
              )),
            ],
          ),
        ),
        throwsA(isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('empty summary'),
        )),
      );
    });

    test('resolves the api key through getApiKey when apiKey is null',
        () async {
      String? seenApiKey;
      await compact(
        [userEntry(0), userEntry(1)],
        const Model(
            provider: 'openai', modelId: 'gpt-4o', contextWindow: 128000),
        settings: const CompactionSettings(keepRecentTokens: 0),
        getApiKey: (provider) async => 'resolved-key',
        loopStreamFn: scripted(
          () => [
            endWith(AssistantMessage(
              content: [const TextBlock('OK')],
              stopReason: StopReason.endTurn,
            )),
          ],
          onApiKey: (k) => seenApiKey = k,
        ),
      );

      expect(seenApiKey, 'resolved-key');
    });

    test('sends a previous summary in the update prompt', () async {
      String? prompt;
      final result = await compact(
        [userEntry(0), userEntry(1)],
        const Model(
            provider: 'openai', modelId: 'gpt-4o', contextWindow: 128000),
        settings: const CompactionSettings(keepRecentTokens: 0),
        previousSummary: 'old context',
        loopStreamFn: scripted(
          () => [
            endWith(AssistantMessage(
              content: [const TextBlock('UPDATED')],
              stopReason: StopReason.endTurn,
            )),
          ],
          onCall: (ctx) => prompt = (ctx.messages.single as UserMessage)
              .content
              .whereType<TextBlock>()
              .single
              .text,
        ),
      );

      expect(result.summary, 'UPDATED');
      expect(prompt, contains('<previous-summary>'));
      expect(prompt, contains('old context'));
      expect(prompt, contains('NEW conversation messages'));
    });

    test('appends custom instructions as an additional focus', () async {
      String? prompt;
      await compact(
        [userEntry(0), userEntry(1)],
        const Model(
            provider: 'openai', modelId: 'gpt-4o', contextWindow: 128000),
        settings: const CompactionSettings(keepRecentTokens: 0),
        customInstructions: 'keep the migration plan',
        loopStreamFn: scripted(
          () => [
            endWith(AssistantMessage(
              content: [const TextBlock('S')],
              stopReason: StopReason.endTurn,
            )),
          ],
          onCall: (ctx) => prompt = (ctx.messages.single as UserMessage)
              .content
              .whereType<TextBlock>()
              .single
              .text,
        ),
      );

      expect(prompt, contains('Additional focus: keep the migration plan'));
    });

    test('rejects a response capped at the token limit', () async {
      await expectLater(
        compact(
          [userEntry(0), userEntry(1)],
          const Model(
              provider: 'openai', modelId: 'gpt-4o', contextWindow: 128000),
          settings: const CompactionSettings(keepRecentTokens: 0),
          loopStreamFn: scripted(
            () => [
              endWith(AssistantMessage(
                content: [const TextBlock('partial summar')],
                stopReason: StopReason.maxTokens,
              )),
            ],
          ),
        ),
        throwsA(isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('token cap'),
        )),
      );
    });

    test('rejects a provider error response', () async {
      await expectLater(
        compact(
          [userEntry(0), userEntry(1)],
          const Model(
              provider: 'openai', modelId: 'gpt-4o', contextWindow: 128000),
          settings: const CompactionSettings(keepRecentTokens: 0),
          loopStreamFn: scripted(
            () => [
              endWith(AssistantMessage(
                content: const [],
                stopReason: StopReason.error,
                errorMessage: 'HTTP 500',
              )),
            ],
          ),
        ),
        throwsA(isA<StateError>().having(
          (e) => e.message,
          'message',
          allOf(contains('Summarization failed'), contains('HTTP 500')),
        )),
      );
    });

    test('rejects a response that attempted a tool call', () async {
      await expectLater(
        compact(
          [userEntry(0), userEntry(1)],
          const Model(
              provider: 'openai', modelId: 'gpt-4o', contextWindow: 128000),
          settings: const CompactionSettings(keepRecentTokens: 0),
          loopStreamFn: scripted(
            () => [
              endWith(AssistantMessage(
                content: [
                  const ToolCallBlock(id: 't1', name: 'read', arguments: {}),
                ],
                stopReason: StopReason.toolUse,
              )),
            ],
          ),
        ),
        throwsA(isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('attempted to call a tool'),
        )),
      );
    });
  });
}
