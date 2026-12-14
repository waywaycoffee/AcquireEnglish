import 'package:flutter/material.dart';

import '../../navigation/presentation/navigation_destination.dart';
import '../../oral_plan/presentation/oral_plan_screen.dart';
import '../../shell/presentation/door_highlight.dart';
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
          DoorHighlight(
            theme: DoorTheme.speaking,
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
