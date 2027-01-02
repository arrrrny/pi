// Tests for the Moonshot compat facts ported from
// `packages/ai/test/openai-completions-tool-choice.test.ts` and
// `packages/ai/test/supports-xhigh.test.ts` at upstream
// a4aa08c576629c9033e6e338a8f83734db5af959, and
// `packages/ai/test/providers.test.ts` at upstream
// 0bf1039d2114805fbbc88d9f5493b70205f55398.
//
// K2.7 Code is listed only on the China Moonshot provider (the sync removed
// it from the global one) and carries no `off` thinking level; K2.6 and both
// K2.7 Code variants also carry no compat.supportsMidConvoToolAdditions.
import 'package:test/test.dart';

import 'package:pi/src/ai/moonshot_compat.dart';

void main() {
  group('moonshotCnKimiK27CodeHasNoThinkingOff', () {
    test('is true for the China Moonshot K2.7 Code models', () {
      expect(
          moonshotCnKimiK27CodeHasNoThinkingOff(
              'moonshotai-cn', 'kimi-k2.7-code'),
          isTrue);
      expect(
          moonshotCnKimiK27CodeHasNoThinkingOff(
              'moonshotai-cn', 'kimi-k2.7-code-highspeed'),
          isTrue);
    });

    test(
        'is false off the China provider (K2.7 Code is no longer global-listed)',
        () {
      expect(
          moonshotCnKimiK27CodeHasNoThinkingOff('moonshotai', 'kimi-k2.7-code'),
          isFalse);
      expect(
          moonshotCnKimiK27CodeHasNoThinkingOff(
              'moonshotai', 'kimi-k2.7-code-highspeed'),
          isFalse);
    });

    test('is false for other Kimi models', () {
      expect(
          moonshotCnKimiK27CodeHasNoThinkingOff('moonshotai-cn', 'kimi-k2.6'),
          isFalse);
      expect(
          moonshotCnKimiK27CodeHasNoThinkingOff('moonshotai-cn', 'kimi-k2.5'),
          isFalse);
      expect(moonshotCnKimiK27CodeHasNoThinkingOff('moonshotai-cn', 'kimi-k2'),
          isFalse);
    });
  });

  group('moonshotCnKimiK26OrK27CodeLacksMidConvoToolAdditions', () {
    test('is true for K2.6 and both K2.7 Code variants on the China provider',
        () {
      expect(
          moonshotCnKimiK26OrK27CodeLacksMidConvoToolAdditions(
              'moonshotai-cn', 'kimi-k2.6'),
          isTrue);
      expect(
          moonshotCnKimiK26OrK27CodeLacksMidConvoToolAdditions(
              'moonshotai-cn', 'kimi-k2.7-code'),
          isTrue);
      expect(
          moonshotCnKimiK26OrK27CodeLacksMidConvoToolAdditions(
              'moonshotai-cn', 'kimi-k2.7-code-highspeed'),
          isTrue);
    });

    test('is false off the China provider and for other models', () {
      expect(
          moonshotCnKimiK26OrK27CodeLacksMidConvoToolAdditions(
              'moonshotai', 'kimi-k2.6'),
          isFalse);
      expect(
          moonshotCnKimiK26OrK27CodeLacksMidConvoToolAdditions(
              'moonshotai-cn', 'kimi-k2.5'),
          isFalse);
      expect(
          moonshotCnKimiK26OrK27CodeLacksMidConvoToolAdditions(
              'moonshotai-cn', 'kimi-k2'),
          isFalse);
      expect(
          moonshotCnKimiK26OrK27CodeLacksMidConvoToolAdditions(
              'moonshotai-cn', 'gpt-5.6-terra'),
          isFalse);
    });
  });
}
