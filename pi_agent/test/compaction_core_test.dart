import 'package:test/test.dart';
import 'package:pi/src/types.dart';
import 'package:pi/src/compaction.dart';

/// Ports the upstream `Token calculation`, `getLastAssistantUsage`,
/// `estimateContextTokens` and `shouldCompact` cases from
/// `packages/coding-agent/test/compaction.test.ts` (arrrrny/pi#79).
void main() {
  Usage usage(int input, int output, {int cacheRead = 0, int cacheWrite = 0}) =>
      Usage(
        inputTokens: input,
        outputTokens: output,
        cacheReadInputTokens: cacheRead,
        cacheCreationInputTokens: cacheWrite,
      );

  MessageEntry entry(String id, AgentMessage message, {String? parentId}) =>
      MessageEntry(
        id: id,
        parentId: parentId ?? '',
        timestamp: DateTime.now(),
        role: switch (message) {
          UserMessage() => 'user',
          AssistantMessage() => 'assistant',
          ToolResultMessage() => 'toolResult',
          CustomMessage() => 'custom',
        },
        message: message,
      );

  group('calculateContextTokens', () {
    test('sums input, output and cache tokens', () {
      expect(
          calculateContextTokens(
              usage(1000, 500, cacheRead: 200, cacheWrite: 100)),
          1800);
    });

    test('handles zero values', () {
      expect(calculateContextTokens(usage(0, 0)), 0);
    });
  });

  group('getLastAssistantUsage', () {
    test('finds the last non-aborted assistant usage', () {
      final entries = [
        entry('e0', UserMessage.text('Hello')),
        entry(
            'e1',
            AssistantMessage(
                content: [const TextBlock('Hi')], usage: usage(100, 50))),
        entry('e2', UserMessage.text('How are you?')),
        entry(
            'e3',
            AssistantMessage(
                content: [const TextBlock('Good')], usage: usage(200, 100))),
      ];

      expect(getLastAssistantUsage(entries)?.inputTokens, 200);
    });

    test('skips aborted messages', () {
      final entries = [
        entry('e0', UserMessage.text('Hello')),
        entry(
            'e1',
            AssistantMessage(
                content: [const TextBlock('Hi')], usage: usage(100, 50))),
        entry('e2', UserMessage.text('How are you?')),
        entry(
          'e3',
          AssistantMessage(
            content: [const TextBlock('Aborted')],
            usage: usage(300, 150),
            stopReason: StopReason.aborted,
          ),
        ),
      ];

      expect(getLastAssistantUsage(entries)?.inputTokens, 100);
    });

    test('skips all-zero assistant usage', () {
      final entries = [
        entry('e0', UserMessage.text('Hello')),
        entry(
            'e1',
            AssistantMessage(
                content: [const TextBlock('Hi')], usage: usage(100, 50))),
        entry('e2', UserMessage.text('continue')),
        entry(
            'e3',
            AssistantMessage(
                content: [const TextBlock('Partial')], usage: usage(0, 0))),
      ];

      expect(getLastAssistantUsage(entries)?.inputTokens, 100);
    });

    test('returns null when there is no assistant message', () {
      expect(getLastAssistantUsage([entry('e0', UserMessage.text('Hello'))]),
          isNull);
    });
  });

  group('estimateTokens', () {
    test(
        'counts text, thinking and tool-call arguments of an assistant message',
        () {
      final message = AssistantMessage(
        content: [
          const TextBlock('abcd'), // 4
          const ThinkingBlock('efgh'), // 4
          const ToolCallBlock(
              id: 'c1',
              name: 'read',
              arguments: {'path': 'a'}), // "read" + JSON
        ],
        stopReason: StopReason.toolUse,
      );

      final jsonLength = '{"path":"a"}'.length;
      expect(estimateTokens(message), ((4 + 4 + 4 + jsonLength) / 4).ceil());
    });

    test('counts a fixed budget for image blocks in user content', () {
      final message = UserMessage(content: [
        const TextBlock('abcd'),
        const ImageBlock(base64Data: 'AAAA', mediaType: 'image/png'),
      ]);

      expect(estimateTokens(message), ((4 + 4800) / 4).ceil());
    });

    test('counts tool result content', () {
      final message = ToolResultMessage.text(
        toolCallId: 'c1',
        toolName: 'read',
        text: 'a' * 800,
      );

      expect(estimateTokens(message), 200);
    });
  });

  group('estimateContextTokens', () {
    test('uses the last non-zero assistant usage as the context anchor', () {
      final messages = [
        UserMessage.text('Hello'),
        AssistantMessage(
            content: [const TextBlock('Hi')], usage: usage(100, 50)),
        UserMessage.text('continue'),
        AssistantMessage(
            content: [const TextBlock('Partial thinking')], usage: usage(0, 0)),
      ];

      final estimate = estimateContextTokens(messages);

      expect(estimate.usageTokens, 150);
      expect(estimate.lastUsageIndex, 1);
      expect(estimate.trailingTokens, greaterThan(0));
      expect(estimate.tokens, 150 + estimate.trailingTokens);
    });

    test('estimates every message when no assistant usage exists', () {
      final estimate = estimateContextTokens([
        UserMessage.text('a' * 40),
        AssistantMessage(content: [TextBlock('b' * 40)]),
      ]);

      expect(estimate.usageTokens, 0);
      expect(estimate.lastUsageIndex, isNull);
      expect(estimate.trailingTokens, estimate.tokens);
      expect(estimate.tokens, 20);
    });
  });

  group('shouldCompact', () {
    const settings = CompactionSettings(
      enabled: true,
      reserveTokens: 10000,
      keepRecentTokens: 20000,
    );

    test('returns true when context exceeds the threshold', () {
      expect(shouldCompact(95000, 100000, settings: settings), isTrue);
      expect(shouldCompact(89000, 100000, settings: settings), isFalse);
    });

    test('returns false when disabled', () {
      expect(
        shouldCompact(999999, 100000,
            settings: const CompactionSettings(enabled: false)),
        isFalse,
      );
    });
  });
}
