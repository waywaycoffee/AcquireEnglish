// Long-horizon learning journey milestones (days / study hours / listen / vocab).

enum LearningMilestoneTrack {
  days,
  studyHours,
  listenHours,
  vocab;

  String get labelCn => switch (this) {
        LearningMilestoneTrack.days => '坚持',
        LearningMilestoneTrack.studyHours => '投入',
        LearningMilestoneTrack.listenHours => '视听',
        LearningMilestoneTrack.vocab => '收获',
      };

  String get subtitleCn => switch (this) {
        LearningMilestoneTrack.days => '累计有效学习天',
        LearningMilestoneTrack.studyHours => '累计学习时长',
        LearningMilestoneTrack.listenHours => '视频视听时长',
        LearningMilestoneTrack.vocab => '词量与词书',
      };
}

enum LearningMilestoneUnit {
  days,
  hours,
  words,
  bookComplete,
}

class LearningMilestoneDef {
  const LearningMilestoneDef({
    required this.id,
    required this.track,
    required this.title,
    required this.description,
    required this.target,
    required this.unit,
  });

  final String id;
  final LearningMilestoneTrack track;
  final String title;
  final String description;
  /// Target in [unit] (days / hours / words). For [LearningMilestoneUnit.bookComplete],
  /// target is 1 (done) and book size is checked separately.
  final int target;
  final LearningMilestoneUnit unit;
}

/// Canonical long-horizon catalog for the 学习征程 page.
const List<LearningMilestoneDef> kLearningMilestoneCatalog =
    <LearningMilestoneDef>[
  // 坚持 · 累计天
  LearningMilestoneDef(
    id: 'days_3',
    track: LearningMilestoneTrack.days,
    title: '启程三日',
    description: '累计有效学习 3 天',
    target: 3,
    unit: LearningMilestoneUnit.days,
  ),
  LearningMilestoneDef(
    id: 'days_7',
    track: LearningMilestoneTrack.days,
    title: '一周积累',
    description: '累计有效学习 7 天',
    target: 7,
    unit: LearningMilestoneUnit.days,
  ),
  LearningMilestoneDef(
    id: 'days_10',
    track: LearningMilestoneTrack.days,
    title: '十天打卡',
    description: '累计有效学习 10 天',
    target: 10,
    unit: LearningMilestoneUnit.days,
  ),
  LearningMilestoneDef(
    id: 'days_30',
    track: LearningMilestoneTrack.days,
    title: '满月坚持',
    description: '累计有效学习 30 天',
    target: 30,
    unit: LearningMilestoneUnit.days,
  ),
  LearningMilestoneDef(
    id: 'days_100',
    track: LearningMilestoneTrack.days,
    title: '百日征程',
    description: '累计有效学习 100 天',
    target: 100,
    unit: LearningMilestoneUnit.days,
  ),
  LearningMilestoneDef(
    id: 'days_365',
    track: LearningMilestoneTrack.days,
    title: '全年相伴',
    description: '累计有效学习 365 天',
    target: 365,
    unit: LearningMilestoneUnit.days,
  ),

  // 投入 · 学时
  LearningMilestoneDef(
    id: 'study_1h',
    track: LearningMilestoneTrack.studyHours,
    title: '学满 1 小时',
    description: '累计学习 1 小时',
    target: 1,
    unit: LearningMilestoneUnit.hours,
  ),
  LearningMilestoneDef(
    id: 'study_10h',
    track: LearningMilestoneTrack.studyHours,
    title: '学满 10 小时',
    description: '累计学习 10 小时',
    target: 10,
    unit: LearningMilestoneUnit.hours,
  ),
  LearningMilestoneDef(
    id: 'study_100h',
    track: LearningMilestoneTrack.studyHours,
    title: '学满 100 小时',
    description: '累计学习 100 小时',
    target: 100,
    unit: LearningMilestoneUnit.hours,
  ),
  LearningMilestoneDef(
    id: 'study_1000h',
    track: LearningMilestoneTrack.studyHours,
    title: '学满 1000 小时',
    description: '累计学习 1000 小时',
    target: 1000,
    unit: LearningMilestoneUnit.hours,
  ),
  LearningMilestoneDef(
    id: 'study_10000h',
    track: LearningMilestoneTrack.studyHours,
    title: '学满 10000 小时',
    description: '累计学习 10000 小时',
    target: 10000,
    unit: LearningMilestoneUnit.hours,
  ),

  // 视听 · 听力时
  LearningMilestoneDef(
    id: 'listen_10h',
    track: LearningMilestoneTrack.listenHours,
    title: '听满 10 小时',
    description: '视频视听累计 10 小时',
    target: 10,
    unit: LearningMilestoneUnit.hours,
  ),
  LearningMilestoneDef(
    id: 'listen_100h',
    track: LearningMilestoneTrack.listenHours,
    title: '听满 100 小时',
    description: '视频视听累计 100 小时',
    target: 100,
    unit: LearningMilestoneUnit.hours,
  ),
  LearningMilestoneDef(
    id: 'listen_1000h',
    track: LearningMilestoneTrack.listenHours,
    title: '听满 1000 小时',
    description: '视频视听累计 1000 小时',
    target: 1000,
    unit: LearningMilestoneUnit.hours,
  ),
  LearningMilestoneDef(
    id: 'listen_5000h',
    track: LearningMilestoneTrack.listenHours,
    title: '听满 5000 小时',
    description: '视频视听累计 5000 小时',
    target: 5000,
    unit: LearningMilestoneUnit.hours,
  ),

  // 收获 · 词量 / 词书
  LearningMilestoneDef(
    id: 'words_100',
    track: LearningMilestoneTrack.vocab,
    title: '百词入门',
    description: '掌握 100 个词',
    target: 100,
    unit: LearningMilestoneUnit.words,
  ),
  LearningMilestoneDef(
    id: 'words_1000',
    track: LearningMilestoneTrack.vocab,
    title: '千词积累',
    description: '掌握 1000 个词',
    target: 1000,
    unit: LearningMilestoneUnit.words,
  ),
  LearningMilestoneDef(
    id: 'words_4000',
    track: LearningMilestoneTrack.vocab,
    title: '四千词关',
    description: '掌握 4000 个词',
    target: 4000,
    unit: LearningMilestoneUnit.words,
  ),
  LearningMilestoneDef(
    id: 'book_complete',
    track: LearningMilestoneTrack.vocab,
    title: '读完一本词书',
    description: '完成当前目标词书全部词汇',
    target: 1,
    unit: LearningMilestoneUnit.bookComplete,
  ),
  LearningMilestoneDef(
    id: 'words_10000',
    track: LearningMilestoneTrack.vocab,
    title: '万词掌握',
    description: '掌握 10000 个词',
    target: 10000,
    unit: LearningMilestoneUnit.words,
  ),
];
