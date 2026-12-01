import 'package:common_learn_english/features/growth/domain/learning_milestone_catalog.dart';
import 'package:common_learn_english/features/growth/domain/learning_milestone_progress.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('builds day / hour / listen / vocab progress', () {
    final LearningJourneySnapshot snap = buildLearningJourneySnapshot(
      totalStudyMinutes: 65 * 60, // 65h
      totalListenMinutes: 12 * 60, // 12h
      totalStudyDays: 12,
      masteredWords: 1200,
      book: const LearningBookProgress(
        bookId: 'demo',
        title: '情景插画词书',
        learned: 800,
        total: 4000,
        complete: false,
      ),
    );

    expect(snap.totalStudyHoursFloor, 65);
    expect(snap.totalListenHoursFloor, 12);
    expect(snap.totalStudyDays, 12);

    final LearningMilestoneProgress days10 = snap.milestones.firstWhere(
      (LearningMilestoneProgress m) => m.def.id == 'days_10',
    );
    expect(days10.unlocked, isTrue);

    final LearningMilestoneProgress study100 = snap.milestones.firstWhere(
      (LearningMilestoneProgress m) => m.def.id == 'study_100h',
    );
    expect(study100.unlocked, isFalse);
    expect(study100.current, 65);
    expect(study100.remaining, 35);

    final LearningMilestoneProgress listen10 = snap.milestones.firstWhere(
      (LearningMilestoneProgress m) => m.def.id == 'listen_10h',
    );
    expect(listen10.unlocked, isTrue);

    final LearningMilestoneProgress words1k = snap.milestones.firstWhere(
      (LearningMilestoneProgress m) => m.def.id == 'words_1000',
    );
    expect(words1k.unlocked, isTrue);

    final LearningMilestoneProgress book = snap.milestones.firstWhere(
      (LearningMilestoneProgress m) => m.def.id == 'book_complete',
    );
    expect(book.unlocked, isFalse);
    expect(book.def.title, contains('情景插画词书'));
  });

  test('ten-thousand book uses 万词书 title when complete-sized', () {
    final LearningJourneySnapshot snap = buildLearningJourneySnapshot(
      totalStudyMinutes: 0,
      totalListenMinutes: 0,
      totalStudyDays: 0,
      masteredWords: 0,
      book: const LearningBookProgress(
        bookId: 'big',
        title: '万词核心',
        learned: 10000,
        total: 10000,
        complete: true,
      ),
    );
    final LearningMilestoneProgress book = snap.milestones.firstWhere(
      (LearningMilestoneProgress m) => m.def.id == 'book_complete',
    );
    expect(book.unlocked, isTrue);
    expect(book.def.title, contains('万词书'));
  });

  test('nextMilestone prefers closest unfinished ratio', () {
    final LearningJourneySnapshot snap = buildLearningJourneySnapshot(
      totalStudyMinutes: 9 * 60,
      totalListenMinutes: 0,
      totalStudyDays: 2,
      masteredWords: 0,
    );
    final LearningMilestoneProgress? next = snap.nextMilestone;
    expect(next, isNotNull);
    expect(next!.def.id, 'study_10h');
  });

  test('catalog covers the four planned tracks', () {
    expect(
      kLearningMilestoneCatalog
          .where((LearningMilestoneDef d) => d.track == LearningMilestoneTrack.days)
          .length,
      greaterThanOrEqualTo(6),
    );
    expect(
      kLearningMilestoneCatalog.any((LearningMilestoneDef d) => d.id == 'study_10000h'),
      isTrue,
    );
    expect(
      kLearningMilestoneCatalog.any((LearningMilestoneDef d) => d.id == 'listen_1000h'),
      isTrue,
    );
  });
}
