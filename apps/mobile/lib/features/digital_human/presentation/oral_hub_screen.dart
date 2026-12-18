import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../constants/strings.dart';
import '../../ai_tutor/presentation/fsrs_tutor_lesson.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../oral_plan/presentation/oral_plan_screen.dart';
import '../../phrases/presentation/chunk_studio.dart';
import '../../shared/presentation/pad/arcade_hub_theme.dart';
import '../../shared/presentation/pad/pencil_hub.dart';
import '../../shell/presentation/shell_page.dart';
import '../../word_guard/presentation/pet_companion.dart';
import '../data/mia_phone_call.dart';
import 'mia_phone_screen.dart';
import 'oral_session_flow.dart';
import 'oral_teacher_selector.dart';

class OralHubScreen extends ConsumerWidget {
  const OralHubScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ArcadePalette palette = context.arcade;
    void openPhoto() => context.push('/ai-tutor/photo');
    void openChat() => openOralSession(
      context,
      const OralSessionRequest(title: '跟外教说', subtitle: '从刚才那一句接着聊'),
    );
    void phone({bool cafe = false}) => Navigator.of(
      context,
      rootNavigator: true,
    ).push(MaterialPageRoute<void>(builder: (_) => MiaPhoneScreen(cafe: cafe)));
    return ShellPage(
      destination: AppNavDestination.oralCoach,
      title: '说说',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
        children: <Widget>[
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: openPhoto,
            child: PencilHero(
              title: Strings.photoChat,
              subtitle: '拍下身边的物品，用英语聊一聊',
              action: '拍照开聊',
              onPressed: openPhoto,
              previewIcon: Icons.photo_camera_rounded,
              tint: HubTint.teal,
              height: 172,
              petMotion: DoorPetMotion.speak,
            ),
          ),
          const SizedBox(height: 12),
          Material(
            color: palette.panel,
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              leading: Icon(Icons.school_rounded, color: palette.mint),
              title: Text(
                '每日精品私教课',
                style: TextStyle(
                  color: palette.snow,
                  fontWeight: FontWeight.w800,
                ),
              ),
              subtitle: Text('查看今日课程', style: TextStyle(color: palette.mist)),
              trailing: Icon(Icons.chevron_right_rounded, color: palette.mist),
              onTap: () => chooseDailyTutor(context),
            ),
          ),
          const PencilHeading('口语练习'),
          PencilGrid(
            actions: <HubAction>[
              (
                label: '本周口语',
                icon: Icons.calendar_month_outlined,
                open: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const OralPlanScreen(),
                  ),
                ),
              ),
              hubLink(context, '私教课', Icons.school_outlined, '/private-tutor'),
              hubLink(context, '双人对练', Icons.people_outline, '/peer-oral'),
              hubLink(
                context,
                '核心句库',
                Icons.menu_book_outlined,
                '/courses/oral-core-9000',
              ),
              (label: '开口聊一聊', icon: Icons.mic_none, open: openChat),
              hubLink(context, '音素示范', Icons.graphic_eq, '/phoneme-lab'),
              hubLink(context, '场景对话', Icons.forum_outlined, '/learn/dialogue'),
              hubLink(
                context,
                '口语复盘',
                Icons.history_edu_outlined,
                '/review/learning',
              ),
            ],
          ),
          const PencilHeading('AI 伴读'),
          PencilGrid(
            actions: <HubAction>[
              hubLink(
                context,
                '伴读首页',
                Icons.auto_stories_outlined,
                '/ai-tutor',
              ),
              hubLink(
                context,
                '选择素材',
                Icons.folder_open_outlined,
                '/ai-tutor/materials',
              ),
              hubLink(
                context,
                '课程模式',
                Icons.list_alt_outlined,
                '/ai-tutor/curriculum',
              ),
              hubLink(
                context,
                '数字陪练',
                Icons.record_voice_over_outlined,
                '/digital-human',
              ),
            ],
          ),
          const PencilHeading('更多练习'),
          PencilGrid(
            actions: <HubAction>[
              (
                label: '语块情景课',
                icon: Icons.auto_stories_outlined,
                open: () => openChunkStudio(context),
              ),
              (label: '用刚才那句说', icon: Icons.mic_none, open: openChat),
              if (miaPhonePilot)
                (label: 'Mia 实时通话', icon: Icons.call_outlined, open: phone),
              if (miaPhonePilot)
                (
                  label: '咖啡店点单',
                  icon: Icons.local_cafe_outlined,
                  open: () => phone(cafe: true),
                ),
            ],
          ),
          const SizedBox(height: 14),
          const OralTeacherSelector(),
        ],
      ),
    );
  }
}
