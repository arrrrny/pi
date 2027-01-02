// Moonshot compat facts for the Kimi K2.6 / K2.7 Code models.
//
// Port of the catalog facts pinned by
// `packages/ai/test/openai-completions-tool-choice.test.ts` and
// `packages/ai/test/supports-xhigh.test.ts` at upstream
// a4aa08c576629c9033e6e338a8f83734db5af959, and
// `packages/ai/test/providers.test.ts` at upstream
// 0bf1039d2114805fbbc88d9f5493b70205f55398.
//
// K2.7 Code is listed only on the China Moonshot provider (the sync removed it
// from the global one) and carries no `off` thinking level; K2.6 and both
// K2.7 Code variants also carry no `compat.supportsMidConvoToolAdditions`.
// The request building that consumes these flags is host-side and not ported.

/// The provider Kimi K2.6 / K2.7 Code are listed on after the sync.
const String moonshotChinaProvider = 'moonshotai-cn';

/// The Kimi K2.7 Code model IDs (the standard and the highspeed variant).
const Set<String> kimiK27CodeIds = {
  'kimi-k2.7-code',
  'kimi-k2.7-code-highspeed'
};

/// Whether [modelId] is a Kimi K2.7 Code model listed on the China Moonshot
/// provider. Such a model lists no `off` thinking level: a disabled-thinking
/// request is omitted and `off` is not a supported level.
bool moonshotCnKimiK27CodeHasNoThinkingOff(String providerId, String modelId) =>
    providerId == moonshotChinaProvider && kimiK27CodeIds.contains(modelId);

/// Whether [modelId] is Kimi K2.6 or a Kimi K2.7 Code model listed on the
/// China Moonshot provider. Those models carry no
/// `compat.supportsMidConvoToolAdditions`, so mid-conversation tool additions
/// are unsupported for them.
bool moonshotCnKimiK26OrK27CodeLacksMidConvoToolAdditions(
        String providerId, String modelId) =>
    providerId == moonshotChinaProvider &&
    (modelId == 'kimi-k2.6' || kimiK27CodeIds.contains(modelId));
