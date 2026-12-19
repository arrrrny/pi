// Google model ID checks.
//
// Port of `packages/ai/src/api/google-model-id.ts` at upstream
// `c7b378863ce470e8224c479f6f8eb3f8df391dc1`. They miss Gemini IDs without a
// version, such as gemini-helium, so the built-in catalog combines them with
// models.dev's thinking levels to set the compat flags (thinkingConfig,
// requiresToolCallId, supportsStrictMode) on every Google model. The API code
// falls back to them only for models without the flags, such as models.json
// entries.

final RegExp _gemini3ProOrFlash = RegExp(r'gemini-3(?:\.\d+)?-(?:pro|flash)');
final RegExp _gemma4 = RegExp(r'gemma-?4');
final RegExp _geminiVersion = RegExp(r'gemini(?:-live)?-(\d+)');

/// Whether the model ID names a model that takes `thinkingLevel`: Gemini 3
/// Pro or Flash, Gemini 4+, Gemma 4.
bool usesThinkingLevelById(String modelId) {
  final id = modelId.toLowerCase();
  return _gemini3ProOrFlash.hasMatch(id) ||
      (getGeminiMajorVersion(id) ?? 0) >= 4 ||
      id == 'gemini-flash-latest' ||
      id == 'gemini-flash-lite-latest' ||
      // Both hosted Gemma 4 naming forms: gemma-4-* and gemma4-*.
      _gemma4.hasMatch(id);
}

/// Whether the model ID names Gemini 3 or later by its version, such as
/// gemini-3.1-pro or vendor-gemini-4-argon.
bool isGemini3OrLaterById(String modelId) =>
    (getGeminiMajorVersion(modelId) ?? 0) >= 3;

/// The major version in a Gemini model ID, such as 4 for gemini-4-argon;
/// null without one.
int? getGeminiMajorVersion(String modelId) {
  // Unanchored: some hosts prefix the ID, e.g. randomprefix-gemini-4-argon.
  final match = _geminiVersion.firstMatch(modelId.toLowerCase());
  final version = match?.group(1);
  return version == null ? null : int.tryParse(version);
}
