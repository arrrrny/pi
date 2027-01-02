// Tests for the Grok 5 Beta model facts and wire-level decisions ported from
// `packages/ai/catalog/providers/xai.ts` (GROK_5_BETA) and the behaviors
// pinned by `packages/ai/test/model-catalog-types.test.ts` and
// `packages/ai/test/xai-responses.test.ts` at upstream
// dda8e30b94d993bdf673a925f1307bd9dc4669b6.
import 'package:test/test.dart';

import 'package:pi/src/ai/grok_model_id.dart';

void main() {
  group('isGrok5Beta', () {
    test('recognizes grok-5-beta', () {
      expect(isGrok5Beta('grok-5-beta'), isTrue);
    });

    test('rejects the grok-4 line and look-alikes', () {
      expect(isGrok5Beta('grok-4.7'), isFalse);
      expect(isGrok5Beta('grok-4.6'), isFalse);
      expect(isGrok5Beta('grok-4.5'), isFalse);
      expect(isGrok5Beta('grok-4.3'), isFalse);
      expect(isGrok5Beta('grok-5'), isFalse);
      expect(isGrok5Beta('grok-5-beta-reasoning'), isFalse);
    });
  });

  group('grok5BetaThinkingLevels', () {
    test('is low/medium/high/max with no off and no xhigh', () {
      expect(grok5BetaThinkingLevels, ['low', 'medium', 'high', 'max']);
      expect(grok5BetaThinkingLevels, isNot(contains('off')));
      expect(grok5BetaThinkingLevels, isNot(contains('xhigh')));
    });
  });

  group('grok5BetaEffortFor', () {
    test('passes supported levels through and clamps minimal/xhigh', () {
      expect(grok5BetaEffortFor('low'), 'low');
      expect(grok5BetaEffortFor('medium'), 'medium');
      expect(grok5BetaEffortFor('high'), 'high');
      expect(grok5BetaEffortFor('max'), 'max');
      // unsupported levels clamp to the nearest supported one
      expect(grok5BetaEffortFor('minimal'), 'low');
      expect(grok5BetaEffortFor('xhigh'), 'max');
    });

    test('sends no effort for off or an unknown level', () {
      expect(grok5BetaEffortFor('off'), isNull);
      expect(grok5BetaEffortFor('bogus'), isNull);
    });
  });

  group('grok5Beta catalog facts', () {
    test('carry the identity and wire facts the upstream tests pin', () {
      expect(grok5BetaModelId, 'grok-5-beta');
      expect(grok5BetaName, 'Grok 5 Beta');
      expect(grok5BetaApi, 'openai-responses');
      expect(grok5BetaProvider, 'xai');
      expect(grok5BetaBaseUrl, 'https://api.grok.com/v1');
      expect(grok5BetaReasoning, isTrue);
      expect(grok5BetaInput, ['text', 'image']);
      expect(grok5BetaContextWindow, 576000);
      expect(grok5BetaMaxTokens, 128000);
      expect(grok5BetaSupportsLongCacheRetention, isFalse);
    });
  });
}
