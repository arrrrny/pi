// Grok 5 Beta model facts and wire-level decisions.
//
// Port of the Grok 5 Beta definition in `packages/ai/catalog/providers/xai.ts`
// (GROK_5_BETA) and the behaviors pinned by
// `packages/ai/test/model-catalog-types.test.ts` and
// `packages/ai/test/xai-responses.test.ts` at upstream
// dda8e30b94d993bdf673a925f1307bd9dc4669b6.
//
// pi_agent's `ThinkingLevel` enum predates the `max` level, so the decisions
// here are the wire effort strings the upstream tests compare. The request
// building, Responses protocol handling and cost calculation that consume
// these facts are host-side: pi_agent streams chat-completions and does not
// build Responses requests or price models.

/// The model id of Grok 5 Beta.
const String grok5BetaModelId = 'grok-5-beta';

/// The model's display name.
const String grok5BetaName = 'Grok 5 Beta';

/// The API surface Grok 5 Beta serves: the OpenAI Responses protocol.
const String grok5BetaApi = 'openai-responses';

/// The provider Grok 5 Beta belongs to.
const String grok5BetaProvider = 'xai';

/// The API base URL for Grok 5 Beta (the beta's own host, not api.x.ai).
const String grok5BetaBaseUrl = 'https://api.grok.com/v1';

/// Whether Grok 5 Beta runs with reasoning.
const bool grok5BetaReasoning = true;

/// The input modalities Grok 5 Beta accepts.
const List<String> grok5BetaInput = ['text', 'image'];

/// The context window in tokens.
const int grok5BetaContextWindow = 576000;

/// The default max output tokens in the documented budget, including reasoning
/// and tool calls.
const int grok5BetaMaxTokens = 128000;

/// Whether long prompt-cache retention is supported: Grok 5 Beta does not
/// carry it, so no prompt-cache retention is sent.
const bool grok5BetaSupportsLongCacheRetention = false;

/// The thinking levels Grok 5 Beta accepts: no `off` and no `xhigh`; the top
/// level is `max`.
const List<String> grok5BetaThinkingLevels = ['low', 'medium', 'high', 'max'];

/// Whether [modelId] is Grok 5 Beta.
bool isGrok5Beta(String modelId) => modelId == grok5BetaModelId;

/// Maps a requested thinking level to the effort Grok 5 Beta receives, for the
/// levels the upstream request tests send. Supported levels pass through;
/// `minimal` and `xhigh` are not supported and clamp to the nearest supported
/// level (`low` and `max` respectively), matching the upstream
/// `clampThinkingLevel` for this model. A level the model does not accept and
/// does not clamp (`off`, or anything unknown) sends nothing (null).
String? grok5BetaEffortFor(String level) {
  switch (level) {
    case 'low':
      return 'low';
    case 'medium':
      return 'medium';
    case 'high':
      return 'high';
    case 'max':
      return 'max';
    case 'minimal':
      return 'low';
    case 'xhigh':
      return 'max';
    case 'off':
      return null;
    default:
      return null;
  }
}
