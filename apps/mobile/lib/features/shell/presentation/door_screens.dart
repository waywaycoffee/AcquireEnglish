import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../grammar/presentation/grammar_hub_screen.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../reading/presentation/reading_bookshelf_home.dart';
import '../../shared/presentation/media/cover_image.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../word_guard/presentation/wg_hall_screen.dart';
import '../../word_guard/presentation/wg_pachinko_screen.dart';
import '../../word_guard/presentation/wg_pet_room_screen.dart';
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

class StudyDoorScreen extends StatelessWidget {
  const StudyDoorScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ShellPage(
      destination: AppNavDestination.words,
      title: '学学',
      trailing: IconButton(
        tooltip: '学习配置',
        icon: const Icon(Icons.tune_rounded),
        onPressed: () => context.push('/home/config'),
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        children: <Widget>[
          _LinkRow(
            icon: Icons.today_rounded,
            title: '今日学习',
            subtitle: '今日任务、推荐内容和学习日志',
            onTap: () => context.push('/home'),
          ),
          const SizedBox(height: 12),
          ShortcutGroup(
            items: <DoorShortcut>[
              const DoorShortcut(Icons.layers_outlined, '单词', '/vocab'),
              const DoorShortcut(Icons.history_rounded, '复习', '/review'),
              const DoorShortcut(Icons.route_outlined, '语法闯关', '/grammar'),
              const DoorShortcut(Icons.assignment_outlined, '考试备考', '/exam'),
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
              const DoorShortcut(Icons.edit_note_rounded, '写作训练', '/writing'),
            ],
          ),
          const ShortcutGroup(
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
              DoorShortcut(Icons.fact_check_outlined, '错题本', '/exam/errorbook'),
              DoorShortcut(Icons.timer_outlined, '整卷模考', '/exam/mock'),
            ],
          ),
          ShortcutGroup(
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
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        children: <Widget>[
          _OpenCard(
            eyebrow: '游戏系统',
            title: '森林守卫',
            subtitle: '学习攒糖果，听音辨词，守住这一关',
            action: '进入游戏大厅',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const WgHallScreen()),
              );
            },
          ),
          const SizedBox(height: 12),
          for (final (IconData, String, String, Widget) entry
              in const <(IconData, String, String, Widget)>[
                (Icons.casino_outlined, '弹珠台', '用糖果收集伙伴', WgPachinkoScreen()),
                (Icons.pets_outlined, '宠物房', '查看伙伴，和它互动', WgPetRoomScreen()),
              ]) ...<Widget>[
            _LinkRow(
              icon: entry.$1,
              title: entry.$2,
              subtitle: entry.$3,
              onTap: () => Navigator.of(
                context,
              ).push(MaterialPageRoute<void>(builder: (_) => entry.$4)),
            ),
            const SizedBox(height: 12),
          ],
          _LinkRow(
            icon: Icons.leaderboard_outlined,
            title: '赛季排行',
            subtitle: '查看本周和本赛季的名次',
            onTap: () => context.push('/season'),
          ),
        ],
      ),
    );
  }
}

/// 我的：成长、报告、会员、社区和设置。
class MineDoorScreen extends StatelessWidget {
  const MineDoorScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ShellPage(
      destination: AppNavDestination.settings,
      title: '我的',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        children: <Widget>[
          _LinkRow(
            icon: Icons.insights_outlined,
            title: '学习成长',
            subtitle: '六维能力和学习投入',
            onTap: () => context.push('/growth?tab=viz'),
          ),
          const SizedBox(height: 12),
          const ShortcutGroup(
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
            ],
          ),
          const SizedBox(height: 12),
          _LinkRow(
            icon: Icons.groups_outlined,
            title: '资源社区',
            subtitle: '真题、素材和互评',
            onTap: () => context.push('/discover'),
          ),
          const SizedBox(height: 12),
          _LinkRow(
            icon: Icons.settings_outlined,
            title: '设置',
            subtitle: '学习偏好、播放与同步',
            onTap: () => context.push('/settings/preferences'),
          ),
        ],
      ),
    );
  }
}

class _OpenCard extends StatelessWidget {
  const _OpenCard({
    required this.eyebrow,
    required this.title,
    required this.subtitle,
    required this.action,
    required this.onPressed,
  });

  final String eyebrow;
  final String title;
  final String subtitle;
  final String action;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              eyebrow,
              style: TextStyle(
                color: AppDesignTokens.navAccent,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              title,
              style: TextStyle(
                color: AppDesignTokens.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: TextStyle(
                color: AppDesignTokens.textSecondary,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 44,
              child: FilledButton(
                onPressed: onPressed,
                style: FilledButton.styleFrom(
                  backgroundColor: AppDesignTokens.navAccent,
                  foregroundColor: AppDesignTokens.onAccent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: Text(
                  action,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ),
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
      color: AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppDesignTokens.borderGray),
          ),
          child: Row(
            children: <Widget>[
              if (coverUrl.trim().isEmpty)
                Icon(icon, color: AppDesignTokens.navAccent, size: 20)
              else
                SizedBox(
                  width: 40,
                  height: 56,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: CoverImage(
                      path: coverUrl,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Icon(
                        icon,
                        color: AppDesignTokens.navAccent,
                        size: 20,
                      ),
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
                        color: AppDesignTokens.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: AppDesignTokens.textSecondary,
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
