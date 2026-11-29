import 'dart:math' as math;

/// One day-sized piece of a long book (see `docs/product/reading-daily-slices.md`).
///
/// [charStart] / [charEnd] index into the *normalized* book text
/// (`\r\n` → `\n`) produced by `normalizeReadingSeriesText`.
class ReadingSeriesSlice {
  const ReadingSeriesSlice({
    required this.seriesId,
    required this.title,
    required this.sliceIndex,
    required this.sliceTotal,
    required this.plainText,
    required this.wordCount,
    required this.charStart,
    required this.charEnd,
    this.chapterRef = '',
  });

  final String seriesId;
  final String title;

  /// 0-based.
  final int sliceIndex;
  final int sliceTotal;
  final String plainText;
  final int wordCount;
  final int charStart;
  final int charEnd;
  final String chapterRef;

  /// 1-based, user-facing.
  int get number => sliceIndex + 1;

  /// `12/48`
  String get fraction => '$number/$sliceTotal';

  String get id => '$seriesId#$number';

  String? get prevSliceId => sliceIndex > 0 ? '$seriesId#${number - 1}' : null;

  String? get nextSliceId =>
      sliceIndex + 1 < sliceTotal ? '$seriesId#${number + 1}' : null;

  /// `第 12 片 · Chapter 4`
  String get label =>
      chapterRef.isEmpty ? '第 $number 片' : '第 $number 片 · $chapterRef';

  /// Short topic for the reader top bar: chapter if known, else `第 12 片`.
  String get topicLabel => chapterRef.isEmpty ? '第 $number 片' : chapterRef;

  /// ~100 wpm study reading pace (mock: 612 词 ≈ 6 分钟).
  int get estimatedMinutes => math.max(1, (wordCount / 100).round());

  bool get isLast => sliceIndex + 1 >= sliceTotal;
}

/// Per-book serial progress. Pure value object — persistence lives in
/// `ReadingSliceStore`.
class ReadingSeriesProgress {
  const ReadingSeriesProgress({
    required this.seriesId,
    required this.total,
    this.completed = 0,
    this.lastDoneDay = '',
    this.extraDay = '',
    this.extraForIndex = -1,
    this.creditedKeys = const <String>{},
    this.scores = const <int, List<int>>{},
    this.updatedAtMs = 0,
  });

  final String seriesId;
  final int total;

  /// Slices finished in order. Also the 0-based index of the next slice.
  final int completed;

  /// `yyyy-M-d` of the most recent completion; drives the daily soft gate.
  final String lastDoneDay;

  /// Day the free「再读一片」was granted, and which slice it unlocked.
  final String extraDay;
  final int extraForIndex;

  /// `day:index` pairs already credited to the daily reading quota.
  final Set<String> creditedKeys;

  /// Best `[correct, total]` per slice index.
  final Map<int, List<int>> scores;
  final int updatedAtMs;

  bool get finished => total > 0 && completed >= total;

  /// 0-based index of today's / next slice to read (clamped to last).
  int get currentIndex =>
      total <= 0 ? 0 : math.min(completed, total - 1);

  double get fractionDone => total <= 0 ? 0 : (completed / total).clamp(0.0, 1.0);

  static String dayKey(DateTime d) => '${d.year}-${d.month}-${d.day}';

  /// Slices up to the frontier are readable; later ones stay locked.
  bool canOpen(int index) {
    if (index < 0 || index >= total) return false;
    return index <= completed;
  }

  bool isExtraOpen(String today) =>
      extraDay == today && extraForIndex == completed;

  /// Today's slice is done and no early unlock was granted → wait for tomorrow.
  bool isDailyGated(String today) =>
      !finished && lastDoneDay == today && !isExtraOpen(today);

  /// Free「再读一片」is allowed once per calendar day.
  bool canGrantFreeExtra(String today) => !finished && extraDay != today;

  ReadingSeriesProgress grantExtra(String today) => copyWith(
    extraDay: today,
    extraForIndex: completed,
    updatedAtMs: DateTime.now().millisecondsSinceEpoch,
  );

