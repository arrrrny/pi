// Tests for the Google model ID heuristics ported from
// `packages/ai/src/api/google-model-id.ts` at upstream
// c7b378863ce470e8224c479f6f8eb3f8df391dc1.
import 'package:test/test.dart';

import 'package:pi/src/ai/google_model_id.dart';

void main() {
  group('getGeminiMajorVersion', () {
    test('reads the major version from a Gemini ID', () {
      expect(getGeminiMajorVersion('gemini-4-argon'), 4);
      expect(getGeminiMajorVersion('gemini-3.1-pro-preview'), 3);
      expect(getGeminiMajorVersion('gemini-live-2.5-flash'), 2);
    });

    test('is unanchored, so a host prefix still resolves', () {
      expect(getGeminiMajorVersion('randomprefix-gemini-4-argon'), 4);
      expect(getGeminiMajorVersion('vendor-gemini-3-pro'), 3);
    });

    test('is null without a version', () {
      expect(getGeminiMajorVersion('gemini-helium'), isNull);
      expect(getGeminiMajorVersion('gemma-4-31b-it'), isNull);
      expect(getGeminiMajorVersion('claude-sonnet-4-5'), isNull);
    });
  });

  group('isGemini3OrLaterById', () {
    test('is true from Gemini 3 on', () {
      expect(isGemini3OrLaterById('gemini-3-pro-preview'), isTrue);
      expect(isGemini3OrLaterById('gemini-3.6-flash'), isTrue);
      expect(isGemini3OrLaterById('gemini-4-argon'), isTrue);
    });

    test('is false for earlier versions and versionless IDs', () {
      expect(isGemini3OrLaterById('gemini-2.5-flash'), isFalse);
      expect(isGemini3OrLaterById('gemini-helium'), isFalse);
    });
  });

  group('usesThinkingLevelById', () {
    test('is true for Gemini 3 Pro or Flash, with or without a minor version',
        () {
      expect(usesThinkingLevelById('gemini-3-flash-preview'), isTrue);
      expect(usesThinkingLevelById('gemini-3.1-pro-preview'), isTrue);
      expect(usesThinkingLevelById('gemini-3.8-flash'), isTrue);
    });

    test('is true for Gemini 4+, the latest aliases and Gemma 4', () {
      expect(usesThinkingLevelById('gemini-4-argon'), isTrue);
      expect(usesThinkingLevelById('gemini-flash-latest'), isTrue);
      expect(usesThinkingLevelById('gemini-flash-lite-latest'), isTrue);
      expect(usesThinkingLevelById('gemma-4-31b-it'), isTrue);
      expect(usesThinkingLevelById('gemma4-31b-it'), isTrue);
    });

    test('is false for Gemini 2.5 and versionless Gemini IDs', () {
      expect(usesThinkingLevelById('gemini-2.5-flash'), isFalse);
      expect(usesThinkingLevelById('gemini-helium'), isFalse);
      expect(usesThinkingLevelById('gemini-pro-latest'), isFalse);
    });
  });
}
