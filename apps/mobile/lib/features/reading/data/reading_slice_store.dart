import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce/hive.dart';

import '../../authentication/presentation/account_storage.dart';
import '../../daily_path/data/today_journey_store.dart';
import '../../daily_path/presentation/today_path_provider.dart';
import '../domain/reading_doc.dart';
import '../domain/reading_series_slice.dart';
import '../domain/reading_slice_splitter.dart';
import '../presentation/reading_library_provider.dart';

const String kReadingSeriesProgressKey = 'reading_series_progress_v1';

/// Hive `prefs` persistence for serial-slice progress (per study account).
class ReadingSliceStore {
  ReadingSliceStore(this.account);

  final String account;

  Box<String>? get _prefs =>
      Hive.isBoxOpen('prefs') ? Hive.box<String>('prefs') : null;

  Map<String, ReadingSeriesProgress> load() {
    final String? raw = readStudyStorage(kReadingSeriesProgressKey, account);
    if (raw == null || raw.isEmpty) return <String, ReadingSeriesProgress>{};
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) return <String, ReadingSeriesProgress>{};
      final Map<String, ReadingSeriesProgress> out =
          <String, ReadingSeriesProgress>{};
      for (final MapEntry<Object?, Object?> e in decoded.entries) {
        final Object? v = e.value;
        if (v is! Map) continue;
        final ReadingSeriesProgress p = ReadingSeriesProgress.fromJson(
          Map<String, dynamic>.from(v),
        );
        if (p.seriesId.isNotEmpty && p.total > 0) out['${e.key}'] = p;
      }
      return out;
    } on FormatException {
      return <String, ReadingSeriesProgress>{};
    }
  }

  Future<void> save(Map<String, ReadingSeriesProgress> all) async {
    await _prefs?.put(
      studyStorageKey(kReadingSeriesProgressKey, account),
      jsonEncode(<String, Object?>{
        for (final MapEntry<String, ReadingSeriesProgress> e in all.entries)
          e.key: e.value.toJson(),
      }),
    );
  }

  /// Sync probe for non-Riverpod call sites (home quota sync).
  static bool hasSeries(String account, String docId) =>
      ReadingSliceStore(account).load().containsKey(docId);
}

/// Seed a series record without touching disk. Existing whole-book reading
/// progress maps onto the slice that contains the saved offset so nobody
/// restarts a half-read novel from slice 1.
ReadingSeriesProgress seedReadingSeriesProgress({
  required ReadingDoc doc,
  required List<ReadingSeriesSlice> slices,
  ReadingProgress? legacy,
}) {
  int completed = 0;
  if (legacy != null && !legacy.completed && legacy.offsetChars > 0) {
    completed = readingSliceIndexForOffset(slices, legacy.offsetChars);
  } else if (legacy != null && legacy.completed) {
    completed = slices.length;
  }
  return ReadingSeriesProgress(
    seriesId: doc.id,
    total: slices.length,
    completed: completed.clamp(0, slices.length),
    updatedAtMs: DateTime.now().millisecondsSinceEpoch,
  );
}

class ReadingSliceFinishResult {
  const ReadingSliceFinishResult({
    required this.progress,
    required this.passed,
    required this.creditedWords,
    required this.seriesFinished,
  });

  final ReadingSeriesProgress progress;
  final bool passed;
  final int creditedWords;
  final bool seriesFinished;
}

class ReadingSliceNotifier extends Notifier<Map<String, ReadingSeriesProgress>> {
  @override
  Map<String, ReadingSeriesProgress> build() {
    final String account = ref.watch(studyAccountProvider);
    return ReadingSliceStore(account).load();
  }

  ReadingSliceStore get _store =>
      ReadingSliceStore(ref.read(studyAccountProvider));

  ReadingSeriesProgress? progressFor(String seriesId) => state[seriesId];

