import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../daily_review/domain/daily_review.dart';
import '../../daily_review/domain/vocab_unified_queue.dart';
import '../../daily_review/presentation/daily_review_provider.dart';
import '../../home/presentation/learning_dashboard_provider.dart';
import '../../library/presentation/library_catalog_provider.dart';
import '../../library/presentation/library_mock_data.dart';
import '../../phrases/presentation/phrase_book_provider.dart';

final Provider<UserGrowth> userGrowthProvider = Provider<UserGrowth>((Ref ref) {
  final LearningActivityState activity = ref.watch(learningActivityProvider);
  final List<PhraseEntry> phrases = ref.watch(phraseBookProvider);
  final List<LibraryCourseData> courses = ref.watch(libraryCatalogProvider);
  final VocabularyMasteryCounts mastery = computeVocabularyMasteryCounts(
    records: ref.watch(
      dailyReviewProvider.select((DailyReviewState s) => s.records),
    ),
    now: DateTime.now(),
  );
  return UserGrowth.fromLearningActivity(
    activity: activity,
    phraseCount: phrases.length,
    activeCourse: _activeCourse(courses),
    completedVideoCount: courses.fold<int>(
      0,
      (int total, LibraryCourseData course) =>
          total +
          course.episodes
              .where((LibraryEpisodeItem item) => item.completed)
              .length,
    ),
    activeVocabCount: mastery.activeVocabCount,
    passiveVocabCount: mastery.passiveVocabCount,
    thoroughMasteredCount: mastery.thoroughMasteredCount,
  );
});

LibraryCourseData? _activeCourse(List<LibraryCourseData> courses) {
  if (courses.isEmpty) {
    return null;
  }
  return courses.reduce(
    (LibraryCourseData current, LibraryCourseData candidate) =>
        candidate.progressPercent > current.progressPercent
        ? candidate
        : current,
  );
}

class GrowthDayMinutes {
  const GrowthDayMinutes({required this.dayKey, required this.minutes});

  final String dayKey;
  final int minutes;

  String get weekdayLabel {
    final DateTime? day = DateTime.tryParse(dayKey);
    if (day == null) return '';
    const List<String> labels = <String>[
      '一',
      '二',
      '三',
      '四',
      '五',
      '六',
      '日',
    ];
    return labels[day.weekday - 1];
  }
}

class GrowthModuleShare {
  const GrowthModuleShare({
    required this.label,
    required this.minutes,
    required this.ratio,
  });

  final String label;
  final int minutes;
  final double ratio;
}

class GrowthBadge {
  const GrowthBadge({
    required this.id,
    required this.title,
    required this.description,
    required this.progress,
    required this.target,
    required this.unlocked,
    required this.nextHint,
  });

  final String id;
  final String title;
  final String description;
  final int progress;
  final int target;
  final bool unlocked;
  final String nextHint;
}

class UserGrowth {
  const UserGrowth({
    required this.level,
    required this.experience,
    required this.currentXP,
    required this.nextLevelXP,
    required this.streakDays,
    required this.totalStudyMinutes,
    required this.learnedSentenceCount,
    required this.savedPhraseCount,
    required this.completedVideoCount,
    required this.activeCourseTitle,
    required this.activeCourseProgressPercent,
    required this.activeCourseCompletedEpisodes,
    required this.activeCourseTotalEpisodes,
    required this.today,
    required this.weekDays,
    required this.weekTotalMinutes,
    required this.moduleShares,
    required this.totalSavedWords,
    required this.totalArticlesRead,
    required this.totalShadowingCount,
    required this.badges,
    this.activeVocabCount = 0,
    this.passiveVocabCount = 0,
    this.thoroughMasteredCount = 0,
  });

