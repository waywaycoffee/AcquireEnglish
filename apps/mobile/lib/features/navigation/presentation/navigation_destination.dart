import 'package:flutter/material.dart';
import 'package:lucide_flutter/lucide_flutter.dart';

enum AppNavDestination {
  home(
    route: '/home',
    label: '学习',
    title: '今日学习',
    subtitle: '今日任务、复习与最近学习节奏。',
    icon: Icons.home_outlined,
    activeIcon: Icons.home_rounded,
  ),
  homeRecommend(
    route: '/home/recommend',
    label: '推荐',
    title: '推荐',
    subtitle: '按你的水平推荐 i+1 视频、书籍与课程。',
    icon: Icons.auto_awesome_outlined,
    activeIcon: Icons.auto_awesome,
    showInNav: false,
    showInBottomNav: false,
  ),
  homeConfig(
    route: '/home/config',
    label: '配置',
    title: '学习配置',
    subtitle: '词书、学习目标、水平测试与数字人。',
    icon: Icons.tune_outlined,
    activeIcon: Icons.tune,
    showInNav: false,
    showInBottomNav: false,
  ),
  words(
    route: '/vocab',
    label: '背词',
    title: '背词',
    subtitle: '今日背单词 · 单词图谱 · 单词列表；词书入口仍保留。',
    icon: Icons.hub_outlined,
    activeIcon: Icons.hub_rounded,
  ),
  library(
    route: '/library',
    label: '视频',
    title: '视频学习',
    subtitle: '精选 · B站 / YouTube；浏览课程、集数进度与本地文件。',
    icon: LucideIcons.clapperboard,
    activeIcon: LucideIcons.clapperboard,
  ),
  oralCoach(
    route: '/oral',
    label: '口语',
    title: '口语',
    subtitle: '语块情景课 · 数字人陪练 · 双人对练。',
    icon: Icons.record_voice_over_outlined,
    activeIcon: Icons.record_voice_over_rounded,
  ),
  aiTutor(
    route: '/ai-tutor',
    label: '伴读',
    title: '伴读',
    subtitle: '系统数字人悬浮球：伴学 / 精讲；本页为深链素材中枢，不在左侧栏。',
    icon: Icons.psychology_outlined,
    activeIcon: Icons.psychology_rounded,
    showInNav: false,
    showInBottomNav: false,
  ),
  privateTutor(
    route: '/private-tutor',
    label: '私教',
    title: '私教 · 口语课',
    subtitle: 'AI 生成的真实口语课堂；左大屏板书 · 右数字人与出镜。',
    icon: Icons.school_outlined,
    activeIcon: Icons.school_rounded,
  ),
  reading(
    route: '/reading',
    label: '阅读',
    title: '阅读',
    subtitle: '分类横滑封面墙 · 我的书 · 名著 · 绘本 · VOA。',
    icon: Icons.chrome_reader_mode_outlined,
    activeIcon: Icons.chrome_reader_mode_rounded,
  ),
  tapReading(
    route: '/tapbooks',
    label: '绘本',
    title: '绘本点读',
    subtitle: '卡拉OK字幕跟读；点句听双语。',
    icon: Icons.touch_app_outlined,
    activeIcon: Icons.touch_app_rounded,
  ),
  textbooks(
    route: '/textbooks',
    label: '教材',
    title: 'K12 教材',
    subtitle: '人教/译林等课本 PDF + 课次音频；翻页跟读、字幕与缩放。',
    icon: Icons.menu_book_outlined,
    activeIcon: Icons.menu_book_rounded,
  ),
  serialManga(
    route: '/serial-manga',
    label: '漫剧',
    title: '今日漫剧',
    subtitle: '词书固定新词 · AI 连载校园漫剧。',
    icon: Icons.auto_stories_outlined,
    activeIcon: Icons.auto_stories_rounded,
  ),
  grammar(
    route: '/grammar',
    label: '语法',
    title: '语法',
    subtitle: '初高中知识点、依赖路径与可展开知识图谱。',
    icon: Icons.account_tree_outlined,
    activeIcon: Icons.account_tree_rounded,
    showInBottomNav: false,
  ),
  phrases(
    route: '/phrases',
    label: '情景记忆',
    title: '情景记忆',
    subtitle: '已并入「成长」页签；深链 /phrases → /growth?tab=scene。',
    icon: Icons.auto_stories_outlined,
    activeIcon: Icons.auto_stories_rounded,
    showInNav: false,
    showInBottomNav: false,
  ),
  growth(
    route: '/growth',
    label: '成长',
    title: '成长',
    subtitle: '情景记忆与成长可视化：收藏回原句，看投入与收获。',
    icon: Icons.trending_up_rounded,
    activeIcon: Icons.trending_up_rounded,
    showInBottomNav: false,
  ),
  discover(
    route: '/discover',
    label: '社区',
    title: '学习社区',
    subtitle: '真题资料共享、素材协作与输出互评。',
    icon: Icons.groups_outlined,
    activeIcon: Icons.groups_rounded,
    showInBottomNav: false,
  ),
  battle(
    route: '/battle',
    label: '游戏',
    title: '游戏',
    subtitle: '单词守卫森林 — 听音辨词守住屏障。',
    icon: Icons.sports_esports_outlined,
    activeIcon: Icons.sports_esports_rounded,
  ),
  exam(
    route: '/exam',
    label: '应试',
    title: '考试备考',
    subtitle: '专项、模考、错题本与社区真题；可链 K12 教材书架。',
    icon: Icons.school_outlined,
    activeIcon: Icons.school_rounded,
  ),
  review(
    route: '/review',
    label: '复习',
    title: '复习',
    subtitle: '把学过的真正记住：今日计划、主动回忆与 FSRS 评分（已并入学习首页）。',
    icon: Icons.style_outlined,
    activeIcon: Icons.style_rounded,
    showInNav: false,
    showInBottomNav: false,
  ),
  guide(
    route: '/guide',
    label: '怎么学',
    title: '怎么学',
    subtitle: '跟着视频，用轻松的三遍法练听力。',
    icon: Icons.tips_and_updates_outlined,
    activeIcon: Icons.tips_and_updates_rounded,
    showInBottomNav: false,
  ),
  settings(
    route: '/settings',
    label: '我的',
    title: '我的',
    subtitle: '管理播放偏好、界面设置和本地学习体验。',
    icon: Icons.person_outline_rounded,
    activeIcon: Icons.person_rounded,
    showInBottomNav: false,
  ),
  importCourse(
    route: '/importCourse',
    label: '导入课程',
    title: '导入课程',
    subtitle: '选择本地视频和字幕文件，预览匹配结果后再导入。',
    icon: Icons.file_upload_outlined,
    activeIcon: Icons.file_upload_rounded,
    showInNav: false,
    showInBottomNav: false,
  );

