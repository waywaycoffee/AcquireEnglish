import 'dart:math' as math;

import 'package:fsrs/fsrs.dart' as fsrs;

import '../../words/domain/learner_level.dart';
import '../../words/domain/sm2_scheduler.dart';
import '../../words/domain/syllabus_book.dart';
import '../../words/domain/vocab_entry.dart';
import '../../words/domain/word_review_settings.dart';
import '../../words/presentation/word_book_provider.dart';
import '../presentation/fsrs_word_status.dart';
import 'daily_review.dart';

/// Overlap report when a 词书 joins the shared review queue.
class SyllabusImportOverlap {
  const SyllabusImportOverlap({
    required this.total,
    required this.freshFavoriteLemmas,
    required this.knownLemmas,
    required this.newLemmas,
  });

  final int total;
  /// Collected 生词 still in the learning queue.
  final List<String> freshFavoriteLemmas;
  /// Already-memorized 熟词 (auto-mark learned + one-shot retest).
  final List<String> knownLemmas;
  /// Neither favorite nor known — pure new book words.
  final List<String> newLemmas;

  int get freshFavoriteCount => freshFavoriteLemmas.length;
  int get knownCount => knownLemmas.length;
  int get newCount => newLemmas.length;
}

bool isFavoriteReviewKey(String key) => key.startsWith('entry:');

bool isSyllabusReviewKey(String key) => key.startsWith('syllabus:');

String? lemmaFromAnyReviewKey(String key) => lemmaFromReviewKey(key);

/// Favorite lemmas that are still “生词” (not yet stable/known).
Set<String> freshFavoriteLemmas({
  required List<WordEntry> words,
  required Map<String, ReviewRecord> records,
  required DateTime now,
}) {
  final Set<String> out = <String>{};
  for (final WordEntry entry in words) {
    if (!entry.favorite) continue;
    final String lemma = normalizeWord(entry.word);
    if (lemma.isEmpty) continue;
    if (isKnownLemma(lemma, entry: entry, records: records, now: now)) {
      continue;
    }
    out.add(lemma);
  }
  return out;
}

/// All FSRS rows tied to one lemma (收藏 modes, 词书, legacy `word:` keys).
List<ReviewRecord> reviewRecordsForLemma(
  String rawLemma,
  Map<String, ReviewRecord> records,
) {
  final String lemma = normalizeWord(rawLemma);
  if (lemma.isEmpty) return const <ReviewRecord>[];
  final Set<String> seenKeys = <String>{};
  final List<ReviewRecord> out = <ReviewRecord>[];
  void addKey(String key) {
    if (!seenKeys.add(key)) return;
    final ReviewRecord? record = records[key];
    if (record != null) out.add(record);
  }

  addKey(legacyWordFsrsKey(lemma));
  for (final WordPracticeMode mode in WordPracticeMode.values) {
    addKey(vocabFsrsKey(lemma, mode));
  }
  for (final MapEntry<String, ReviewRecord> e in records.entries) {
    if (lemmaFromAnyReviewKey(e.key) == lemma) addKey(e.key);
  }
  return out;
}

int fsrsScheduledIntervalDays(ReviewRecord record) {
  final DateTime dueLocal = record.card.due.toLocal();
  final DateTime anchor =
      (record.card.lastReview ?? record.addedAt).toLocal();
  return dueLocal.difference(anchor).inDays;
}

double effectiveFsrsStability(ReviewRecord record, DateTime now) {
  final double? stability = record.card.stability;
  if (stability != null && stability.isFinite && stability > 0) {
    return stability;
  }
  return fsrsScheduledIntervalDays(record).toDouble();
}

bool _lastRatingAllowsThoroughMastery(ReviewRecord record) {
  final int? rating = record.lastRating;
  if (rating == null) return true;
  return rating == fsrs.Rating.good.value || rating == fsrs.Rating.easy.value;
}

