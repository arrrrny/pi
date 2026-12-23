// Tests for the provider display ordering ported from
// `packages/ai/src/providers/preferred.ts` at upstream
// 24110871cb139a4a4cfb77fcec32cc6ceb147708, mirroring
// `packages/ai/test/preferred-providers.test.ts`.
import 'package:test/test.dart';

import 'package:pi/src/ai/preferred_providers.dart';

void main() {
  group('compareProviders', () {
    test(
        'orders preferred partners first, in their order, then the rest by name',
        () {
      final providers = [
        (id: 'zai', name: 'Z.AI'),
        (id: 'openrouter', name: 'OpenRouter'),
        (id: 'anthropic', name: 'Anthropic'),
        (id: 'radius', name: 'Radius'),
        (id: 'google', name: 'Google'),
      ];

      expect(preferredProviderIds, ['radius', 'openrouter']);
      providers.sort(compareProviders);
      expect(providers.map((provider) => provider.id).toList(), [
        'radius',
        'openrouter',
        'anthropic',
        'google',
        'zai',
      ]);
    });
  });

  group('isPreferredProvider', () {
    test('recognizes only the preferred partners', () {
      expect(isPreferredProvider('radius'), isTrue);
      expect(isPreferredProvider('openrouter'), isTrue);
      expect(isPreferredProvider('anthropic'), isFalse);
    });
  });
}