  const AppNavDestination({
    required this.route,
    required this.label,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.activeIcon,
    this.showInNav = true,
    this.showInBottomNav = true,
  });

  final String route;
  final String label;
  final String title;
  final String subtitle;
  final IconData icon;
  final IconData activeIcon;
  final bool showInNav;
  final bool showInBottomNav;

  /// Primary left-rail: 学习、视频、口语、阅读、背词、语法、私教、漫剧、绘本、应试、游戏、社区、成长.
  /// 伴读 is a system floating DH ball (not a rail module); `/ai-tutor*` stays deep-link.
  /// 「成长」内页签：情景记忆 · 成长可视化（原「历史」并入成长）。
  /// 学习/推荐/配置 are in-page tabs on `/home` (not separate rail items).
  /// Footer 我的 stays outside this list.
  static const List<AppNavDestination> sidebarRailDestinations =
      <AppNavDestination>[
        home,
        library,
        oralCoach,
        reading,
        words,
        grammar,
        privateTutor,
        serialManga,
        tapReading,
        textbooks,
        exam,
        battle,
        discover,
        growth,
      ];

  /// Legacy name kept for tests / tour helpers — same as sidebar rail.
  static const List<AppNavDestination> bottomBarDestinations =
      sidebarRailDestinations;

  static const int bottomBarVisibleCount = 5;

  /// Phone shell: 看看、读读、说说、学学、玩玩、我的.
  static const List<AppNavDestination> shellDestinations = <AppNavDestination>[
    library,
    reading,
    oralCoach,
    words,
    battle,
    settings,
  ];

  /// Which of the six doors is highlighted for [this] destination.
  AppNavDestination get shellTab {
    switch (this) {
      case library:
      case home:
      case homeRecommend:
      case homeConfig:
      case importCourse:
      case guide:
        return library;
      case reading:
      case tapReading:
      case serialManga:
        return reading;
      case oralCoach:
      case privateTutor:
      case aiTutor:
        return oralCoach;
      case words:
      case grammar:
      case textbooks:
      case exam:
      case review:
        return words;
      case battle:
      case growth:
      case phrases:
        return battle;
      case settings:
      case discover:
        return settings;
    }
  }

  String get shellLabel {
    switch (shellTab) {
      case library:
        return '看看';
      case reading:
        return '读读';
      case oralCoach:
        return '说说';
      case words:
        return '学学';
      case battle:
        return '玩玩';
      case settings:
        return '我的';
      default:
        return label;
    }
  }

  IconData get shellIcon {
    switch (shellTab) {
      case library:
        return LucideIcons.clapperboard;
      case reading:
        return LucideIcons.bookOpen;
      case oralCoach:
        return Icons.mic_none_rounded;
      case words:
        return LucideIcons.layers;
      case battle:
        return LucideIcons.gamepad2;
      case settings:
        return LucideIcons.user;
      default:
        return icon;
    }
  }

  String get shellRoute {
    switch (shellTab) {
      case library:
        // 「看看」始终回到学习首页。视频浏览仍使用独立的 /library。
        return home.route;
      case reading:
        return reading.route;
      case oralCoach:
        return oralCoach.route;
      case words:
        return words.route;
      case battle:
        return battle.route;
      case settings:
        return settings.route;
      default:
        return route;
    }
  }

  /// Destinations offered from overflow / more menus.
  static List<AppNavDestination> get moreMenuDestinations =>
      values
          .where(
            (AppNavDestination destination) =>
                destination.showInNav &&
                !sidebarRailDestinations.contains(destination) &&
                destination != settings,
          )
          .toList(growable: false);
}

/// Rail / bottom-bar taps on 视频 should open list-row home, not the legacy shelf.
const String kLibraryVideoHomeRoute = '/library?v=home';
