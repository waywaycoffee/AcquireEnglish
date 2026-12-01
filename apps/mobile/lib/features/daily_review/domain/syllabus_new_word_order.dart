import 'dart:math';

/// Stable calendar-day seed so mid-day rebuilds keep the same shuffle.
int syllabusShuffleSeed({
  required String bookId,
  required DateTime day,
}) {
  final String ymd =
      '${day.year.toString().padLeft(4, '0')}'
      '${day.month.toString().padLeft(2, '0')}'
      '${day.day.toString().padLeft(2, '0')}';
  // FNV-1a 32-bit over bookId|ymd — cheap, deterministic, dart-safe.
  int hash = 0x811c9dc5;
  for (final int unit in '$bookId|$ymd'.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return hash;
}

/// Sort [items] by syllabus table/ingest index ([bookOrder] from
/// `SyllabusBook.words`). Unknown lemmas sink to the end; ties keep key order.
List<T> orderBySyllabusTable<T>({
  required List<T> items,
  required String Function(T item) lemmaOf,
  required String Function(T item) keyOf,
  required Map<String, int> bookOrder,
}) {
  final List<T> out = List<T>.of(items);
  out.sort((T a, T b) {
    final String la = lemmaOf(a).trim().toLowerCase();
    final String lb = lemmaOf(b).trim().toLowerCase();
    final int ia = bookOrder[la] ?? 1 << 30;
    final int ib = bookOrder[lb] ?? 1 << 30;
    final int byBook = ia.compareTo(ib);
    if (byBook != 0) return byBook;
    return keyOf(a).compareTo(keyOf(b));
  });
  return out;
}

/// Build a once-per-day permutation of [tableLemmas] (book ingest order), then
/// map lemma → shuffle rank. Remaining new words keep relative order as the
/// waiting set shrinks — no reshuffle on rebuild.
Map<String, int> syllabusDailyShuffleRanks({
  required List<String> tableLemmas,
  required String bookId,
  required DateTime day,
}) {
  final List<String> lemmas = <String>[
    for (final String raw in tableLemmas)
      if (raw.trim().isNotEmpty) raw.trim().toLowerCase(),
  ];
  // Dedupe while preserving first ingest index.
  final List<String> unique = <String>[];
  final Set<String> seen = <String>{};
  for (final String lemma in lemmas) {
    if (seen.add(lemma)) unique.add(lemma);
  }
  unique.shuffle(Random(syllabusShuffleSeed(bookId: bookId, day: day)));
  return <String, int>{
    for (int i = 0; i < unique.length; i++) unique[i]: i,
  };
}

/// Order [items] by [syllabusDailyShuffleRanks]. Unknown lemmas sink to end.
List<T> orderByDailyShuffle<T>({
  required List<T> items,
  required String Function(T item) lemmaOf,
  required String Function(T item) keyOf,
  required Map<String, int> shuffleRanks,
}) {
  final List<T> out = List<T>.of(items);
  out.sort((T a, T b) {
    final String la = lemmaOf(a).trim().toLowerCase();
    final String lb = lemmaOf(b).trim().toLowerCase();
    final int ia = shuffleRanks[la] ?? 1 << 30;
    final int ib = shuffleRanks[lb] ?? 1 << 30;
    final int byRank = ia.compareTo(ib);
    if (byRank != 0) return byRank;
    return keyOf(a).compareTo(keyOf(b));
  });
  return out;
}