bool recordShowsThoroughMastery(ReviewRecord record, DateTime now) {
  if (record.isNew) return false;
  if (!_lastRatingAllowsThoroughMastery(record)) return false;
  final bool stable =
      fsrsWordPhase(record, now) == FsrsWordPhase.stable ||
      (fsrsScheduledIntervalDays(record) >= 21 && record.reviews >= 3);
  if (!stable) return false;
  if (effectiveFsrsStability(record, now) < 21 && record.reviews < 5) {
    return false;
  }
  return true;
}

/// Deep memory: stable interval + strong FSRS stability or review count.
bool isThoroughlyMastered({
  required String lemma,
  required Map<String, ReviewRecord> records,
  required DateTime now,
}) {
  for (final ReviewRecord record in reviewRecordsForLemma(lemma, records)) {
    if (recordShowsThoroughMastery(record, now)) return true;
  }
  return false;
}

/// Production vocabulary: can spell or speak the lemma confidently.
///
/// Oral study hooks (shadowing / 跟读) feed the same `WordPracticeMode.speak`
/// FSRS card — there is no separate oral key yet.
bool isActiveVocabulary({
  required String lemma,
  required Map<String, ReviewRecord> records,
  required DateTime now,
}) {
  final String normalized = normalizeWord(lemma);
  if (normalized.isEmpty) return false;
  for (final WordPracticeMode mode in <WordPracticeMode>[
    WordPracticeMode.speak,
    WordPracticeMode.spell,
  ]) {
    final ReviewRecord? record = records[vocabFsrsKey(normalized, mode)];
    if (record != null && fsrsWordPhase(record, now) == FsrsWordPhase.stable) {
      return true;
    }
  }
  return false;
}

/// Recognition / listening only — not yet active production.
bool isPassiveVocabulary({
  required String lemma,
  required Map<String, ReviewRecord> records,
  required DateTime now,
}) {
  if (isActiveVocabulary(lemma: lemma, records: records, now: now)) {
    return false;
  }
  final String normalized = normalizeWord(lemma);
  if (normalized.isEmpty) return false;
  final ReviewRecord? recognize =
      records[vocabFsrsKey(normalized, WordPracticeMode.recognize)] ??
      records[legacyWordFsrsKey(normalized)];
  if (recognize != null &&
      fsrsWordPhase(recognize, now) == FsrsWordPhase.stable) {
    return true;
  }
  final ReviewRecord? listen =
      records[vocabFsrsKey(normalized, WordPracticeMode.listen)];
  if (listen != null && fsrsWordPhase(listen, now) == FsrsWordPhase.stable) {
    return true;
  }
  return false;
}

class VocabularyMasteryCounts {
  const VocabularyMasteryCounts({
    this.activeVocabCount = 0,
    this.passiveVocabCount = 0,
    this.thoroughMasteredCount = 0,
  });

  final int activeVocabCount;
  final int passiveVocabCount;
  final int thoroughMasteredCount;
}

Set<String> distinctLemmaKeys(Map<String, ReviewRecord> records) {
  final Set<String> lemmas = <String>{};
  for (final String key in records.keys) {
    final String? lemma = lemmaFromAnyReviewKey(key);
    if (lemma == null || lemma.isEmpty) continue;
    lemmas.add(normalizeWord(lemma));
  }
  lemmas.remove('');
  return lemmas;
}

VocabularyMasteryCounts computeVocabularyMasteryCounts({
  required Map<String, ReviewRecord> records,
  required DateTime now,
}) {
  int active = 0;
  int passive = 0;
  final int thorough = _thoroughMasteryLemmas(records, now).length;
  for (final String lemma in distinctLemmaKeys(records)) {
    if (isActiveVocabulary(lemma: lemma, records: records, now: now)) {
      active++;
    } else if (isPassiveVocabulary(lemma: lemma, records: records, now: now)) {
      passive++;
    }
  }
  return VocabularyMasteryCounts(
    activeVocabCount: active,
    passiveVocabCount: passive,
    thoroughMasteredCount: thorough,
  );
}

