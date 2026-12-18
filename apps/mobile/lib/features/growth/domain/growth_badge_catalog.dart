import 'package:flutter/material.dart';

enum GrowthBadgeCategory {
  stick,
  effort,
  harvest,
  oral;

  String get labelCn => switch (this) {
        stick => '坚持',
        effort => '投入',
        harvest => '收获',
        oral => '开口',
      };
}

class GrowthBadgeDef {
  const GrowthBadgeDef({
    required this.id,
    required this.title,
    required this.description,
    required this.category,
    required this.icon,
    required this.target,
    required this.nextHint,
  });

  final String id;
  final String title;
  final String description;
  final GrowthBadgeCategory category;
  final IconData icon;
  final int target;
  final String nextHint;

  bool get isMediaCompletion => switch (id) {
    'articles_1' || 'articles_5' || 'video_1' => true,
    _ => false,
  };
}

/// Canonical badge catalog for the growth system (usage-driven).
const List<GrowthBadgeDef> kGrowthBadgeCatalog = <GrowthBadgeDef>[
  GrowthBadgeDef(
    id: 'streak_3',
    title: '三日坚持',
    description: '连续打卡 3 天',
    category: GrowthBadgeCategory.stick,
    icon: Icons.local_fire_department_outlined,
    target: 3,
    nextHint: '今天完成一次有效学习即可点亮',
  ),
  GrowthBadgeDef(
    id: 'streak_7',
    title: '七日坚持',
    description: '连续打卡 7 天',
    category: GrowthBadgeCategory.stick,
    icon: Icons.local_fire_department_rounded,
    target: 7,
    nextHint: '保持每日有效学习',
  ),
  GrowthBadgeDef(
    id: 'streak_14',
    title: '双周坚持',
    description: '连续打卡 14 天',
    category: GrowthBadgeCategory.stick,
    icon: Icons.whatshot_rounded,
    target: 14,
    nextHint: '连续两周有效学习',
  ),
  GrowthBadgeDef(
    id: 'streak_30',
    title: '月度坚持',
    description: '连续打卡 30 天',
    category: GrowthBadgeCategory.stick,
    icon: Icons.emoji_events_outlined,
    target: 30,
    nextHint: '把打卡当成日常习惯',
  ),
  GrowthBadgeDef(
    id: 'minutes_60',
    title: '学满一小时',
    description: '累计学习 60 分钟',
    category: GrowthBadgeCategory.effort,
    icon: Icons.schedule_rounded,
    target: 60,
    nextHint: '去视频或阅读再学一会儿',
  ),
  GrowthBadgeDef(
    id: 'minutes_300',
    title: '学满五小时',
    description: '累计学习 300 分钟',
    category: GrowthBadgeCategory.effort,
    icon: Icons.timelapse_rounded,
    target: 300,
    nextHint: '把投入拆成每天 20–30 分钟',
  ),
  GrowthBadgeDef(
    id: 'minutes_600',
    title: '学满十小时',
    description: '累计学习 600 分钟',
    category: GrowthBadgeCategory.effort,
    icon: Icons.hourglass_bottom_rounded,
    target: 600,
    nextHint: '持续积累，不要求一次学完',
  ),
  GrowthBadgeDef(
    id: 'words_10',
    title: '十词收藏',
    description: '累计收藏 10 个单词',
    category: GrowthBadgeCategory.harvest,
    icon: Icons.menu_book_outlined,
    target: 10,
    nextHint: '在视频或阅读里点词收藏',
  ),
  GrowthBadgeDef(
    id: 'words_50',
    title: '五十词收藏',
    description: '累计收藏 50 个单词',
    category: GrowthBadgeCategory.harvest,
    icon: Icons.auto_stories_outlined,
    target: 50,
    nextHint: '情景记忆里的词会慢慢变多',
  ),
  GrowthBadgeDef(
    id: 'articles_1',
    title: '读完首篇',
    description: '读完 1 篇文章',
    category: GrowthBadgeCategory.harvest,
    icon: Icons.chrome_reader_mode_outlined,
    target: 1,
    nextHint: '打开阅读模块完成一篇',
  ),
  GrowthBadgeDef(
    id: 'articles_5',
    title: '五篇阅读',
    description: '读完 5 篇文章',
    category: GrowthBadgeCategory.harvest,
    icon: Icons.library_books_outlined,
    target: 5,
    nextHint: '继续阅读书架上的短文',
  ),
  GrowthBadgeDef(
    id: 'video_1',
    title: '首部影片完成',
    description: '完成 1 部影片',
    category: GrowthBadgeCategory.harvest,
    icon: Icons.smart_display_outlined,
    target: 1,
    nextHint: '在学习页选一集并跟读完成',
  ),
  GrowthBadgeDef(
    id: 'shadow_5',
    title: '开口五次',
    description: '累计跟读 5 次',
    category: GrowthBadgeCategory.oral,
    icon: Icons.mic_none_rounded,
    target: 5,
    nextHint: '在视频里跟读几句英文',
  ),
  GrowthBadgeDef(
    id: 'shadow_15',
    title: '开口十五次',
    description: '累计跟读 15 次',
    category: GrowthBadgeCategory.oral,
    icon: Icons.record_voice_over_outlined,
    target: 15,
    nextHint: '多开口几次，不要求一次说完美',
  ),
];

class GrowthBadgeMetrics {
  const GrowthBadgeMetrics({
    required this.streakDays,
    required this.totalStudyMinutes,
    required this.savedWords,
    required this.articlesRead,
    required this.completedVideos,
    required this.shadowingCount,
  });

  final int streakDays;
  final int totalStudyMinutes;
  final int savedWords;
  final int articlesRead;
  final int completedVideos;
  final int shadowingCount;

  int progressFor(GrowthBadgeDef def) {
    final int raw = switch (def.id) {
      'streak_3' ||
      'streak_7' ||
      'streak_14' ||
      'streak_30' =>
        streakDays,
      'minutes_60' || 'minutes_300' || 'minutes_600' => totalStudyMinutes,
      'words_10' || 'words_50' => savedWords,
      'articles_1' || 'articles_5' => articlesRead,
      'video_1' => completedVideos,
      'shadow_5' || 'shadow_15' => shadowingCount,
      _ => 0,
    };
    return raw.clamp(0, def.target);
  }
}

class GrowthBadgeView {
  const GrowthBadgeView({
    required this.def,
    required this.progress,
    required this.unlocked,
    this.unlockedAtIso = '',
  });

  final GrowthBadgeDef def;
  final int progress;
  final bool unlocked;
  final String unlockedAtIso;

  String get id => def.id;
  String get title => def.title;
  String get description => def.description;
  String get nextHint => def.nextHint;
  int get target => def.target;
  GrowthBadgeCategory get category => def.category;
  IconData get icon => def.icon;

  int get remaining => (def.target - progress).clamp(0, def.target);

  bool get nearComplete =>
      !unlocked && progress > 0 && remaining > 0 && remaining <= 2;
}
