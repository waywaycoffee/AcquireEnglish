import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../config/theme/theme_logic.dart';
import 'package:go_router/go_router.dart';

import '../../grammar/presentation/grammar_hub_screen.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../reading/presentation/reading_bookshelf_home.dart';
import '../../word_guard/presentation/wg_pachinko_screen.dart';
import '../../word_guard/presentation/wg_pet_room_screen.dart';
import 'arcade.dart';
import 'arcade_progress.dart';
import 'shell_page.dart';
import 'shortcut_group.dart';

/// Bottom-bar「读读」— B「我的书架」概览（统计 / 继续阅读 / 四分类）.
class ReadDoorScreen extends StatelessWidget {
  const ReadDoorScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const ReadingBookshelfHome();
  }
}

/// 今日学习里的课程，加上音素示范。
const List<({String title, String subtitle, String route, IconData icon})>
kStudyCourses =
    <({String title, String subtitle, String route, IconData icon})>[
      (
        title: '国际音标',
        subtitle: 'BBC 跟读和基础练习',
        route: '/courses/british-ipa',
        icon: Icons.graphic_eq,
      ),
      (
        title: '美式音标',
        subtitle: '慢速跟读，20 个音',
        route: '/courses/american-ipa',
        icon: Icons.record_voice_over_outlined,
      ),
      (
        title: '自然拼读',
        subtitle: '字母组合和示范词',
        route: '/courses/phonics',
        icon: Icons.spellcheck,
      ),
      (
        title: '应用语块',
        subtitle: '整句学，直接用',
        route: '/learn/chunks',
        icon: Icons.chat_bubble_outline,
      ),
      (
        title: '场景对话',
        subtitle: '在情境里开口',
        route: '/learn/dialogue',
        icon: Icons.forum_outlined,
      ),
      (
        title: '核心口语 9000 句',
        subtitle: '情景课，跟读再开口',
        route: '/courses/oral-core-9000',
        icon: Icons.school_outlined,
      ),
      (
        title: '音素示范',
        subtitle: '看口型，听这一音怎么发',
        route: '/phoneme-lab',
        icon: Icons.face_retouching_natural_outlined,
      ),
    ];

class StudyDoorScreen extends StatefulWidget {
  const StudyDoorScreen({super.key});
  @override
  State<StudyDoorScreen> createState() => _StudyDoorScreenState();
}

