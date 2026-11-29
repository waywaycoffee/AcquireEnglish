import '../../daily_review/domain/daily_review.dart';

/// Home「今日复习」due counts split by FSRS [ReviewKind].
class TodayReviewDueCounts {
  const TodayReviewDueCounts({
    this.words = 0,
    this.phrases = 0,
    this.sentences = 0,
    this.clips = 0,
    this.other = 0,
  });

  final int words;
  final int phrases;
  final int sentences;
  final int clips;
  final int other;

  int get vocabTotal => words + phrases + sentences;

  int get sessionDueTotal => vocabTotal + clips + other;

  bool get hasSessionDue => sessionDueTotal > 0;
}

/// Count due records by kind using [sources] as the kind lookup.
TodayReviewDueCounts countDueByKind({
  required List<ReviewRecord> due,
  required List<ReviewSource> sources,
}) {
  final Map<String, ReviewKind> kindByKey = <String, ReviewKind>{
    for (final ReviewSource s in sources) s.key: s.kind,
  };
  int words = 0;
  int phrases = 0;
  int sentences = 0;
  int clips = 0;
  int other = 0;
  for (final ReviewRecord record in due) {
    switch (kindByKey[record.key]) {
      case ReviewKind.word:
        words += 1;
      case ReviewKind.phrase:
        phrases += 1;
      case ReviewKind.sentence:
        sentences += 1;
      case ReviewKind.clip:
        clips += 1;
      case ReviewKind.skill:
      case null:
        other += 1;
    }
  }
  return TodayReviewDueCounts(
    words: words,
    phrases: phrases,
    sentences: sentences,
    clips: clips,
    other: other,
  );
}
