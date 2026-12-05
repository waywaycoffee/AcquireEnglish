import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../router/app_router.dart';
import '../../review_hub/presentation/review_hub_screen.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import 'home_today_review_summary_provider.dart';

/// Home · 学习 ·「今日复习」compact card (Pencil 学习页).
class TodayPathCard extends ConsumerWidget {
  const TodayPathCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final HomeTodayReviewSummary summary =
        ref.watch(homeTodayReviewSummaryProvider);

    final Color ink = AppDesignTokens.textPrimary;
    final Color muted = AppDesignTokens.textSecondary;
    final Color card = AppDesignTokens.appWhite;
    final Color accent = AppDesignTokens.navAccent;
    final Color track = AppDesignTokens.softGray;

    return RepaintBoundary(
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
        decoration: BoxDecoration(
          color: card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: accent.withValues(alpha: 0.55), width: 1.2),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            InkWell(
              onTap: () => _openDetail(context),
              borderRadius: BorderRadius.circular(8),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      '今日复习',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: ink,
                      ),
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, color: accent, size: 22),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Text(
              '到期 · 单词 ${summary.dueCounts.words} · 短语 ${summary.dueCounts.phrases} · 句子 ${summary.dueCounts.sentences}'
              '${summary.newAvailable > 0 ? ' · 待入门 ${summary.newAvailable}' : ''}',
              style: TextStyle(
                fontSize: 13,
                height: 1.35,
                fontWeight: FontWeight.w600,
                color: ink,
              ),
            ),
            if (summary.effectiveClips > 0 || summary.examErrors > 0) ...<Widget>[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  if (summary.effectiveClips > 0)
                    _Chip(
                      label: '剧句 ${summary.effectiveClips}',
                      background: track,
                      foreground: ink,
                    ),
                  if (summary.examErrors > 0)
                    _Chip(
                      label: '错题 ${summary.examErrors}',
                      background: accent,
                      foreground: AppDesignTokens.onAccent,
                      onTap: () => context.push('/exam/errorbook'),
                    ),
                ],
              ),
            ],
            if (!summary.mastery.isEmpty) ...<Widget>[
              const SizedBox(height: 14),
              Text(
                '场景掌握',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: ink,
                ),
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: summary.mastery.ratio.clamp(0, 1),
                  minHeight: 8,
                  color: accent,
                  backgroundColor: track,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                summary.mastery.label,
                style: TextStyle(fontSize: 12, color: muted),
              ),
            ] else if (!summary.hasSessionDue &&
                summary.examErrors == 0) ...<Widget>[
              const SizedBox(height: 10),
              Text(
                summary.loggedIn
                    ? '今日已清空。看一点视频或学几个词，复习会出现在这里。'
                    : '登录后同步复习进度。',
                style: TextStyle(fontSize: 12, height: 1.4, color: muted),
              ),
            ],
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: AppDesignTokens.onAccent,
                  disabledBackgroundColor: accent.withValues(alpha: 0.35),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: () => _onPrimaryCta(
                  context: context,
                  loggedIn: summary.loggedIn,
                  fsrsGated: summary.fsrsGated,
                  hasSessionDue: summary.hasSessionDue,
                  hasDueOnly: summary.hasDueOnly,
                  newAvailable: summary.newAvailable,
                  examErrors: summary.examErrors,
                  masteryEmpty: summary.mastery.isEmpty,
                  masteryComplete: !summary.mastery.isEmpty &&
                      summary.mastery.mastered >= summary.mastery.total,
                ),
                child: Text(
                  _ctaLabel(
                    loggedIn: summary.loggedIn,
                    fsrsGated: summary.fsrsGated,
                    hasSessionDue: summary.hasSessionDue,
                    hasDueOnly: summary.hasDueOnly,
                    newAvailable: summary.newAvailable,
                    examErrors: summary.examErrors,
                    masteryEmpty: summary.mastery.isEmpty,
                    masteryComplete: !summary.mastery.isEmpty &&
                        summary.mastery.mastered >= summary.mastery.total,
                  ),
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
            if (summary.overdueCount > 0) ...<Widget>[
              const SizedBox(height: 8),
              Center(
                child: Text(
                  '有 ${summary.overdueCount} 项逾期',
                  style: TextStyle(fontSize: 12, color: muted),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  static String _ctaLabel({
    required bool loggedIn,
    required bool fsrsGated,
    required bool hasSessionDue,
    required bool hasDueOnly,
    required int newAvailable,
    required int examErrors,
    required bool masteryEmpty,
    required bool masteryComplete,
  }) {
    if (!loggedIn) return '登录后同步复习';
    if (fsrsGated && hasSessionDue) return '开通后继续复习';
    if (hasDueOnly) return '开始复习';
    if (newAvailable > 0) return '先学待入门词';
    if (examErrors > 0) return '去错题本';
    if (!masteryEmpty && !masteryComplete) return '巩固场景';
    if (!hasSessionDue) return '今日已清空 · 自由练习';
    return '去学一点';
  }

  static void _onPrimaryCta({
    required BuildContext context,
    required bool loggedIn,
    required bool fsrsGated,
    required bool hasSessionDue,
    required bool hasDueOnly,
    required int newAvailable,
    required int examErrors,
    required bool masteryEmpty,
    required bool masteryComplete,
  }) {
    if (!loggedIn) {
      context.push(SGRoute.login.route);
      return;
    }
    if (fsrsGated && hasSessionDue) {
      context.push(SGRoute.membership.route);
      return;
    }
    if (hasDueOnly) {
      context.push('/review/session?due=1');
      return;
    }
    if (newAvailable > 0) {
      context.push('/review/session?learn=1');
      return;
    }
    if (examErrors > 0) {
      context.push('/exam/errorbook');
      return;
    }
    if (!masteryEmpty && !masteryComplete) {
      context.push('/review/session?due=1&kind=clip');
      return;
    }
    context.push('/review/session?practice=1');
  }

  static void _openDetail(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const ReviewHubScreen(),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.background,
    required this.foreground,
    this.onTap,
  });

  final String label;
  final Color background;
  final Color foreground;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final Widget child = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: foreground,
        ),
      ),
    );
    if (onTap == null) return child;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: child,
      ),
    );
  }
}