  /// Mark [index] done. Re-reading an already completed slice only updates
  /// the score. Advances the frontier when [index] == [completed].
  ReadingSeriesProgress completeSlice(
    int index, {
    required String today,
    int? correct,
    int? questions,
  }) {
    final Map<int, List<int>> nextScores = <int, List<int>>{...scores};
    if (correct != null && questions != null && questions > 0) {
      final List<int>? prev = nextScores[index];
      if (prev == null || correct * prev[1] > prev[0] * questions) {
        nextScores[index] = <int>[correct, questions];
      }
    }
    final bool advances = index == completed && index < total;
    return copyWith(
      completed: advances ? completed + 1 : completed,
      lastDoneDay: advances ? today : lastDoneDay,
      scores: nextScores,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
  }

  /// Returns true the first time [index] is credited on [today].
  bool wasCredited(String today, int index) =>
      creditedKeys.contains('$today:$index');

  ReadingSeriesProgress markCredited(String today, int index) {
    final Set<String> next = <String>{
      // Keep the set small: only today's keys matter.
      for (final String k in creditedKeys)
        if (k.startsWith('$today:')) k,
      '$today:$index',
    };
    return copyWith(creditedKeys: next);
  }

  ReadingSeriesProgress copyWith({
    int? total,
    int? completed,
    String? lastDoneDay,
    String? extraDay,
    int? extraForIndex,
    Set<String>? creditedKeys,
    Map<int, List<int>>? scores,
    int? updatedAtMs,
  }) => ReadingSeriesProgress(
    seriesId: seriesId,
    total: total ?? this.total,
    completed: completed ?? this.completed,
    lastDoneDay: lastDoneDay ?? this.lastDoneDay,
    extraDay: extraDay ?? this.extraDay,
    extraForIndex: extraForIndex ?? this.extraForIndex,
    creditedKeys: creditedKeys ?? this.creditedKeys,
    scores: scores ?? this.scores,
    updatedAtMs: updatedAtMs ?? this.updatedAtMs,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'seriesId': seriesId,
    'total': total,
    'completed': completed,
    'lastDoneDay': lastDoneDay,
    'extraDay': extraDay,
    'extraForIndex': extraForIndex,
    'creditedKeys': creditedKeys.toList(growable: false),
    'scores': <String, Object?>{
      for (final MapEntry<int, List<int>> e in scores.entries)
        '${e.key}': e.value,
    },
    'updatedAtMs': updatedAtMs,
  };

  factory ReadingSeriesProgress.fromJson(Map<String, dynamic> json) {
    final Map<int, List<int>> scores = <int, List<int>>{};
    final Object? rawScores = json['scores'];
    if (rawScores is Map) {
      for (final MapEntry<Object?, Object?> e in rawScores.entries) {
        final int? k = int.tryParse('${e.key}');
        final Object? v = e.value;
        if (k == null || v is! List || v.length < 2) continue;
        scores[k] = <int>[
          (v[0] as num).toInt(),
          (v[1] as num).toInt(),
        ];
      }
    }
    final int total = (json['total'] as num?)?.toInt() ?? 0;
    return ReadingSeriesProgress(
      seriesId: '${json['seriesId'] ?? ''}',
      total: total,
      completed: ((json['completed'] as num?)?.toInt() ?? 0).clamp(0, total),
      lastDoneDay: '${json['lastDoneDay'] ?? ''}',
      extraDay: '${json['extraDay'] ?? ''}',
      extraForIndex: (json['extraForIndex'] as num?)?.toInt() ?? -1,
      creditedKeys: <String>{
        for (final Object? k
            in (json['creditedKeys'] as List<Object?>? ?? const <Object?>[]))
          '$k',
      },
      scores: scores,
      updatedAtMs: (json['updatedAtMs'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Pass bar for the 3-question end practice (≥ 2 of 3, i.e. 60%+).
bool readingSlicePracticePassed(int correct, int questions) =>
    questions > 0 && correct / questions >= 0.6;