Set<String> _thoroughMasteryLemmas(
  Map<String, ReviewRecord> records,
  DateTime now,
) {
  final Set<String> thoroughLemmas = <String>{};
  for (final MapEntry<String, ReviewRecord> item in records.entries) {
    final String? rawLemma = lemmaFromAnyReviewKey(item.key);
    if (rawLemma == null || !recordShowsThoroughMastery(item.value, now)) {
      continue;
    }
    final String lemma = normalizeWord(rawLemma);
    if (lemma.isNotEmpty) thoroughLemmas.add(lemma);
  }
  return thoroughLemmas;
}

const int kThoroughMasteryMaintenanceGapDays = 90;
const int kThoroughMasteryMaintenancePerDay = 3;

bool thoroughMasteryNeedsMaintenance(ReviewRecord record, DateTime now) {
  if (record.isNew) return false;
  final DateTime nowUtc = now.toUtc();
  final int dueAheadDays = record.card.due.difference(nowUtc).inDays;
  final DateTime last =
      record.card.lastReview ?? record.firstLearnedAt ?? record.addedAt;
  final int sinceLastDays = now.difference(last.toLocal()).inDays;
  return dueAheadDays > kThoroughMasteryMaintenanceGapDays ||
      sinceLastDays > kThoroughMasteryMaintenanceGapDays;
}

/// Drop thoroughly mastered 词书 cards from normal new/due pools; keep a small
/// maintenance retest slice for long-idle lemmas.
ReviewPlan filterPlanExcludingThoroughMastery({
  required ReviewPlan plan,
  required Map<String, ReviewRecord> records,
  required DateTime now,
  String? activeBookId,
}) {
  if (activeBookId == null || activeBookId.isEmpty) return plan;
  final Set<String> mastered = _thoroughMasteryLemmas(records, now);
  if (mastered.isEmpty) return plan;

  bool syllabusForActiveBook(String key) =>
      key.startsWith('syllabus:$activeBookId:');

  String? lemmaFromSyllabusKey(String key) {
    if (!syllabusForActiveBook(key)) return null;
    return lemmaFromAnyReviewKey(key);
  }

  final List<ReviewRecord> maintenancePool = <ReviewRecord>[];
  for (final ReviewRecord record in records.values) {
    final String? lemma = lemmaFromSyllabusKey(record.key);
    if (lemma == null || lemma.isEmpty) continue;
    if (!mastered.contains(normalizeWord(lemma))) {
      continue;
    }
    if (!thoroughMasteryNeedsMaintenance(record, now)) continue;
    maintenancePool.add(record);
  }
  maintenancePool.sort((ReviewRecord a, ReviewRecord b) {
    final DateTime aLast =
        a.card.lastReview ?? a.firstLearnedAt ?? a.addedAt;
    final DateTime bLast =
        b.card.lastReview ?? b.firstLearnedAt ?? b.addedAt;
    return aLast.compareTo(bLast);
  });
  final Set<String> maintenanceKeys = <String>{
    for (final ReviewRecord record in maintenancePool.take(
      kThoroughMasteryMaintenancePerDay,
    ))
      record.key,
  };

  bool excludeSyllabus(ReviewRecord record) {
    final String? lemma = lemmaFromSyllabusKey(record.key);
    if (lemma == null) return false;
    if (maintenanceKeys.contains(record.key)) return false;
    return mastered.contains(normalizeWord(lemma));
  }

  final List<ReviewRecord> due = <ReviewRecord>[
    for (final ReviewRecord record in plan.due)
      if (!excludeSyllabus(record)) record,
    for (final String key in maintenanceKeys)
      if (!plan.due.any((ReviewRecord r) => r.key == key) &&
          records[key] != null)
        records[key]!,
  ];
  final List<ReviewRecord> waiting = <ReviewRecord>[
    for (final ReviewRecord record in plan.waiting)
      if (!excludeSyllabus(record)) record,
  ];
  final ReviewRecord? next = plan.next != null && excludeSyllabus(plan.next!)
      ? (due.isNotEmpty ? due.first : waiting.firstOrNull)
      : plan.next;
  return ReviewPlan(
    due: due,
    waiting: waiting,
    newAvailable: math.min(waiting.length, plan.newAvailable),
    today: plan.today,
    next: next,
    nextDue: plan.nextDue,
  );
}

