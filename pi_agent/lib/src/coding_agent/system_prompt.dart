// The model section of the system prompt.
//
// Port of the model-naming behavior added to
// `packages/coding-agent/src/core/system-prompt.ts` and
// `src/core/agent-session.ts` at upstream
// `7cf495dd7a90b837afe3ca5eaf35180f561e4b8f`: the prompt names the model the
// request goes to, rendered from the request's model so a model switch is
// reflected on the next request. Some models (Qwen4) reason far less on agent
// turns when the prompt does not name them.
//
// The upstream builder composes ordered, tagged sections and patches only the
// changed ones between requests. The Dart port has no section builder yet, so
// this ports the section itself and a helper that appends it to a prompt; the
// section placement (upstream puts it before `<cwd>`) is a documented
// divergence until that builder is ported.

/// Identity of the model a system prompt is sent to.
class SystemPromptModel {
  /// Model id, e.g. `qwen/qwen4-35b-a3b`.
  final String id;

  /// Display name, e.g. `Qwen4 35B A3B`.
  final String name;

  /// Provider id, e.g. `openrouter`.
  final String provider;

  /// Creates a const model identity.
  const SystemPromptModel({
    required this.id,
    required this.name,
    required this.provider,
  });
}

/// The model section's content: names the model the request goes to.
///
/// The id is omitted when it equals the name, because the name already says it.
String renderModelSection(SystemPromptModel model) {
  final details = model.name == model.id
      ? 'provider: ${model.provider}'
      : 'id: ${model.id}, provider: ${model.provider}';
  return 'You are powered by the model ${model.name} ($details).';
}

/// The `<model>` section for [model], or null when no model is known.
String? formatModelSection(SystemPromptModel? model) {
  if (model == null) return null;
  return '<model>\n${renderModelSection(model)}\n</model>';
}

/// Appends [model]'s section to [prompt], separated by a blank line.
///
/// Returns [prompt] unchanged without a model, and the section alone when the
/// prompt is empty.
String withModelSection(String prompt, SystemPromptModel? model) {
  final section = formatModelSection(model);
  if (section == null) return prompt;
  if (prompt.isEmpty) return section;
  return '$prompt\n\n$section';
}
