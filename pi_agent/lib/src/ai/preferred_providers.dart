// Display order for provider lists.
//
// Port of `packages/ai/src/providers/preferred.ts` at upstream
// `24110871cb139a4a4cfb77fcec32cc6ceb147708`: preferred partner providers
// first, in their own order, then every other provider by name. Independent of
// provider factories and the model catalog, so a list can be ordered without
// loading either.

/// Ids of the preferred partner providers, most preferred first
/// (`PREFERRED_PROVIDER_IDS`).
const List<String> preferredProviderIds = ['radius', 'openrouter'];

/// Whether [providerId] is a preferred partner.
bool isPreferredProvider(String providerId) =>
    preferredProviderIds.contains(providerId);

/// A provider as a list displays it: its stable [id] and display name.
typedef ProviderListing = ({String id, String name});

/// Orders providers: preferred partners first, in their order, then all
/// others alphabetically by name.
///
/// Names compare with [String.compareTo] (UTF-16 code units) where upstream
/// uses `localeCompare`; the two agree on the ASCII names provider lists carry
/// and differ only where locale-sensitive collation does.
int compareProviders(ProviderListing a, ProviderListing b) {
  final rankA = _preferredRank(a.id);
  final rankB = _preferredRank(b.id);
  if (rankA != rankB) return rankA - rankB;
  return a.name.compareTo(b.name);
}

int _preferredRank(String providerId) {
  final index = preferredProviderIds.indexOf(providerId);
  return index == -1 ? preferredProviderIds.length : index;
}