  factory UserGrowth.fromLearningActivity({
    required LearningActivityState activity,
    required int phraseCount,
    required LibraryCourseData? activeCourse,
    required int completedVideoCount,
    int activeVocabCount = 0,
    int passiveVocabCount = 0,
    int thoroughMasteredCount = 0,
  }) {
    final int minutes = activity.records.values.fold<int>(
      0,
      (int total, LearningDailyRecord record) =>
          total + record.studyMilliseconds ~/ Duration.millisecondsPerMinute,
    );
    final int sentences = activity.records.values.fold<int>(
      0,
      (int total, LearningDailyRecord record) =>
          total + record.learnedSentenceKeys.length,
    );
    final int experience = activity.records.values.fold<int>(
      0,
      (int total, LearningDailyRecord record) =>
          total + experienceForDailyRecord(record),
    );
    int level = 1;
    int usedXP = 0;
    int nextLevelXP = _xpNeededForLevel(level);
    while (level < 10 && experience >= usedXP + nextLevelXP) {
      usedXP += nextLevelXP;
      level += 1;
      nextLevelXP = _xpNeededForLevel(level);
    }

    final DateTime today = DateTime.now();
    final DateTime todayDate = DateTime(today.year, today.month, today.day);
    final List<GrowthDayMinutes> weekDays = <GrowthDayMinutes>[];
    for (int i = 6; i >= 0; i--) {
      final DateTime day = todayDate.subtract(Duration(days: i));
      final String key =
          '${day.year.toString().padLeft(4, '0')}-'
          '${day.month.toString().padLeft(2, '0')}-'
          '${day.day.toString().padLeft(2, '0')}';
      final LearningDailyRecord record =
          activity.records[key] ?? LearningDailyRecord.empty(key);
      weekDays.add(
        GrowthDayMinutes(
          dayKey: key,
          minutes: record.studyMilliseconds ~/ Duration.millisecondsPerMinute,
        ),
      );
    }
    final int weekTotalMinutes = weekDays.fold<int>(
      0,
      (int sum, GrowthDayMinutes day) => sum + day.minutes,
    );

    int videoMs = 0;
    int readingMs = 0;
    int vocabMs = 0;
    int totalMs = 0;
    int savedWords = 0;
    final Set<String> articles = <String>{};
    int shadowing = 0;
    for (final LearningDailyRecord record in activity.records.values) {
      videoMs += record.videoStudyMilliseconds;
      readingMs += record.readingStudyMilliseconds;
      vocabMs += record.vocabStudyMilliseconds;
      totalMs += record.studyMilliseconds;
      savedWords += record.savedWordCount;
      articles.addAll(record.readArticleKeys);
      shadowing += record.shadowingCount;
    }
    final int otherMs =
        (totalMs - videoMs - readingMs - vocabMs).clamp(0, totalMs);
    final int shareBase = totalMs <= 0 ? 1 : totalMs;
    List<GrowthModuleShare> shares = <GrowthModuleShare>[
      GrowthModuleShare(
        label: '视频',
        minutes: videoMs ~/ Duration.millisecondsPerMinute,
        ratio: videoMs / shareBase,
      ),
      GrowthModuleShare(
        label: '阅读',
        minutes: readingMs ~/ Duration.millisecondsPerMinute,
        ratio: readingMs / shareBase,
      ),
      GrowthModuleShare(
        label: '背词',
        minutes: vocabMs ~/ Duration.millisecondsPerMinute,
        ratio: vocabMs / shareBase,
      ),
      GrowthModuleShare(
        label: '其他',
        minutes: otherMs ~/ Duration.millisecondsPerMinute,
        ratio: otherMs / shareBase,
      ),
    ];
    if (totalMs <= 0) {
      shares = const <GrowthModuleShare>[
        GrowthModuleShare(label: '视频', minutes: 0, ratio: 0),
        GrowthModuleShare(label: '阅读', minutes: 0, ratio: 0),
        GrowthModuleShare(label: '背词', minutes: 0, ratio: 0),
        GrowthModuleShare(label: '其他', minutes: 0, ratio: 0),
      ];
    }

    final int streak = activity.streakDays;
    final List<GrowthBadge> badges = <GrowthBadge>[
      _badge(
        id: 'streak_3',
        title: '三日坚持',
        description: '连续打卡 3 天',
        progress: streak,
        target: 3,
        nextHint: '今天完成一次有效学习即可点亮',
      ),
      _badge(
        id: 'streak_7',
        title: '七日坚持',
        description: '连续打卡 7 天',
        progress: streak,
        target: 7,
        nextHint: '保持每日有效学习',
      ),
      _badge(
        id: 'minutes_60',
        title: '学满一小时',
        description: '累计学习 60 分钟',
        progress: minutes,
        target: 60,
        nextHint: '去视频或阅读再学一会儿',
      ),
      _badge(
        id: 'minutes_300',
        title: '学满五小时',
        description: '累计学习 300 分钟',
        progress: minutes,
        target: 300,
        nextHint: '把投入拆成每天 20–30 分钟',
      ),
      _badge(
        id: 'words_10',
        title: '十词收藏',
        description: '累计收藏 10 个单词',
        progress: savedWords,
        target: 10,
        nextHint: '在视频或阅读里点词收藏',
      ),
      _badge(
        id: 'articles_1',
        title: '读完首篇',
        description: '读完 1 篇文章',
        progress: articles.length,
        target: 1,
        nextHint: '打开阅读模块完成一篇',
      ),
      _badge(
        id: 'articles_5',
        title: '五篇阅读',
        description: '读完 5 篇文章',
        progress: articles.length,
        target: 5,
        nextHint: '继续阅读书架上的短文',
      ),
      _badge(
        id: 'video_1',
        title: '首部影片完成',
        description: '完成 1 部影片',
        progress: completedVideoCount,
        target: 1,
        nextHint: '在学习页选一集并跟读完成',
      ),
    ];

    return UserGrowth(
      level: level,
      experience: experience,
      currentXP: experience - usedXP,
      nextLevelXP: nextLevelXP,
      streakDays: streak,
      totalStudyMinutes: minutes,
      learnedSentenceCount: sentences,
      savedPhraseCount: phraseCount,
      completedVideoCount: completedVideoCount,
      activeCourseTitle: activeCourse?.title,
      activeCourseProgressPercent: activeCourse?.progressPercent ?? 0,
      activeCourseCompletedEpisodes: activeCourse?.completedEpisodes ?? 0,
      activeCourseTotalEpisodes: activeCourse?.totalEpisodes ?? 0,
      today: GrowthToday.fromRecord(activity.today),
      weekDays: weekDays,
      weekTotalMinutes: weekTotalMinutes,
      moduleShares: shares,
      totalSavedWords: savedWords,
      totalArticlesRead: articles.length,
      totalShadowingCount: shadowing,
      badges: badges,
      activeVocabCount: activeVocabCount,
      passiveVocabCount: passiveVocabCount,
      thoroughMasteredCount: thoroughMasteredCount,
    );
  }

