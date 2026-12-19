// Google API compat-flag decisions.
//
// Port of the pure decisions in `packages/ai/src/api/google-shared.ts` at
// upstream `c7b378863ce470e8224c479f6f8eb3f8df391dc1`: which thinking control
// a model takes (`thinkingLevel` or a token budget), whether tool calls carry
// IDs, and whether strict tool sampling is supported. Each reads `compat`
// first and falls back to the model ID. The request-building and
// message-conversion surfaces that consume them are not ported yet.

import 'google_model_id.dart';

/// The Google API compat flags these decisions read (`GoogleCompat` in
/// `packages/ai/src/types.ts`), as the raw model JSON carries them.
typedef GoogleCompat = Map<String, Object?>;

/// Whether [modelId] uses Gemini's discrete `thinkingLevel` control instead of
/// the token-based `thinkingBudget` control: a present `compat.thinkingConfig`
/// decides (an explicit null answers false, matching upstream's
/// `!== undefined`), else the model ID.
bool usesGoogleThinkingLevel(String modelId, {GoogleCompat? compat}) {
  if (compat != null && compat.containsKey('thinkingConfig')) {
    return compat['thinkingConfig'] == 'level';
  }
  return usesThinkingLevelById(modelId);
}

/// Whether function calls and responses must carry the tool call ID:
/// `compat.requiresToolCallId`, else the model ID.
bool requiresToolCallId(String modelId, {GoogleCompat? compat}) {
  final flag = compat?['requiresToolCallId'];
  if (flag is bool) return flag;
  return modelId.startsWith('claude-') ||
      modelId.startsWith('gpt-oss-') ||
      isGemini3OrLaterById(modelId);
}

/// Whether Gemini 3+ enforces required function parameters in validated
/// tool-calling modes: `compat.supportsStrictMode`, else the model ID.
bool supportsGoogleStrictToolSampling(String modelId, {GoogleCompat? compat}) {
  final flag = compat?['supportsStrictMode'];
  return flag is bool ? flag : isGemini3OrLaterById(modelId);
}
