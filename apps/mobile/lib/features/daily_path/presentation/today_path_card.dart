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
import '../../home/presentation/pad_home_screen.dart' show RecentCourses;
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
import '../../review_hub/presentation/review_recall_theme.dart';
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

/// Home · 学习 ·「今日复习」— matches Pencil 今日复习 layout.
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
    final int effectiveClips = clipDue > 0 ? clipDue : dueCounts.clips;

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
    final bool fsrsGated =
        loggedIn && trial != null && !inTrial && !isMember;

    final bool hasSessionDue =
        dueCounts.hasSessionDue || effectiveClips > 0;
    final int dueTotal =
        dueCounts.words + dueCounts.phrases + dueCounts.sentences + effectiveClips;
    final int minutes = (dueTotal * 20 / 60).ceil().clamp(1, 99);

    final List<_PreviewExpr> preview = _previewExpressions(plan, sources);
    final List<LibraryCourseData> sceneRows = recentCourses.take(3).toList();

    final String ctaLabel = _ctaLabel(
      loggedIn: loggedIn,
      fsrsGated: fsrsGated,
      hasSessionDue: hasSessionDue,
      examErrors: examErrors,
      masteryEmpty: mastery.isEmpty,
      masteryComplete: !mastery.isEmpty && mastery.mastered >= mastery.total,
    );

    return Column(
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
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                    color: AppDesignTokens.textPrimary,
                  ),
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: ReviewRecallTheme.lime,
                size: 22,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _HeroPlanCard(
          hasDue: hasSessionDue,
          dueTotal: dueTotal,
          minutes: minutes,
          ctaLabel: ctaLabel,
          onCta: () => _onPrimaryCta(
            context: context,
            ref: ref,
            loggedIn: loggedIn,
            fsrsGated: fsrsGated,
            hasSessionDue: hasSessionDue,
            examErrors: examErrors,
            masteryEmpty: mastery.isEmpty,
            masteryComplete:
                !mastery.isEmpty && mastery.mastered >= mastery.total,
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            _KindChip(
              label: '单词 ${dueCounts.words}',
              onTap: () => context.push('/review/session?due=1&kind=word'),
            ),
            _KindChip(
              label: '短语 ${dueCounts.phrases}',
              onTap: () => context.push('/review/session?due=1&kind=phrase'),
            ),
            _KindChip(
              label: '句子 ${dueCounts.sentences}',
              onTap: () => context.push('/review/session?due=1&kind=pattern'),
            ),
            if (effectiveClips > 0)
              _KindChip(
                label: '剧句 $effectiveClips',
                onTap: () => context.push('/review/session?due=1&kind=clip'),
              ),
            if (examErrors > 0)
              _KindChip(
                label: '错题 $examErrors',
                accent: true,
                onTap: () => context.push('/exam/errorbook'),
              ),
          ],
        ),
        if (sceneRows.isNotEmpty || !mastery.isEmpty) ...<Widget>[
          const SizedBox(height: 20),
          Text(
            '场景掌握 · 近${kSceneMasteryWindowDays}天',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: AppDesignTokens.textPrimary,
            ),
          ),
          if (!mastery.isEmpty) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              mastery.label,
              style: TextStyle(
                fontSize: 12,
                color: AppDesignTokens.textSecondary,
              ),
            ),
          ],
          const SizedBox(height: 10),
          if (sceneRows.isEmpty)
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: mastery.ratio.clamp(0, 1),
                minHeight: 8,
                color: ReviewRecallTheme.lime,
                backgroundColor: AppDesignTokens.softGray,
              ),
            )
          else
            for (final LibraryCourseData course in sceneRows) ...<Widget>[
              _SceneRow(
                course: course,
                pending: course.progressPercent < 100 &&
                    (course.lastStudiedAtMs != null),
              ),
              const SizedBox(height: 10),
            ],
        ],
        const SizedBox(height: 8),
        KeyedSubtree(
          key: FeatureTourKeys.recentWatched,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              InkWell(
                onTap: () => context.push('/library'),
                borderRadius: BorderRadius.circular(8),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        '近期看过',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: AppDesignTokens.textPrimary,
                        ),
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: ReviewRecallTheme.lime,
                      size: 20,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              if (continueDoc != null) ...<Widget>[
                Material(
                  color: ReviewRecallTheme.card,
                  borderRadius: BorderRadius.circular(12),
                  child: ListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                    leading: Icon(
                      Icons.menu_book_rounded,
                      color: ReviewRecallTheme.lime,
                    ),
                    title: Text(
                      continueDoc.displayTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: ReviewRecallTheme.textPrimary,
                      ),
                    ),
                    subtitle: const Text(
                      '继续阅读',
                      style: TextStyle(
                        fontSize: 11,
                        color: ReviewRecallTheme.textSecondary,
                      ),
                    ),
                    onTap: () => context.push(
                      '/reading/${Uri.encodeComponent(continueDoc.id)}',
                    ),
                  ),
                ),
                if (recentCourses.isNotEmpty) const SizedBox(height: 8),
              ],
              if (recentCourses.isEmpty && continueDoc == null)
                Text(
                  '暂无近期内容',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppDesignTokens.textSecondary,
                  ),
                )
              else if (recentCourses.isNotEmpty)
                RecentCourses(
                  courses: recentCourses.take(3).toList(growable: false),
                  onTap: (LibraryCourseData course) => context.push(
                    Uri(
                      path: '/library',
                      queryParameters: <String, String>{
                        'courseId': course.id,
                      },
                    ).toString(),
                  ),
                ),
            ],
          ),
        ),
        if (preview.isNotEmpty) ...<Widget>[
          const SizedBox(height: 18),
          Text(
            '这些表达，今天再见',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: AppDesignTokens.textPrimary,
            ),
          ),
          const SizedBox(height: 10),
          _ExpressionsCard(items: preview),
        ],
        const SizedBox(height: 18),
        Text(
          '坚持的痕迹',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: AppDesignTokens.textPrimary,
          ),
        ),
        const SizedBox(height: 12),
        _WeekTrace(days: review.days, now: now),
        if (overdueCount > 0) ...<Widget>[
          const SizedBox(height: 12),
          Text(
            '有 $overdueCount 项逾期',
            style: TextStyle(
              fontSize: 12,
              color: AppDesignTokens.textSecondary,
            ),
          ),
        ],
      ],
    );
  }

  static List<_PreviewExpr> _previewExpressions(
    ReviewPlan plan,
    List<ReviewSource> sources,
  ) {
    final Map<String, ReviewSource> byKey = <String, ReviewSource>{
      for (final ReviewSource s in sources) s.key: s,
    };
    final List<_PreviewExpr> out = <_PreviewExpr>[];
    for (final ReviewRecord record in <ReviewRecord>[
      ...plan.due,
      ...plan.waiting.take(plan.newAvailable),
    ]) {
      final ReviewSource? source = byKey[record.key];
      if (source == null) continue;
      final String q = source.question.trim();
      if (q.isEmpty) continue;
      out.add(_PreviewExpr(index: out.length + 1, title: q));
      if (out.length >= 3) break;
    }
    return out;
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
    if (hasSessionDue) return '开始今日复习 →';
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

class _PreviewExpr {
  const _PreviewExpr({required this.index, required this.title});
  final int index;
  final String title;
}

class _HeroPlanCard extends StatelessWidget {
  const _HeroPlanCard({
    required this.hasDue,
    required this.dueTotal,
    required this.minutes,
    required this.ctaLabel,
    required this.onCta,
  });

  final bool hasDue;
  final int dueTotal;
  final int minutes;
  final String ctaLabel;
  final VoidCallback onCta;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      decoration: BoxDecoration(
        color: ReviewRecallTheme.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: ReviewRecallTheme.border.withValues(alpha: 0.55),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Text(
            '把学过的，真正记住',
            style: TextStyle(
              fontSize: 22,
              height: 1.25,
              fontWeight: FontWeight.w900,
              color: ReviewRecallTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            hasDue ? '今天优先巩固到期内容' : '今天暂时没有待复习内容',
            style: const TextStyle(
              fontSize: 14,
              height: 1.45,
              color: ReviewRecallTheme.textSecondary,
            ),
          ),
          if (hasDue) ...<Widget>[
            const SizedBox(height: 10),
            Text(
              '$dueTotal 条到期 · 约 $minutes 分钟',
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: ReviewRecallTheme.lime,
              ),
            ),
          ],
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: onCta,
              style: ReviewRecallTheme.primaryButton,
              child: Text(ctaLabel),
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            '先回忆，再核对；评分立即保存',
            style: TextStyle(
              fontSize: 12,
              height: 1.5,
              color: ReviewRecallTheme.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}

class _KindChip extends StatelessWidget {
  const _KindChip({
    required this.label,
    this.onTap,
    this.accent = false,
  });

  final String label;
  final VoidCallback? onTap;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final Color bg =
        accent ? ReviewRecallTheme.lime : ReviewRecallTheme.card;
    final Color fg =
        accent ? Colors.white : ReviewRecallTheme.textPrimary;
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
        ),
      ),
    );
  }
}

