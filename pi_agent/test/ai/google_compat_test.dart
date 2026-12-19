// Tests for the Google compat decisions ported from
// `packages/ai/src/api/google-shared.ts` at upstream
// c7b378863ce470e8224c479f6f8eb3f8df391dc1, mirroring
// `packages/ai/test/google-shared-gemini3-unsigned-tool-call.test.ts`
// (requiresToolCallId) and `packages/ai/test/google-thinking-level-map.test.ts`
// (thinkingConfig).
import 'package:test/test.dart';

import 'package:pi/src/ai/google_compat.dart';

void main() {
  group('usesGoogleThinkingLevel', () {
    test('follows compat.thinkingConfig over the model ID', () {
      expect(
        usesGoogleThinkingLevel('gemini-helium',
            compat: const {'thinkingConfig': 'level'}),
        isTrue,
      );
      expect(
        usesGoogleThinkingLevel('gemini-4-argon',
            compat: const {'thinkingConfig': 'budget'}),
        isFalse,
      );
    });

    test('treats an explicitly null thinkingConfig as present', () {
      // Upstream: `format !== undefined ? format === "level" : byModelId`, so
      // a present null answers false instead of falling back to the ID.
      expect(
        usesGoogleThinkingLevel('gemini-3-pro-preview',
            compat: const <String, Object?>{'thinkingConfig': null}),
        isFalse,
      );
    });

    test('falls back to the model ID without compat', () {
      expect(usesGoogleThinkingLevel('gemini-3-pro-preview'), isTrue);
      expect(usesGoogleThinkingLevel('gemini-2.5-flash'), isFalse);
      expect(usesGoogleThinkingLevel('gemini-helium'), isFalse);
    });
  });

  group('requiresToolCallId', () {
    for (final (expected, modelId) in const [
      (false, 'gemini-2.5-pro'),
      (true, 'gemini-3-pro-preview'),
      (true, 'gemini-3.6-flash'),
      (false, 'gemini-helium'),
      (false, 'vendor-gemini-2.5-flash'),
      (true, 'claude-sonnet-4-5'),
      (true, 'gpt-oss-120b'),
    ]) {
      test('falls back to the model ID without compat: $expected for $modelId',
          () {
        expect(requiresToolCallId(modelId), expected);
      });
    }

    test('follows compat.requiresToolCallId over the model ID', () {
      expect(
        requiresToolCallId('gemini-helium',
            compat: const {'requiresToolCallId': true}),
        isTrue,
      );
      expect(
        requiresToolCallId('gemini-4-argon',
            compat: const {'requiresToolCallId': false}),
        isFalse,
      );
    });
  });

  group('supportsGoogleStrictToolSampling', () {
    test('follows compat.supportsStrictMode over the model ID', () {
      expect(
        supportsGoogleStrictToolSampling('gemini-helium',
            compat: const {'supportsStrictMode': true}),
        isTrue,
      );
      expect(
        supportsGoogleStrictToolSampling('gemini-3-pro-preview',
            compat: const {'supportsStrictMode': false}),
        isFalse,
      );
    });

    test('falls back to the model ID without compat', () {
      expect(supportsGoogleStrictToolSampling('gemini-3-pro-preview'), isTrue);
      expect(supportsGoogleStrictToolSampling('gemini-2.5-flash'), isFalse);
      expect(supportsGoogleStrictToolSampling('gemini-helium'), isFalse);
    });
  });
}