class _StudyDoorScreenState extends State<StudyDoorScreen> {
  final Map<String, GlobalKey> sections = <String, GlobalKey>{
    for (final String name in <String>['技能树', '专项训练', '测验与巩固', '课程'])
      name: GlobalKey(),
  };
  void _jump(String name) {
    final BuildContext? target = sections[name]?.currentContext;
    if (target != null) {
      Scrollable.ensureVisible(
        target,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ShellPage(
      destination: AppNavDestination.words,
      title: '学学',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          PopupMenuButton<String>(
            tooltip: '快速定位',
            icon: Icon(
              Icons.format_list_bulleted_rounded,
              color: context.arcade.mist,
            ),
            onSelected: _jump,
            itemBuilder: (_) => <PopupMenuEntry<String>>[
              for (final String name in sections.keys)
                PopupMenuItem<String>(value: name, child: Text(name)),
            ],
          ),
          IconButton(
            tooltip: '学习配置',
            icon: Icon(Icons.tune_rounded, color: context.arcade.mist),
            onPressed: () => context.push('/home/config'),
          ),
        ],
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            StudyProgress(key: sections['技能树']),
            ShortcutGroup(
              key: sections['专项训练'],
              title: '专项训练',
              items: <DoorShortcut>[
                const DoorShortcut(
                  Icons.menu_book_rounded,
                  '选词书',
                  '/words/syllabus',
                ),
                const DoorShortcut(
                  Icons.style_outlined,
                  '单词闪卡',
                  '/words/flashcards',
                ),
                DoorShortcut.action(
                  Icons.hub_outlined,
                  '语法图谱',
                  () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const GrammarHubScreen(initialTab: 1),
                    ),
                  ),
                ),
                const DoorShortcut(Icons.assignment_outlined, '考试备考', '/exam'),
              ],
            ),
            ShortcutGroup(
              key: sections['测验与巩固'],
              title: '测验与巩固',
              items: <DoorShortcut>[
                DoorShortcut(
                  Icons.headphones_rounded,
                  '听力小测',
                  '/skill-probe?skill=listening',
                ),
                DoorShortcut(
                  Icons.chrome_reader_mode_outlined,
                  '阅读小测',
                  '/skill-probe?skill=reading',
                ),
                DoorShortcut(
                  Icons.fact_check_outlined,
                  '错题本',
                  '/exam/errorbook',
                ),
                DoorShortcut(Icons.timer_outlined, '整卷模考', '/exam/mock'),
              ],
            ),
            ShortcutGroup(
              key: sections['课程'],
              title: '课程',
              items: <DoorShortcut>[
                for (final ({
                      String title,
                      String subtitle,
                      String route,
                      IconData icon,
                    })
                    course
                    in kStudyCourses)
                  DoorShortcut(
                    course.icon,
                    course.route == '/courses/oral-core-9000'
                        ? '核心口语'
                        : course.title,
                    course.route,
                  ),
                const DoorShortcut(
                  Icons.folder_open_outlined,
                  '素材课程',
                  '/material-courses',
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 玩玩：闯关、弹珠、宠物和赛季。
class PlayDoorScreen extends StatelessWidget {
  const PlayDoorScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ShellPage(
      destination: AppNavDestination.battle,
      title: '玩玩',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: <Widget>[
          const ForestProgress(),
          const SizedBox(height: 16),
          ShortcutGroup(
            items: <DoorShortcut>[
              DoorShortcut.action(
                Icons.casino_outlined,
                '弹珠台',
                () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const WgPachinkoScreen(),
                  ),
                ),
              ),
              DoorShortcut.action(
                Icons.pets_outlined,
                '宠物房',
                () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const WgPetRoomScreen(),
                  ),
                ),
              ),
              const DoorShortcut(
                Icons.emoji_events_outlined,
                '赛季排行',
                '/season',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 我的：成长、报告、会员、社区和设置。
class MineDoorScreen extends ConsumerWidget {
  const MineDoorScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeMode mode = ref.watch(themeLogicProvider).themeMode;
    return ShellPage(
      destination: AppNavDestination.settings,
      title: '我的',
      trailing: PopupMenuButton<ThemeMode>(
        key: const ValueKey<String>('hub-appearance'),
        tooltip: '界面外观',
        icon: Icon(switch (mode) {
          ThemeMode.dark => Icons.dark_mode_outlined,
          ThemeMode.light => Icons.light_mode_outlined,
          ThemeMode.system => Icons.brightness_auto_outlined,
        }, color: context.arcade.mist),
        initialValue: mode,
        onSelected: ref.read(themeLogicProvider.notifier).setThemeMode,
        itemBuilder: (_) => <PopupMenuEntry<ThemeMode>>[
          for (final ThemeMode value in ThemeMode.values)
            CheckedPopupMenuItem<ThemeMode>(
              value: value,
              checked: mode == value,
              child: Text(switch (value) {
                ThemeMode.system => '跟随系统',
                ThemeMode.light => '浅色',
                ThemeMode.dark => '深色',
              }),
            ),
        ],
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: <Widget>[
          const ProfileProgress(),
          const ShortcutGroup(
            title: '全部功能',
            items: <DoorShortcut>[
              DoorShortcut(
                Icons.bookmarks_outlined,
                '情景记忆',
                '/growth?tab=scene',
              ),
              DoorShortcut(Icons.assessment_outlined, '学习报告', '/exam/report'),
              DoorShortcut(
                Icons.emoji_events_outlined,
                '徽章墙',
                '/growth/badges',
              ),
              DoorShortcut(
                Icons.timeline_rounded,
                '学习历程',
                '/growth/milestones',
              ),
              DoorShortcut(Icons.flag_outlined, '学习目标', '/learning-goal'),
              DoorShortcut(
                Icons.speed_outlined,
                '水平测试',
                '/vocabularyPlacement',
              ),
              DoorShortcut(Icons.tune_rounded, '学习配置', '/home/config'),
              DoorShortcut(
                Icons.workspace_premium_outlined,
                '会员中心',
                '/membership',
              ),
              DoorShortcut(Icons.groups_outlined, '资源社区', '/discover'),
              DoorShortcut(
                Icons.settings_outlined,
                '设置',
                '/settings/preferences',
              ),
            ],
          ),
        ],
      ),
    );
  }
}