  /// Persist (and publish) [progress]. Safe outside build.
  Future<void> upsert(ReadingSeriesProgress progress) async {
    state = <String, ReadingSeriesProgress>{
      ...state,
      progress.seriesId: progress,
    };
    await _store.save(state);
  }

  /// Make sure a record exists and matches [slices].length.
  ///
  /// Re-opening bumps [ReadingSeriesProgress.updatedAtMs] so home「今日学习」
  /// and [readingActiveSliceProvider] follow the book the learner just opened
  /// instead of a stale serial (e.g. Pride & Prejudice).
  Future<ReadingSeriesProgress> ensure({
    required ReadingDoc doc,
    required List<ReadingSeriesSlice> slices,
  }) async {
    final ReadingSeriesProgress? hit = state[doc.id];
    if (hit != null && hit.total == slices.length) {
      final ReadingSeriesProgress touched = hit.copyWith(
        updatedAtMs: DateTime.now().millisecondsSinceEpoch,
      );
      await upsert(touched);
      return touched;
    }
    final ReadingSeriesProgress next = hit == null
        ? seedReadingSeriesProgress(
            doc: doc,
            slices: slices,
            legacy: ref.read(readingLibraryProvider).progressFor(doc.id),
          )
        : hit.copyWith(
            total: slices.length,
            completed: hit.completed.clamp(0, slices.length),
          );
    await upsert(next);
    return next;
  }

  /// 「再读一片」— free once per day. Returns false when today's free extra
  /// is already used (caller shows the VIP soft CTA).
  Future<bool> grantFreeExtra(String seriesId) async {
    final ReadingSeriesProgress? p = state[seriesId];
    if (p == null) return false;
    final String today = ReadingSeriesProgress.dayKey(DateTime.now());
    if (!p.canGrantFreeExtra(today)) return false;
    await upsert(p.grantExtra(today));
    return true;
  }

  /// Finish [slice]: advance the frontier, credit today's reading quota
  /// (once per slice per day) and mirror whole-book progress for the shelf.
  Future<ReadingSliceFinishResult> finishSlice({
    required ReadingDoc doc,
    required ReadingSeriesSlice slice,
    int? correct,
    int? questions,
  }) async {
    final DateTime now = DateTime.now();
    final String today = ReadingSeriesProgress.dayKey(now);
    ReadingSeriesProgress p = state[doc.id] ??
        ReadingSeriesProgress(seriesId: doc.id, total: slice.sliceTotal);
    p = p.completeSlice(
      slice.sliceIndex,
      today: today,
      correct: correct,
      questions: questions,
    );

    int credited = 0;
    if (!p.wasCredited(today, slice.sliceIndex)) {
      credited = slice.wordCount;
      p = p.markCredited(today, slice.sliceIndex);
      final TodayJourneyStore journey = TodayJourneyStore(
        ref.read(studyAccountProvider),
        now,
      );
      final TodayStudyPlan plan = journey.studyPlan;
      await journey.saveProgress(
        readingWordsDone: plan.readingWordsDone + credited,
        lastTrack: TodayStudyTrack.reading,
      );
    }
    await upsert(p);

    // Shelf / 继续阅读 mirror (whole-book percent = finished slices).
    try {
      await ref
          .read(readingLibraryProvider.notifier)
          .updateProgress(
            docId: doc.id,
            offsetChars: slice.charEnd,
            percent: p.fractionDone,
            completed: p.finished,
          );
    } catch (_) {}
    try {
      await ref.read(todayPathProvider.notifier).markDone('reading-continue');
    } catch (_) {}

    return ReadingSliceFinishResult(
      progress: p,
      passed: correct != null &&
          questions != null &&
          readingSlicePracticePassed(correct, questions),
      creditedWords: credited,
      seriesFinished: p.finished,
    );
  }
}

final NotifierProvider<ReadingSliceNotifier, Map<String, ReadingSeriesProgress>>
readingSliceProvider =
    NotifierProvider<ReadingSliceNotifier, Map<String, ReadingSeriesProgress>>(
      ReadingSliceNotifier.new,
    );

