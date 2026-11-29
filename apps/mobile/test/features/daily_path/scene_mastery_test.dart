import 'package:common_learn_english/features/daily_path/domain/course_plan.dart';
import 'package:common_learn_english/features/daily_path/domain/scene_mastery.dart';
import 'package:common_learn_english/features/daily_path/domain/today_review_summary.dart';
import 'package:common_learn_english/features/daily_review/domain/daily_review.dart';
import 'package:common_learn_english/features/daily_review/domain/memory_item.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fsrs/fsrs.dart' as fsrs;

void main() {
  final DateTime now = DateTime(2026, 11, 29, 10);

  ReviewRecord record({
    required String key,
    required DateTime due,
    DateTime? firstLearnedAt,
  }) {
    return ReviewRecord(
      key: key,
      order: 1,
      addedAt: now.subtract(const Duration(days: 3)),
      card: fsrs.Card(cardId: 1, due: due.toUtc()),
      firstLearnedAt: firstLearnedAt,
      reviews: 1,
    );
  }

  test('scene mastery empty when no traces in 14d window', () {
    final SceneMasterySnapshot snap = computeSceneMastery(
      plans: const <CoursePlan>[],
      memoryItems: const <MemoryItem>[],
      records: const <String, ReviewRecord>{},
      now: now,
    );
    expect(snap.isEmpty, isTrue);
    expect(snap.percent, 0);
  });

  test('scene mastery counts learned units in window and clip-clear as mastered',
      () {
    final CoursePlan plan = CoursePlan(
      courseId: 'c1',
      title: 'Demo',
      type: CoursePlanType.video,
      sourceId: 'ep-a',
      units: <CourseUnit>[
        CourseUnit(
          unitId: 'u1',
          topic: 'scene1',
          firstLearnedAt: now.subtract(const Duration(days: 2)),
          nextDue: now.add(const Duration(days: 3)),
        ),
        CourseUnit(
          unitId: 'u2',
          topic: 'scene2',
          firstLearnedAt: now.subtract(const Duration(days: 1)),
          nextDue: now.subtract(const Duration(days: 1)), // overdue
        ),
        CourseUnit(
          unitId: 'u3',
          topic: 'old',
          firstLearnedAt: now.subtract(const Duration(days: 40)),
          nextDue: now.subtract(const Duration(days: 30)),
        ),
      ],
    );

    final SceneMasterySnapshot snap = computeSceneMastery(
      plans: <CoursePlan>[plan],
      memoryItems: const <MemoryItem>[],
      records: const <String, ReviewRecord>{},
      now: now,
    );
    expect(snap.total, 2); // u1 + u2 in window; u3 outside
    expect(snap.mastered, 1); // u1 mastered; u2 overdue
    expect(snap.label, contains('近14天'));
    expect(snap.label, contains('1/2'));
  });

  test('due counts split by ReviewKind', () {
    final List<ReviewSource> sources = <ReviewSource>[
      const ReviewSource(
        key: 'w1',
        kind: ReviewKind.word,
        question: 'a',
        answer: 'b',
        english: 'a',
        chinese: '甲',
        sourceLabel: 't',
      ),
      const ReviewSource(
        key: 'p1',
        kind: ReviewKind.phrase,
        question: 'a',
        answer: 'b',
        english: 'a',
        chinese: '甲',
        sourceLabel: 't',
      ),
      const ReviewSource(
        key: 's1',
        kind: ReviewKind.sentence,
        question: 'a',
        answer: 'b',
        english: 'a',
        chinese: '甲',
        sourceLabel: 't',
      ),
      const ReviewSource(
        key: 'c1',
        kind: ReviewKind.clip,
        question: 'a',
        answer: 'b',
        english: 'a',
        chinese: '甲',
        sourceLabel: 't',
      ),
    ];
    final List<ReviewRecord> due = <ReviewRecord>[
      record(key: 'w1', due: now.subtract(const Duration(hours: 1))),
      record(key: 'w2', due: now.subtract(const Duration(hours: 1))),
      record(key: 'p1', due: now.subtract(const Duration(hours: 1))),
      record(key: 's1', due: now.subtract(const Duration(hours: 1))),
      record(key: 'c1', due: now.subtract(const Duration(hours: 1))),
    ];
    final TodayReviewDueCounts counts = countDueByKind(
      due: due,
      sources: <ReviewSource>[
        ...sources,
        const ReviewSource(
          key: 'w2',
          kind: ReviewKind.word,
          question: 'a',
          answer: 'b',
          english: 'a',
          chinese: '甲',
          sourceLabel: 't',
        ),
      ],
    );
    expect(counts.words, 2);
    expect(counts.phrases, 1);
    expect(counts.sentences, 1);
    expect(counts.clips, 1);
    expect(counts.hasSessionDue, isTrue);
  });
}
