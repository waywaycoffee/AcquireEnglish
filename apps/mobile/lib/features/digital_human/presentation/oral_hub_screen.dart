import 'package:flutter/material.dart';

import '../../navigation/presentation/navigation_destination.dart';
import '../../oral_plan/presentation/oral_plan_screen.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shell/presentation/shell_page.dart';
import '../../shell/presentation/shortcut_group.dart';
import 'oral_session_flow.dart';

class OralHubScreen extends StatelessWidget {
  const OralHubScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ShellPage(
      destination: AppNavDestination.oralCoach,
      title: '说说',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        children: <Widget>[
          _OralEntryCard(
            card: AppDesignTokens.appWhite,
            border: AppDesignTokens.borderGray,
            accent: AppDesignTokens.navAccent,
            ink: AppDesignTokens.textPrimary,
            muted: AppDesignTokens.textSecondary,
            icon: Icons.mic_none_rounded,
            title: '开口聊一聊',
            subtitle: '选个话题，和 AI 练一段英语对话',
            onTap: () => openOralSession(
              context,
              const OralSessionRequest(title: '自由对话', subtitle: '选一个你想聊的话题'),
            ),
          ),
          ShortcutGroup(
            title: '口语练习',
            items: <DoorShortcut>[
              DoorShortcut.action(
                Icons.calendar_month_rounded,
                '本周口语',
                () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const OralPlanScreen(),
                  ),
                ),
              ),
              const DoorShortcut(
                Icons.school_outlined,
                '私教课',
                '/private-tutor',
              ),
              const DoorShortcut(
                Icons.people_outline_rounded,
                '双人对练',
                '/peer-oral',
              ),
              const DoorShortcut(
                Icons.menu_book_rounded,
                '核心句库',
                '/courses/oral-core-9000',
              ),
              const DoorShortcut(
                Icons.photo_camera_outlined,
                '拍照识词',
                '/ai-tutor/photo',
              ),
              const DoorShortcut(
                Icons.record_voice_over_outlined,
                '音素示范',
                '/phoneme-lab',
              ),
              const DoorShortcut(
                Icons.forum_outlined,
                '场景对话',
                '/learn/dialogue',
              ),
              const DoorShortcut(
                Icons.history_rounded,
                '口语错题',
                '/review/learning',
              ),
            ],
          ),
          const ShortcutGroup(
            title: 'AI 伴读',
            items: <DoorShortcut>[
              DoorShortcut(Icons.auto_stories_outlined, '伴读首页', '/ai-tutor'),
              DoorShortcut(
                Icons.library_books_outlined,
                '选择素材',
                '/ai-tutor/materials',
              ),
              DoorShortcut(
                Icons.view_list_outlined,
                '课程模式',
                '/ai-tutor/curriculum',
              ),
              DoorShortcut(Icons.face_outlined, '数字陪练', '/digital-human'),
            ],
          ),
        ],
      ),
    );
  }
}

class _OralEntryCard extends StatelessWidget {
  const _OralEntryCard({
    required this.card,
    required this.border,
    required this.accent,
    required this.ink,
    required this.muted,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final Color card;
  final Color border;
  final Color accent;
  final Color ink;
  final Color muted;
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: card,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: border),
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: accent),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: TextStyle(
                        color: ink,
                        fontWeight: FontWeight.w900,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: muted,
                        fontSize: 13,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: muted),
            ],
          ),
        ),
      ),
    );
  }
}