  static GrowthBadge _badge({
    required String id,
    required String title,
    required String description,
    required int progress,
    required int target,
    required String nextHint,
  }) {
    final int clamped = progress.clamp(0, target);
    return GrowthBadge(
      id: id,
      title: title,
      description: description,
      progress: clamped,
      target: target,
      unlocked: progress >= target,
      nextHint: nextHint,
    );
  }

  static const int _dailyStudyMinuteLimit = 30;
  static const int _dailySentenceLimit = 20;
  static const int _dailyPhraseLimit = 5;
  static const int _studyMinuteXP = 1;
  static const int _sentenceXP = 2;
  static const int _phraseXP = 2;
  static const int _checkInXP = 5;

  final int level;
  final int experience;
  final int currentXP;
  final int nextLevelXP;
  final int streakDays;
  final int totalStudyMinutes;
  final int learnedSentenceCount;
  final int savedPhraseCount;
  final int completedVideoCount;
  final String? activeCourseTitle;
  final int activeCourseProgressPercent;
  final int activeCourseCompletedEpisodes;
  final int activeCourseTotalEpisodes;
  final GrowthToday today;
  final List<GrowthDayMinutes> weekDays;
  final int weekTotalMinutes;
  final List<GrowthModuleShare> moduleShares;
  final int totalSavedWords;
  final int totalArticlesRead;
  final int totalShadowingCount;
  final List<GrowthBadge> badges;
  final int activeVocabCount;
  final int passiveVocabCount;
  final int thoroughMasteredCount;

  bool get hasReachedTopLevel => level == 10;

  double get levelProgress => hasReachedTopLevel ? 1 : currentXP / nextLevelXP;

  int? get nextLevelTotalXP =>
      hasReachedTopLevel ? null : experienceToReachLevel(level + 1);

  int get remainingXPToNextLevel =>
      hasReachedTopLevel ? 0 : nextLevelTotalXP! - experience;

  UserLevel get userLevel => UserLevel(
    level: level,
    title: title,
    englishTitle: englishTitle,
    xp: experience,
    nextLevelXp: nextLevelXP,
  );

  String get title => growthLevelProfile(level).title;

  String get englishTitle => growthLevelProfile(level).englishTitle;

  static int experienceToReachLevel(int level) {
    int total = 0;
    for (int item = 1; item < level; item++) {
      total += _xpNeededForLevel(item);
    }
    return total;
  }

  static int _xpNeededForLevel(int level) => 1847 + ((level - 1) * 400);

  static int studyXPForMinutes(int minutes) =>
      minutes.clamp(0, _dailyStudyMinuteLimit) * _studyMinuteXP;

  static int sentenceXPForCount(int count) =>
      count.clamp(0, _dailySentenceLimit) * _sentenceXP;