class _SceneRow extends StatelessWidget {
  const _SceneRow({required this.course, required this.pending});

  final LibraryCourseData course;
  final bool pending;

  @override
  Widget build(BuildContext context) {
    final double ratio = (course.progressPercent / 100).clamp(0.0, 1.0);
    return Row(
      children: <Widget>[
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: SizedBox(
            width: 48,
            height: 48,
            child: EnsuringCoursePoster(
              course: course,
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                libraryCourseDisplayTitle(course),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppDesignTokens.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: ratio,
                  minHeight: 6,
                  color: ReviewRecallTheme.lime,
                  backgroundColor: AppDesignTokens.softGray,
                ),
              ),
            ],
          ),
        ),
        if (pending) ...<Widget>[
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: ReviewRecallTheme.lime,
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Text(
              '待复习',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _ExpressionsCard extends StatelessWidget {
  const _ExpressionsCard({required this.items});

  final List<_PreviewExpr> items;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      decoration: BoxDecoration(
        color: ReviewRecallTheme.card,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: <Widget>[
          for (int i = 0; i < items.length; i++) ...<Widget>[
            if (i > 0)
              const Divider(height: 1, color: ReviewRecallTheme.border),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: <Widget>[
                  Text(
                    '${items[i].index}',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: ReviewRecallTheme.lime,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      items[i].title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: ReviewRecallTheme.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _WeekTrace extends StatelessWidget {
  const _WeekTrace({required this.days, required this.now});

  final Map<String, ReviewDay> days;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: <Widget>[
        for (int day = 0; day < 7; day++)
          Builder(
            builder: (BuildContext context) {
              final DateTime date = DateTime(
                now.year,
                now.month,
                now.day - now.weekday + 1 + day,
              );
              final bool studied =
                  (days[reviewDayKey(date)]?.reviews ?? 0) > 0;
              return Column(
                children: <Widget>[
                  Text(
                    const <String>['一', '二', '三', '四', '五', '六', '日'][day],
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppDesignTokens.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    width: 18,
                    height: 18,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: studied
                          ? ReviewRecallTheme.lime
                          : Colors.transparent,
                      border: Border.all(
                        color: ReviewRecallTheme.lime,
                        width: 2,
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
      ],
    );
  }
}