bool isKnownLemma(
  String rawLemma, {
  WordEntry? entry,
  required Map<String, ReviewRecord> records,
  required DateTime now,
  Set<String> placementLearned = const <String>{},
}) {
  final String lemma = normalizeWord(rawLemma);
  if (lemma.isEmpty) return false;
  if (placementLearned.contains(lemma)) return true;
  if (entry != null &&
      (entry.mastery == WordMastery.known ||
          entry.mastery == WordMastery.mastered ||
          entry.repetitions >= 3)) {
    return true;
  }
  final ReviewRecord? recognize =
      records[vocabFsrsKey(lemma, WordPracticeMode.recognize)] ??
      records[legacyWordFsrsKey(lemma)];
  if (recognize != null &&
      fsrsWordPhase(recognize, now) == FsrsWordPhase.stable) {
    return true;
  }
  // Any mode with enough successful reviews counts as known.
  for (final WordPracticeMode mode in WordPracticeMode.values) {
    final ReviewRecord? record = records[vocabFsrsKey(lemma, mode)];
    if (record != null &&
        fsrsWordPhase(record, now) == FsrsWordPhase.stable) {
      return true;
    }
  }
  return false;
}

SyllabusImportOverlap computeSyllabusImportOverlap({
  required SyllabusBook book,
  required List<WordEntry> words,
  required Map<String, ReviewRecord> records,
  required DateTime now,
  Set<String> placementLearned = const <String>{},
}) {
  final Map<String, WordEntry> byLemma = <String, WordEntry>{
    for (final WordEntry entry in words)
      normalizeWord(entry.word): entry,
  };
  final Set<String> fresh = freshFavoriteLemmas(
    words: words,
    records: records,
    now: now,
  );
  final List<String> freshHits = <String>[];
  final List<String> knownHits = <String>[];
  final List<String> brandNew = <String>[];
  final Set<String> seen = <String>{};
  for (final SyllabusWord item in book.words) {
    final String lemma = normalizeWord(item.word);
    if (lemma.isEmpty || !seen.add(lemma)) continue;
    final WordEntry? entry = byLemma[lemma];
    if (isKnownLemma(
      lemma,
      entry: entry,
      records: records,
      now: now,
      placementLearned: placementLearned,
    )) {
      knownHits.add(lemma);
    } else if (fresh.contains(lemma) || (entry?.favorite ?? false)) {
      freshHits.add(lemma);
    } else {
      brandNew.add(lemma);
    }
  }
  return SyllabusImportOverlap(
    total: seen.length,
    freshFavoriteLemmas: freshHits,
    knownLemmas: knownHits,
    newLemmas: brandNew,
  );
}

/// Seed FSRS so known book lemmas are “already learned” but due once for a check.
DailyReviewState seedKnownSyllabusRetests({
  required DailyReviewState state,
  required SyllabusBook book,
  required Iterable<String> knownLemmas,
  required DateTime now,
}) {
  final Map<String, ReviewRecord> next = Map<String, ReviewRecord>.from(
    state.records,
  );
  int order = state.nextOrder;
  for (final String raw in knownLemmas) {
    final String lemma = normalizeWord(raw);
    if (lemma.isEmpty) continue;
    // Prefer the shared favorite card when present; otherwise the book card.
    final String favoriteKey = vocabFsrsKey(lemma, WordPracticeMode.recognize);
    final String syllabusKey = syllabusReviewKey(book.id, lemma);
    final String key = next.containsKey(favoriteKey) ? favoriteKey : syllabusKey;
    final ReviewRecord? previous = next[key];
    if (previous == null) {
      next[key] = ReviewRecord(
        key: key,
        order: order,
        addedAt: now.toUtc(),
        card: fsrs.Card(cardId: order, due: now.toUtc()),
        firstLearnedAt: now.toUtc(),
        reviews: 1,
        lastRating: fsrs.Rating.good.index,
      );
      order++;
      continue;
    }
    final fsrs.Card card = fsrs.Card.fromMap(previous.card.toMap());
    // One-shot retest: pull forward if it would otherwise wait a long time.
    if (card.due.isAfter(now.toUtc().add(const Duration(days: 3)))) {
      card.due = now.toUtc();
    }
    next[key] = ReviewRecord(
      key: previous.key,
      order: previous.order,
      addedAt: previous.addedAt,
      card: card,
      firstLearnedAt: previous.firstLearnedAt ?? now.toUtc(),
      reviews: previous.reviews == 0 ? 1 : previous.reviews,
      lapses: previous.lapses,
      lastRating: previous.lastRating ?? fsrs.Rating.good.index,
    );
  }
  return DailyReviewState(
    records: Map<String, ReviewRecord>.unmodifiable(next),
    days: state.days,
    dailyNewLimit: state.dailyNewLimit,
    nextOrder: order,
    dueReviewsSinceNew: state.dueReviewsSinceNew,
    storageError: state.storageError,
  );
}

