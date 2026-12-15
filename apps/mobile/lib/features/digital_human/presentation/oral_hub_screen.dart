import 'package:flutter/material.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../home/presentation/learning_dashboard_provider.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../oral_plan/presentation/oral_plan_screen.dart';
import '../../shell/presentation/arcade.dart';
import '../../shell/presentation/arcade_progress.dart';
import '../../shell/presentation/shell_page.dart';
import '../../shell/presentation/shortcut_group.dart';
import 'oral_session_flow.dart';

class OralHubScreen extends ConsumerWidget {
  const OralHubScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final LearningDailyRecord today = ref.watch(learningActivityProvider).today;
    final int turns = today.oralTurns;
    final int repeats = today.shadowingCount;
    return ShellPage(
      destination: AppNavDestination.oralCoach,
      title: '说说',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: <Widget>[
          ArcadeHero(
            petMotion: DoorPetMotion.speak,
            tag: '每日连麦',
            color: context.arcade.coral,
            caption: '今日对话',
            status: '$turns / 10 句',
            value: turns / 10,
            image: 'growth-level-2.webp',
            note: repeats >= 3
                ? '跟读已完成 · 今日 $repeats 次'
                : '跟读 $repeats / 3 次 · 还差 ${3 - repeats} 次',
            noteAction: TextButton(
              onPressed: () => openPracticePlayer(context, ref),
              child: Text(
                '去跟读',
                style: context.arcade.text(13, context.arcade.gold),
              ),
            ),
            action: '开始对话',
            title: '开口聊一聊',
            subtitle: '选个话题，和 AI 练英语',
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
