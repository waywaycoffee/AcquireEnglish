import 'learning_milestone_catalog.dart';

class LearningMilestoneProgress {
  const LearningMilestoneProgress({
    required this.def,
    required this.current,
    required this.target,
    required this.unlocked,
    this.bookTitle,
    this.bookLearned,
    this.bookTotal,
  });

  final LearningMilestoneDef def;
  final int current;
  final int target;
  final bool unlocked;
  final String? bookTitle;
  final int? bookLearned;
  final int? bookTotal;

  double get ratio => target <= 0 ? 0 : (current / target).clamp(0.0, 1.0);

  int get remaining => (target - current).clamp(0, target);

  bool get isCurrentFocus => !unlocked && current > 0;
}

class LearningBookProgress {
  const LearningBookProgress({
    required this.bookId,
    required this.title,
    required this.learned,
    required this.total,
    required this.complete,
  });

  final String bookId;
  final String title;
  final int learned;
  final int total;
  final bool complete;

  double get ratio => total <= 0 ? 0 : (learned / total).clamp(0.0, 1.0);

  /// True when the book is ~万词级 (shows「万词书」wording).
  bool get isTenThousandScale => total >= 8000;
}

class LearningJourneySnapshot {
  const LearningJourneySnapshot({
    required this.totalStudyMinutes,
    required this.totalListenMinutes,
    required this.totalStudyDays,
    required this.masteredWords,
    required this.milestones,
    this.book,
  });

  final int totalStudyMinutes;
  final int totalListenMinutes;
  final int totalStudyDays;
  final int masteredWords;
  final List<LearningMilestoneProgress> milestones;
  final LearningBookProgress? book;

  int get totalStudyHoursFloor => totalStudyMinutes ~/ 60;

  int get totalListenHoursFloor => totalListenMinutes ~/ 60;

  List<LearningMilestoneProgress> track(
    LearningMilestoneTrack track,
  ) =>
      milestones
          .where((LearningMilestoneProgress m) => m.def.track == track)
          .toList(growable: false);

  /// Nearest unfinished milestone across all tracks (smallest remaining ratio gap).
  LearningMilestoneProgress? get nextMilestone {
    LearningMilestoneProgress? best;
    double bestRatio = -1;
    for (final LearningMilestoneProgress m in milestones) {
      if (m.unlocked) continue;
      if (m.ratio > bestRatio) {
        bestRatio = m.ratio;
        best = m;
      }
    }
    return best;
  }
}

LearningJourneySnapshot buildLearningJourneySnapshot({
  required int totalStudyMinutes,
  required int totalListenMinutes,
  required int totalStudyDays,
  required int masteredWords,
  LearningBookProgress? book,
  List<LearningMilestoneDef> catalog = kLearningMilestoneCatalog,
}) {
  final List<LearningMilestoneProgress> items = <LearningMilestoneProgress>[
    for (final LearningMilestoneDef def in catalog)
      _progressFor(
        def: def,
        totalStudyMinutes: totalStudyMinutes,
        totalListenMinutes: totalListenMinutes,
        totalStudyDays: totalStudyDays,
        masteredWords: masteredWords,
        book: book,
      ),
  ];
  return LearningJourneySnapshot(
    totalStudyMinutes: totalStudyMinutes,
    totalListenMinutes: totalListenMinutes,
    totalStudyDays: totalStudyDays,
    masteredWords: masteredWords,
    milestones: items,
    book: book,
  );
}

LearningMilestoneProgress _progressFor({
  required LearningMilestoneDef def,
  required int totalStudyMinutes,
  required int totalListenMinutes,
  required int totalStudyDays,
  required int masteredWords,
  LearningBookProgress? book,
}) {
  switch (def.unit) {
    case LearningMilestoneUnit.days:
      return LearningMilestoneProgress(
        def: def,
        current: totalStudyDays.clamp(0, def.target),
        target: def.target,
        unlocked: totalStudyDays >= def.target,
      );
    case LearningMilestoneUnit.hours:
      final int minutes = def.track == LearningMilestoneTrack.listenHours
          ? totalListenMinutes
          : totalStudyMinutes;
      final int hours = minutes ~/ 60;
      return LearningMilestoneProgress(
        def: def,
        current: hours.clamp(0, def.target),
        target: def.target,
        unlocked: hours >= def.target,
      );
    case LearningMilestoneUnit.words:
      return LearningMilestoneProgress(
        def: def,
        current: masteredWords.clamp(0, def.target),
        target: def.target,
        unlocked: masteredWords >= def.target,
      );
    case LearningMilestoneUnit.bookComplete:
      final bool done = book?.complete ?? false;
      final String title = book == null
          ? def.title
          : (book.isTenThousandScale
              ? '读完万词书《${book.title}》'
              : '读完《${book.title}》');
      return LearningMilestoneProgress(
        def: LearningMilestoneDef(
          id: def.id,
          track: def.track,
          title: title,
          description: book == null
              ? def.description
              : '完成词书全部 ${book.total} 词',
          target: def.target,
          unit: def.unit,
        ),
        current: done ? 1 : 0,
        target: 1,
        unlocked: done,
        bookTitle: book?.title,
        bookLearned: book?.learned,
        bookTotal: book?.total,
      );
  }
}