  static int phraseXPForCount(int count) =>
      count.clamp(0, _dailyPhraseLimit) * _phraseXP;

  static int experienceForDailyRecord(LearningDailyRecord record) {
    final int minutes =
        record.studyMilliseconds ~/ Duration.millisecondsPerMinute;
    return studyXPForMinutes(minutes) +
        sentenceXPForCount(record.learnedSentenceKeys.length) +
        phraseXPForCount(record.savedPhraseCount) +
        (record.checkedIn ? _checkInXP : 0);
  }
}

class GrowthLevelProfile {
  const GrowthLevelProfile(
    this.level,
    this.title,
    this.englishTitle,
    this.ability,
    this.assetPath,
    this.colors,
  );
  final int level;
  final String title;
  final String englishTitle;
  final String ability;
  final String assetPath;
  final List<int> colors;
}

GrowthLevelProfile growthLevelProfile(int level) {
  const List<(String, String, String, String, List<int>)> profiles =
      <(String, String, String, String, List<int>)>[
        (
          '英语启程者',
          'English Starter',
          '听懂高频单词与基础短句',
          'assets/img/growth-companion.webp',
          <int>[0xFF201044, 0xFF61329A],
        ),
        (
          '基础学习者',
          'Foundation Learner',
          '掌握高频词汇与常用短句',
          'assets/img/growth-companion.webp',
          <int>[0xFF17345C, 0xFF286EAC],
        ),
        (
          '基础表达者',
          'Basic Speaker',
          '能使用简单句型表达需求',
          'assets/img/growth-companion-daily.webp',
          <int>[0xFF0D3D49, 0xFF168B91],
        ),
        (
          '生活场景者',
          'Everyday Learner',
          '理解常见生活场景中的英语',
          'assets/img/growth-companion-daily.webp',
          <int>[0xFF173B55, 0xFF4D7BB1],
        ),
        (
          '场景应答者',
          'Situation Responder',
          '能在熟悉场景作出简短回应',
          'assets/img/growth-companion-confident.webp',
          <int>[0xFF3C174D, 0xFF8E3D9D],
        ),
        (
          '简单交流者',
          'Simple Communicator',
          '可完成简短的日常对话',
          'assets/img/growth-companion-confident.webp',
          <int>[0xFF4A2633, 0xFFB35F3A],
        ),
        (
          '对话参与者',
          'Conversation Participant',
          '能跟上熟悉话题的基础对话',
          'assets/img/growth-companion-daily.webp',
          <int>[0xFF173B5A, 0xFF2B8DA9],
        ),
        (
          '稳定交流者',
          'Steady Communicator',
          '能围绕熟悉话题持续交流',
          'assets/img/growth-companion-confident.webp',
          <int>[0xFF34245D, 0xFF7657BB],
        ),
        (
          '自信沟通者',
          'Confident Communicator',
          '可清晰表达经历、计划与观点',
          'assets/img/growth-companion.webp',
          <int>[0xFF513517, 0xFFB98632],
        ),
        (
          '日常沟通者',
          'Daily Communicator',
          '能够理解并完成大多数日常沟通',
          'assets/img/growth-companion-confident.webp',
          <int>[0xFF282A35, 0xFF8A784E],
        ),
      ];
  final int normalizedLevel = level.clamp(1, 10);
  final (String, String, String, String, List<int>) item =
      profiles[normalizedLevel - 1];
  return GrowthLevelProfile(
    normalizedLevel,
    item.$1,
    item.$2,
    item.$3,
    item.$4,
    item.$5,
  );
}

class UserLevel {
  const UserLevel({
    required this.level,
    required this.title,
    required this.englishTitle,
    required this.xp,
    required this.nextLevelXp,
  });

  final int level;
  final String title;
  final String englishTitle;
  final int xp;
  final int nextLevelXp;
}

class GrowthToday {
  const GrowthToday({
    required this.studyMinutes,
    required this.sentenceCount,
    required this.phraseCount,
    required this.checkedIn,
  });

  factory GrowthToday.fromRecord(LearningDailyRecord record) => GrowthToday(
    studyMinutes: record.studyMilliseconds ~/ Duration.millisecondsPerMinute,
    sentenceCount: record.learnedSentenceKeys.length,
    phraseCount: record.savedPhraseCount,
    checkedIn: record.checkedIn,
  );

  final int studyMinutes;
  final int sentenceCount;
  final int phraseCount;
  final bool checkedIn;
}