/// The serial the learner is currently following (home card / discover).
class ReadingActiveSlice {
  const ReadingActiveSlice({
    required this.doc,
    required this.slice,
    required this.progress,
    required this.previous,
  });

  final ReadingDoc doc;

  /// Today's / next slice (last slice when the book is finished).
  final ReadingSeriesSlice slice;
  final ReadingSeriesProgress progress;

  /// Slice finished just before [slice]; drives the 「昨天读到…」recap line.
  final ReadingSeriesSlice? previous;

  String get today => ReadingSeriesProgress.dayKey(DateTime.now());

  /// Done for today; next slice opens tomorrow (or via 再读一片).
  bool get doneToday => progress.isDailyGated(today);

  bool get finished => progress.finished;

  /// ≥2 calendar days since the last activity → soften the copy (§5 弃读救援).
  bool get lapsed {
    if (progress.updatedAtMs <= 0 || progress.completed == 0) return false;
    final DateTime last = DateTime.fromMillisecondsSinceEpoch(
      progress.updatedAtMs,
    );
    final DateTime now = DateTime.now();
    final int days = DateTime(now.year, now.month, now.day)
        .difference(DateTime(last.year, last.month, last.day))
        .inDays;
    return days >= 2;
  }
}

/// Most recently active unfinished serial, or a long book already in progress
/// (seeded in memory, not persisted until the reader opens it).
final Provider<ReadingActiveSlice?> readingActiveSliceProvider =
    Provider<ReadingActiveSlice?>((Ref ref) {
      final ReadingLibraryState library = ref.watch(readingLibraryProvider);
      if (!library.ready) return null;
      final Map<String, ReadingSeriesProgress> all = ref.watch(
        readingSliceProvider,
      );

      ReadingActiveSlice? build(ReadingDoc doc, ReadingSeriesProgress? saved) {
        final List<ReadingSeriesSlice> slices = readingSeriesSlicesFor(doc);
        if (slices.length < 2) return null;
        final ReadingSeriesProgress progress = (saved != null &&
                saved.total == slices.length)
            ? saved
            : seedReadingSeriesProgress(
                doc: doc,
                slices: slices,
                legacy: library.progressFor(doc.id),
              );
        final int idx = progress.currentIndex;
        return ReadingActiveSlice(
          doc: doc,
          slice: slices[idx],
          progress: progress,
          previous: progress.completed > 0
              ? slices[(progress.completed - 1).clamp(0, slices.length - 1)]
              : null,
        );
      }

      // 1) Saved serials, newest first.
      final List<ReadingSeriesProgress> saved = all.values.toList()
        ..sort(
          (ReadingSeriesProgress a, ReadingSeriesProgress b) =>
              b.updatedAtMs.compareTo(a.updatedAtMs),
        );
      for (final ReadingSeriesProgress p in saved) {
        if (p.finished) continue;
        final ReadingDoc? doc = library.docById(p.seriesId);
        if (doc == null) continue;
        final ReadingActiveSlice? hit = build(doc, p);
        if (hit != null) return hit;
      }
      // 2) A long book the learner already has in progress.
      final ReadingDoc? cont = library.continueDoc;
      if (cont != null && isReadingSeriesCandidate(cont)) {
        final ReadingProgress? lp = library.progressFor(cont.id);
        if (lp != null && !lp.completed) return build(cont, null);
      }
      return null;
    });

/// docId → `12/48` for every tracked serial (shelf covers).
final Provider<Map<String, String>> readingSliceBadgesProvider =
    Provider<Map<String, String>>((Ref ref) {
      final Map<String, ReadingSeriesProgress> all = ref.watch(
        readingSliceProvider,
      );
      return <String, String>{
        for (final ReadingSeriesProgress p in all.values)
          if (p.total > 1)
            p.seriesId: '${p.finished ? p.total : p.completed + 1}/${p.total}',
      };
    });
