import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../word_guard/presentation/pet_companion.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../oral_plan/presentation/oral_plan_screen.dart';
import '../../line_lesson/expression_course_screen.dart';
import '../../phrases/presentation/chunk_studio.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';
import '../data/mia_phone_call.dart';
import 'mia_phone_screen.dart';
import 'oral_session_flow.dart';
import 'oral_teacher_selector.dart';

/// Independent 口语 rail column: coach, core course, peer practice.
class OralHubScreen extends ConsumerWidget {
  const OralHubScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Color ink = AppDesignTokens.textPrimary;
    final Color muted = AppDesignTokens.textSecondary;
    final Color accent = AppDesignTokens.navAccent;
    final Color card = AppDesignTokens.appWhite;
    final Color border = AppDesignTokens.borderGray;

    return PadScaffold(
      currentDestination: AppNavDestination.oralCoach,
      showContinueLearning: false,
      backgroundColor: AppDesignTokens.softWhite,
      topBar: const PadTopBar(
        title: '说说',
        trailing: DoorPet(DoorPetMotion.speak),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: <Widget>[
          if (miaPhonePilot) ...<Widget>[
            _OralEntryCard(
              card: const Color(0xffe2f7f1),
              border: const Color(0xffb3e4d9),
              accent: const Color(0xff107560),
              ink: ink,
              muted: muted,
              icon: Icons.call_rounded,
              title: 'Mia 实时通话',
              subtitle: '直接开口，随时插话 · 免按说话',
              onTap: () => Navigator.of(context, rootNavigator: true).push(
                MaterialPageRoute<void>(
                  builder: (_) => const MiaPhoneScreen(),
                ),
              ),
            ),
            const SizedBox(height: 12),
            _OralEntryCard(
              card: card,
              border: border,
              accent: accent,
              ink: ink,
              muted: muted,
              icon: Icons.local_cafe_outlined,
              title: '咖啡店点单',
              subtitle: '90 秒英语对练 · 直接开口',
              onTap: () => Navigator.of(context, rootNavigator: true).push(
                MaterialPageRoute<void>(
                  builder: (_) => const MiaPhoneScreen(cafe: true),
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          const OralTeacherSelector(),
          const SizedBox(height: 18),
          Text(
            '练一个说法',
            style: TextStyle(
              color: ink,
              fontSize: 16,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          _OralEntryCard(
            card: card,
            border: border,
            accent: accent,
            ink: ink,
            muted: muted,
            icon: Icons.auto_stories_outlined,
            title: '语块情景课',
            subtitle: '听例句、练搭配。带了互动稿的说法可以开亲子互动',
            onTap: () => openChunkStudio(context),
          ),
          const SizedBox(height: 18),
          Text(
            '接着刚才',
            style: TextStyle(
              color: accent,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          _OralEntryCard(
            card: card,
            border: border,
            accent: accent,
            ink: ink,
            muted: muted,
            icon: Icons.mic_none_rounded,
            title: '用刚才那句说',
            subtitle: '按住说话。外教问的是你刚看过、刚读过的那一句',
            onTap: () => openOralSession(
              context,
              const OralSessionRequest(
                title: '跟外教说',
                subtitle: '从刚才那一句接着聊',
                scenarioId: 'freechat',
              ),
            ),
          ),
          const SizedBox(height: 18),
          Text(
            '拍一张',
            style: TextStyle(
              color: ink,
              fontSize: 16,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          _OralEntryCard(
            card: card,
            border: border,
            accent: accent,
            ink: ink,
            muted: muted,
            icon: Icons.photo_camera_outlined,
            title: '拍照识物',
            subtitle: '拍下身边的物品，跟 Mia 学表达、玩听音找物',
            onTap: () => context.push('/ai-tutor/photo'),
          ),
          const SizedBox(height: 18),
          Text(
            '其他开口',
            style: TextStyle(
              color: accent,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          _OralEntryCard(
            card: card,
            border: border,
            accent: accent,
            ink: ink,
            muted: muted,
            icon: Icons.calendar_month_rounded,
            title: '本周口语',
            subtitle: '七天四步，手机上就能练',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const OralPlanScreen()),
            ),
          ),
          const SizedBox(height: 12),
          _OralEntryCard(
            card: card,
            border: border,
            accent: accent,
            ink: ink,
            muted: muted,
            icon: Icons.menu_book_rounded,
            title: '句库',
            subtitle: '核心句，跟读再开口',
            onTap: () => context.push('/courses/oral-core-9000'),
          ),
          const SizedBox(height: 12),
          _OralEntryCard(
            card: card,
            border: border,
            accent: accent,
            ink: ink,
            muted: muted,
            icon: Icons.record_voice_over_outlined,
            title: '表达',
            subtitle: '把普通说法换成更自然的一句，再说给外教听',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const ExpressionCourseScreen(),
              ),
            ),
          ),
          const SizedBox(height: 12),
          _OralEntryCard(
            card: card,
            border: border,
            accent: accent,
            ink: ink,
            muted: muted,
            icon: Icons.people_outline_rounded,
            title: '双人对练',
            subtitle: '另一位在线就能开口，语音走实时房间',
            onTap: () => context.push('/peer-oral'),
          ),
          const SizedBox(height: 12),
          _OralEntryCard(
            card: card,
            border: border,
            accent: accent,
            ink: ink,
            muted: muted,
            icon: Icons.school_outlined,
            title: '私教课',
            subtitle: '云端生成课件，老师讲解，宠物在旁边陪听',
            onTap: () => context.push('/private-tutor'),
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
