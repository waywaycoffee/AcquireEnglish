import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../router/app_router.dart';
import '../../authentication/presentation/auth_session.dart';
import '../../daily_review/data/memory_item_store.dart';
import '../../daily_review/domain/daily_review.dart';
import '../../daily_review/presentation/daily_review_provider.dart';
import '../../exam/data/exam_error_book_store.dart';
import '../../exam/presentation/exam_profile_provider.dart';
import '../../home/presentation/widgets/home_membership_section.dart';
import '../../library/presentation/library_catalog_provider.dart';
import '../../library/presentation/library_mock_data.dart';
import '../../library/presentation/widgets/ensuring_course_poster.dart';
import '../../onboarding/presentation/feature_tour_keys.dart';
import '../../player/domain/episode_clip_due.dart';
import '../../player/presentation/learning_resume_provider.dart';
import '../../reading/data/reading_gloss.dart';
import '../../reading/domain/reading_doc.dart';
import '../../reading/presentation/reading_library_provider.dart';
import '../../review_hub/presentation/review_hub_screen.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../sync/data/user_assets_service.dart';
import '../../sync/presentation/user_assets_provider.dart';
import '../../words/domain/word_review_settings.dart';
import '../../words/presentation/learner_level_provider.dart';
import '../../words/presentation/word_review_settings_provider.dart';
import '../domain/scene_mastery.dart';
import '../domain/today_review_summary.dart';
import '../domain/today_task.dart';
import 'course_plan_provider.dart';
import 'today_path_provider.dart';

/// Home · 学习 ·「今日复习」merged card (due · 错题 · 场景掌握 · 近期看过).
class TodayPathCard extends ConsumerWidget {
  const TodayPathCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final TodayPathState path = ref.watch(todayPathProvider);
    final DailyReviewState review = ref.watch(dailyReviewProvider);
    final List<ReviewSource> sources = ref.watch(reviewSourcesProvider);
    final int newQuota = ref.watch(
      wordReviewSettingsProvider.select(
        (WordReviewSettings s) => s.dailyNewLimit,
      ),
    );
    final DateTime now = DateTime.now();
    final ReviewPlan plan = reviewPlanForLearnerLevel(
      state: review.withLimit(newQuota.clamp(0, 100)),
      sources: sources,
      now: now,
      threshold: ref.watch(adaptiveReadingFreqThresholdProvider),
      lexicon: ref.watch(readingFrequencyLexiconProvider).asData?.value,
    );
    final TodayReviewDueCounts dueCounts = countDueByKind(
      due: plan.due,
      sources: sources,
    );
    final int clipDue = countDueClips(
      memoryItems: ref.watch(memoryItemStoreProvider),
      records: review.records,
      now: now,
    );
    final int effectiveClips =
        clipDue > 0 ? clipDue : dueCounts.clips;

    final String? familyId = ref.watch(examProfileProvider).familyId;
    final int examErrors = () {
      final List<ExamErrorItem> all = ref.watch(examErrorBookProvider);
      if (familyId == null || familyId.isEmpty) {
        return all.length;
      }
      return all
          .where(
            (ExamErrorItem e) =>
                e.familyId == familyId || e.familyId.isEmpty,
          )
          .length;
    }();

    final SceneMasterySnapshot mastery = computeSceneMastery(
      plans: ref.watch(coursePlanProvider).plans,
      memoryItems: ref.watch(memoryItemStoreProvider),
      records: review.records,
      now: now,
    );

    final int overdueCount = path.tasks
        .where((TodayTask t) => t.overdue && !t.doneToday)
        .length;

    final ContinueLearningTarget? video = ref.watch(
      continueLearningTargetProvider,
    );
    final List<LibraryCourseData> recentCourses = () {
      final List<LibraryCourseData> studied = ref
          .watch(recentLearningCoursesProvider)
          .where(
            (LibraryCourseData course) =>
                course.lastStudiedAtMs != null || course.progressPercent > 0,
          )
          .toList(growable: true);
      if (video != null &&
          !studied.any((LibraryCourseData c) => c.id == video.course.id)) {
        studied.insert(0, video.course);
      }
      return studied.take(8).toList(growable: false);
    }();
    final ReadingDoc? continueDoc =
        ref.watch(readingLibraryProvider).continueDoc;

    final bool loggedIn = ref.watch(authSessionProvider).isLoggedIn;
    final Map<String, dynamic>? trial =
        ref.watch(homeTrialProvider).asData?.value;
    final UserAssetsSnapshot? assets =
        ref.watch(userAssetsProvider).asData?.value;
    final bool inTrial = trial?['in_trial'] == true;
    final bool isMember =
        (assets?.activeMembership ?? '').trim().isNotEmpty;
    // FSRS memory path is monthly; after known trial expiry, CTA soft-gates.
    // Fail open when trial status has not loaded yet.
    final bool fsrsGated =
        loggedIn && trial != null && !inTrial && !isMember;

    final bool hasSessionDue =
        dueCounts.hasSessionDue || effectiveClips > 0;
    final bool hasAnySignal = hasSessionDue ||
        examErrors > 0 ||
        !mastery.isEmpty ||
        overdueCount > 0;

