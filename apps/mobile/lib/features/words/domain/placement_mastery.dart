import 'vocabulary_placement_adaptive.dart';

/// Build the initial「已掌握」lemma set after vocabulary placement.
///
/// - Correct MCQ answers are always lighted.
/// - Wrong / 「不认识」 answers stay dark (and extinguish prior marks).
/// - Frequency-bank lemmas with rank at or below the safe ceiling that were
///   not missed are treated as likely-known so users with real foundations
///   are not dropped into an empty checklist.
Set<String> placementLikelyKnownLemmas({
  required int estimate,
  required Iterable<String> knownFromTest,
  required Iterable<String> missedFromTest,
  required Iterable<PlacementBandPool> bands,
  double safeRankRatio = 0.55,
}) {
  final Set<String> missed = <String>{
    for (final String w in missedFromTest) _norm(w),
  }..remove('');
  final Set<String> known = <String>{
    for (final String w in knownFromTest) _norm(w),
  }
    ..remove('')
    ..removeAll(missed);

  final int ceiling = (estimate * safeRankRatio)
      .round()
      .clamp(kPlacementMinSafeRank, estimate);
  for (final PlacementBandPool band in bands) {
    for (final ({String word, int rank, String definitionCn}) item
        in band.items) {
      if (item.rank <= 0 || item.rank > ceiling) continue;
      final String lemma = _norm(item.word);
      if (lemma.isEmpty || missed.contains(lemma)) continue;
      known.add(lemma);
    }
  }
  return known;
}

/// Rank floor so tiny estimates still light a few high-frequency lemmas.
const int kPlacementMinSafeRank = 80;

String _norm(String raw) => raw
    .trim()
    .toLowerCase()
    .replaceAll('’', "'")
    .replaceAll(RegExp(r'\s+'), ' ');
