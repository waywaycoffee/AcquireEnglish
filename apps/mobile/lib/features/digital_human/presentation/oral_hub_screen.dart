import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../navigation/presentation/navigation_destination.dart';
import '../../oral_plan/presentation/oral_plan_screen.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';
import 'oral_session_flow.dart';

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
      topBar: PadTopBar(
        title: AppNavDestination.oralCoach.title,
        description: AppNavDestination.oralCoach.subtitle,
        leading: padSidebarRevealLeading(ref),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: <Widget>[
          Text(
            'ACQUIRE · SPEAK',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
              color: AppDesignTokens.primaryBlueDark,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            '开口练',
            style: TextStyle(
              color: ink,
              fontSize: 26,
              fontWeight: FontWeight.w900,
              height: 1.15,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '数字人陪练、核心句库与双人对练，从主栏直接进入。',
            style: TextStyle(color: muted, fontSize: 14, height: 1.4),
          ),
          const SizedBox(height: 18),
          _OralEntryCard(
            card: card,
            border: border,
            accent: accent,
            ink: ink,
            muted: muted,
            icon: Icons.calendar_month_rounded,
            title: '本周口语',
            subtitle: '七天、一天四步：讲解 → 开口 → 发音 → 小测',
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
            icon: Icons.record_voice_over_rounded,
            title: '数字人陪练',
            subtitle: '自由闲聊：先看准备页，练完给一张报告',
            onTap: () => openOralSession(
              context,
              const OralSessionRequest(
                title: '自由聊',
                subtitle: '想说什么就说什么，外教负责把话题接着往下带',
                scenarioId: 'freechat',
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
            icon: Icons.menu_book_rounded,
            title: '核心口语 9000 句',
            subtitle: '官方句库 · 按日推进跟读与开口',
            onTap: () => context.push('/courses/oral-core-9000'),
          ),
          const SizedBox(height: 12),
          _OralEntryCard(
            card: card,
            border: border,
            accent: accent,
            ink: ink,
            muted: muted,
            icon: Icons.people_alt_rounded,
            title: '双人口语',
            subtitle: '匹配同伴，互相对话练表达',
            onTap: () => context.push('/peer-oral'),
          ),
          const SizedBox(height: 12),
          _OralEntryCard(
            card: card,
            border: border,
            accent: accent,
            ink: ink,
            muted: muted,
            icon: Icons.record_voice_over_outlined,
            title: '音素示范',
            subtitle: '12 个音的真实唇形帧 · 逐角色对照',
            onTap: () => context.push('/phoneme-lab'),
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
