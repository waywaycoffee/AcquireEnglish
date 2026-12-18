import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../config/theme/theme_logic.dart';
import '../../season/presentation/season_screen.dart';
import '../../word_guard/presentation/pet_companion.dart';
import '../../word_guard/presentation/wg_pachinko_screen.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../reading/presentation/reading_bookshelf_home.dart';
import '../../shared/presentation/media/cover_image.dart';
import '../../shared/presentation/pad/arcade_hub_theme.dart';
import '../../word_guard/domain/wg_rotating_games.dart';
import '../../word_guard/presentation/wg_rotating_game_screen.dart';
import '../../word_guard/presentation/wg_hall_screen.dart';
import '../../word_guard/presentation/wg_pet_room_screen.dart';
import '../../shared/presentation/pad/pencil_hub.dart';
import 'shell_page.dart';

/// Bottom-bar「读读」— B「我的书架」概览（统计 / 继续阅读 / 四分类）.
class ReadDoorScreen extends ConsumerWidget {
  const ReadDoorScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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

/// 学学页签。背单词永远排在第一位。
const List<String> kStudyHubTabs = <String>[
  '背单词',
  '语法闯关',
  'K12教育',
  '国际教材',
  '大学',
  '出国留学',
  '剑桥英语',
];

/// 玩玩: 游戏系统、宠物系统、成长系统.
class PlayDoorScreen extends StatelessWidget {
  const PlayDoorScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ShellPage(
      destination: AppNavDestination.battle,
      title: '玩玩',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        children: <Widget>[
          PencilHero(
            title: '森林守卫',
            subtitle: '听音辨词，和伙伴守护森林',
            action: '进入游戏大厅',
            tint: HubTint.green,
            height: 226,
            art: 'assets/img/word_guard/wg-pet-leafCat.png',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const WgHallScreen()),
            ),
          ),
          const PencilHeading('伙伴与挑战'),
          _LinkRow(
            icon: Icons.casino_outlined,
            title: '弹珠台',
            subtitle: '用糖果收集伙伴',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const WgPachinkoScreen()),
            ),
          ),
          const SizedBox(height: 10),
          _LinkRow(
            icon: Icons.pets_outlined,
            title: '宠物房',
            subtitle: '查看伙伴，和它互动',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const WgPetRoomScreen()),
            ),
          ),
          const SizedBox(height: 10),
          _LinkRow(
            icon: Icons.emoji_events_outlined,
            title: '赛季排行',
            subtitle: '查看本周和本赛季的名次',
            onTap: () => context.push(SeasonScreen.route),
          ),
          const SizedBox(height: 10),
          _LinkRow(
            icon: Icons.directions_run,
            title: '酷跑森林',
            subtitle: '左右滑动选词门，上滑跳跃摘星光',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => WgRotatingGameScreen(
                  game: kWgRotatingGames.firstWhere(
                    (g) => g.id == 'kupao_forest',
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          _LinkRow(
            icon: Icons.insights_outlined,
            title: '这周的收获',
            subtitle: '情景记忆、投入和六维',
            onTap: () => context.push('/growth'),
          ),
        ],
      ),
    );
  }
}

/// 我的: 资源（原社区）和设置.
class MineDoorScreen extends ConsumerWidget {
  const MineDoorScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeMode mode = ref.watch(themeLogicProvider).themeMode;
    return ShellPage(
      destination: AppNavDestination.settings,
      title: '我的',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const DoorPet(DoorPetMotion.profile),
          PopupMenuButton<ThemeMode>(
            tooltip: '界面外观',
            initialValue: mode,
            icon: Icon(Icons.brightness_6_outlined, color: context.arcade.mist),
            onSelected: ref.read(themeLogicProvider.notifier).setThemeMode,
            itemBuilder: (_) => <PopupMenuEntry<ThemeMode>>[
              for (final ThemeMode value in ThemeMode.values)
                CheckedPopupMenuItem<ThemeMode>(
                  value: value,
                  checked: value == mode,
                  child: Text(switch (value) {
                    ThemeMode.system => '跟随系统',
                    ThemeMode.light => '浅色',
                    ThemeMode.dark => '深色',
                  }),
                ),
            ],
          ),
        ],
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        children: <Widget>[
          PencilHero(
            title: '学习成长',
            subtitle: '查看六维能力和学习投入',
            action: '查看成长',
            tint: HubTint.purple,
            height: 170,
            art: 'assets/img/growth-companion.webp',
            onPressed: () => context.push('/growth'),
          ),
          const SizedBox(height: 16),
          PencilGrid(
            actions: <HubAction>[
              hubLink(
                context,
                '情景记忆',
                Icons.bookmarks_outlined,
                '/growth?tab=scene',
              ),
              hubLink(
                context,
                '学习报告',
                Icons.assessment_outlined,
                '/exam/report',
              ),
              hubLink(
                context,
                '徽章墙',
                Icons.emoji_events_outlined,
                '/growth/badges',
              ),
              hubLink(context, '学习历程', Icons.timeline, '/growth/milestones'),
              hubLink(context, '学习目标', Icons.flag_outlined, '/learning-goal'),
              hubLink(
                context,
                '水平测试',
                Icons.speed_outlined,
                '/vocabularyPlacement',
              ),
              hubLink(context, '学习配置', Icons.tune, '/home/config'),
              hubLink(
                context,
                '会员中心',
                Icons.workspace_premium_outlined,
                '/membership',
              ),
            ],
          ),
          const SizedBox(height: 16),
          _LinkRow(
            icon: Icons.groups_outlined,
            title: '资源社区',
            subtitle: '真题、素材和互评',
            onTap: () => context.push('/discover'),
          ),
          const SizedBox(height: 10),
          _LinkRow(
            icon: Icons.settings_outlined,
            title: '设置',
            subtitle: '学习偏好、播放与同步',
            onTap: () => context.push('/settings/preferences'),
          ),
          const SizedBox(height: 10),
          _LinkRow(
            icon: Icons.replay,
            title: '复习中心',
            subtitle: '继续今日复习',
            onTap: () => context.push('/review'),
          ),
        ],
      ),
    );
  }
}

class _LinkRow extends StatelessWidget {
  const _LinkRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.coverUrl = '',
  });

  final IconData icon;
  final String title;
  final String coverUrl;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.arcade.panel,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: context.arcade.edge),
          ),
          child: Row(
            children: <Widget>[
              if (coverUrl.trim().isEmpty)
                Icon(icon, color: context.arcade.coral, size: 20)
              else
                SizedBox(
                  width: 40,
                  height: 56,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: CoverImage(
                      path: coverUrl,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) =>
                          Icon(icon, color: context.arcade.coral, size: 20),
                    ),
                  ),
                ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: TextStyle(
                        color: context.arcade.snow,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: context.arcade.mist,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