/// Syllabus cards in today's actionable queue: due reviews + new slots.
///
/// Fresh downloads land in [ReviewPlan.waiting], so counting only due cards
/// incorrectly shows「词书 0」right after import.
int syllabusQueuedForToday(ReviewPlan plan) {
  final int due = plan.due
      .where((ReviewRecord record) => isSyllabusReviewKey(record.key))
      .length;
  final int fresh = plan.waiting
      .take(plan.newAvailable)
      .where((ReviewRecord record) => isSyllabusReviewKey(record.key))
      .length;
  return due + fresh;
}

/// Sort due/waiting so favorite cards come before book-only cards.
int compareFavoriteFirst(ReviewRecord a, ReviewRecord b) {
  final bool aFav = isFavoriteReviewKey(a.key);
  final bool bFav = isFavoriteReviewKey(b.key);
  if (aFav != bFav) return aFav ? -1 : 1;
  return a.order.compareTo(b.order);
}

/// New-learn queue: favorites first, then i+1 sweet-spot by frequency frontier.
int compareWaitingByIPlus1Learn(
  ReviewRecord a,
  ReviewRecord b, {
  required int threshold,
  required int? Function(String lemma) freqRankOf,
}) {
  final bool aFav = isFavoriteReviewKey(a.key);
  final bool bFav = isFavoriteReviewKey(b.key);
  if (aFav != bFav) return aFav ? -1 : 1;
  final String? lemmaA = lemmaFromAnyReviewKey(a.key);
  final String? lemmaB = lemmaFromAnyReviewKey(b.key);
  return compareByIPlus1LearnPriority(
    rankA: lemmaA == null || lemmaA.isEmpty ? null : freqRankOf(lemmaA),
    rankB: lemmaB == null || lemmaB.isEmpty ? null : freqRankOf(lemmaB),
    threshold: threshold,
    orderA: a.order,
    orderB: b.order,
  );
}

/// Builds today's plan with waiting new-learn cards ordered for i+1 efficiency.
ReviewPlan planWithIPlus1LearnOrder(
  DailyReviewState state,
  List<ReviewSource> sources,
  DateTime now, {
  required int threshold,
  required int? Function(String lemma) freqRankOf,
}) {
  return state.plan(
    sources,
    now,
    waitingOrder: (ReviewRecord a, ReviewRecord b) => compareWaitingByIPlus1Learn(
      a,
      b,
      threshold: threshold,
      freqRankOf: freqRankOf,
    ),
  );
}

/// Estimated vocabulary = placement baseline + distinct learned lemmas.
int estimateVocabularySize({
  required int? placementEstimate,
  required Iterable<String> learnedLemmas,
}) {
  final Set<String> learned = <String>{
    for (final String word in learnedLemmas)
      if (normalizeWord(word).isNotEmpty) normalizeWord(word),
  };
  final int baseline = placementEstimate ?? 0;
  if (placementEstimate == null) return learned.length;
  return baseline + learned.length;
}