    final Color ink = AppDesignTokens.textPrimary;
    final Color muted = AppDesignTokens.textSecondary;
    final Color card = AppDesignTokens.appWhite;
    final Color border = AppDesignTokens.borderGray;
    final Color accent = AppDesignTokens.navAccent;
    final Color track = AppDesignTokens.softGray;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      decoration: BoxDecoration(
        color: card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accent.withValues(alpha: 0.85)),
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
                Icon(Icons.chevron_right, color: accent, size: 22),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            '到期 · 单词 ${dueCounts.words} · 短语 ${dueCounts.phrases} · 句子 ${dueCounts.sentences}',
            style: TextStyle(
              fontSize: 13,
              height: 1.35,
              fontWeight: FontWeight.w600,
              color: ink,
            ),
          ),
          if (effectiveClips > 0 || examErrors > 0) ...<Widget>[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                if (effectiveClips > 0)
                  _Chip(
                    label: '剧句 $effectiveClips',
                    background: track,
                    foreground: ink,
                  ),
                if (examErrors > 0)
                  _Chip(
                    label: '错题 $examErrors',
                    background: accent,
                    foreground: AppDesignTokens.onAccent,
                    onTap: () => context.push('/exam/errorbook'),
                  ),
              ],
            ),
          ],
          if (!mastery.isEmpty) ...<Widget>[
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
                value: mastery.ratio.clamp(0, 1),
                minHeight: 8,
                color: accent,
                backgroundColor: track,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              mastery.label,
              style: TextStyle(fontSize: 12, color: muted),
            ),
          ] else if (!hasAnySignal) ...<Widget>[
            const SizedBox(height: 10),
            Text(
              loggedIn
                  ? '今日已清空。看一点视频或学几个词，复习会出现在这里。'
                  : '登录后同步复习进度；也可先从下方近期内容续播。',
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
                ref: ref,
                loggedIn: loggedIn,
                fsrsGated: fsrsGated,
                hasSessionDue: hasSessionDue,
                examErrors: examErrors,
                masteryEmpty: mastery.isEmpty,
                masteryComplete: !mastery.isEmpty &&
                    mastery.mastered >= mastery.total,
              ),
              child: Text(
                _ctaLabel(
                  loggedIn: loggedIn,
                  fsrsGated: fsrsGated,
                  hasSessionDue: hasSessionDue,
                  examErrors: examErrors,
                  masteryEmpty: mastery.isEmpty,
                  masteryComplete: !mastery.isEmpty &&
                      mastery.mastered >= mastery.total,
                ),
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
          if (overdueCount > 0) ...<Widget>[
            const SizedBox(height: 8),
            Center(
              child: Text(
                '有 $overdueCount 项逾期',
                style: TextStyle(fontSize: 12, color: muted),
              ),
            ),
          ],
          const SizedBox(height: 14),
          Divider(height: 1, color: border),
          const SizedBox(height: 12),
          KeyedSubtree(
            key: FeatureTourKeys.recentWatched,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '近期看过',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: ink,
                  ),
                ),
                const SizedBox(height: 8),
                if (recentCourses.isEmpty && continueDoc == null)
                  Text(
                    '暂无近期内容',
                    style: TextStyle(fontSize: 12, color: muted),
                  )
                else
                  SizedBox(
                    height: 72,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: <Widget>[
                        if (continueDoc != null)
                          _RecentThumb(
                            onTap: () => context.push(
                              '/reading/${Uri.encodeComponent(continueDoc.id)}',
                            ),
                            child: ColoredBox(
                              color: track,
                              child: Icon(
                                Icons.menu_book_rounded,
                                color: accent,
                              ),
                            ),
                          ),
                        for (final LibraryCourseData course in recentCourses)
                          _RecentThumb(
                            onTap: () => context.push(
                              Uri(
                                path: '/library',
                                queryParameters: <String, String>{
                                  'courseId': course.id,
                                },
                              ).toString(),
                            ),
                            child: EnsuringCoursePoster(
                              course: course,
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _ctaLabel({
    required bool loggedIn,
    required bool fsrsGated,
    required bool hasSessionDue,
    required int examErrors,
    required bool masteryEmpty,
    required bool masteryComplete,
  }) {
    if (!loggedIn) return '登录后同步复习';
    if (fsrsGated && hasSessionDue) return '开通后继续复习';
    if (hasSessionDue) return '开始复习';
    if (examErrors > 0) return '去错题本';
    if (!masteryEmpty && !masteryComplete) return '巩固场景';
    if (!hasSessionDue) return '今日已清空 · 自由练习';
    return '去学一点';
  }

  static void _onPrimaryCta({
    required BuildContext context,
    required WidgetRef ref,
    required bool loggedIn,
    required bool fsrsGated,
    required bool hasSessionDue,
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
    if (hasSessionDue) {
      context.push('/review/session?due=1');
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

class _RecentThumb extends StatelessWidget {
  const _RecentThumb({required this.onTap, required this.child});

  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: AppDesignTokens.softGray,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(width: 112, height: 72, child: child),
        ),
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
