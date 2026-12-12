import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../authentication/presentation/auth_session.dart';
import '../../daily_review/data/memory_item_store.dart';
import '../../daily_review/domain/daily_review.dart';
import '../../daily_review/presentation/daily_review_provider.dart';
import '../../exam/data/exam_error_book_store.dart';
import '../../exam/presentation/exam_profile_provider.dart';
import '../../home/presentation/widgets/home_membership_section.dart';
import '../../library/presentation/library_catalog_provider.dart';
import '../../library/presentation/library_mock_data.dart';
import '../../player/domain/episode_clip_due.dart';
import '../../player/presentation/learning_resume_provider.dart';
import '../../reading/data/reading_gloss.dart';
import '../../reading/domain/reading_doc.dart';
import '../../reading/presentation/reading_library_provider.dart';
import '../../sync/data/user_assets_service.dart';
import '../../sync/presentation/user_assets_provider.dart';
import '../../words/domain/word_review_settings.dart';
import '../../words/presentation/learner_level_provider.dart';
import '../../words/presentation/word_review_settings_provider.dart';
import '../domain/scene_mastery.dart';
import '../domain/today_task.dart';
import '../domain/today_review_summary.dart';
import 'course_plan_provider.dart';
import 'today_path_provider.dart';

/// 首页「今日复习」卡需要的全部派生数据。
///
/// 这些量原来写在 `TodayPathCard.build()` 里，意味着**每次重建都要重算一遍**
/// `reviewPlanForLearnerLevel`（鸿蒙实测单次 36–70ms）。抽成 Provider 之后，
/// 只有上游真的变了才重算，重建只负责画。
class TodayPathSummary {
  const TodayPathSummary({
    required this.dueCounts,
    required this.effectiveClips,
    required this.examErrors,
    required this.mastery,
    required this.overdueCount,
    required this.recentCourses,
    required this.continueDoc,
    required this.loggedIn,
    required this.fsrsGated,
    required this.hasSessionDue,
    required this.hasAnySignal,
  });

  final TodayReviewDueCounts dueCounts;
  final int effectiveClips;
  final int examErrors;
  final SceneMasterySnapshot mastery;
  final int overdueCount;
  final List<LibraryCourseData> recentCourses;
  final ReadingDoc? continueDoc;
  final bool loggedIn;
  final bool fsrsGated;
  final bool hasSessionDue;
  final bool hasAnySignal;
}

final Provider<TodayPathSummary> todayPathSummaryProvider =
    Provider<TodayPathSummary>((Ref ref) {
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
  final List<ExamErrorItem> allErrors = ref.watch(examErrorBookProvider);
  final int examErrors = (familyId == null || familyId.isEmpty)
      ? allErrors.length
      : allErrors
          .where(
            (ExamErrorItem e) => e.familyId == familyId || e.familyId.isEmpty,
          )
          .length;

  final SceneMasterySnapshot mastery = computeSceneMastery(
    plans: ref.watch(coursePlanProvider).plans,
    memoryItems: ref.watch(memoryItemStoreProvider),
    records: review.records,
    now: now,
  );

  final int overdueCount =
      path.tasks.where((TodayTask t) => t.overdue && !t.doneToday).length;

  final ContinueLearningTarget? video =
      ref.watch(continueLearningTargetProvider);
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
  final List<LibraryCourseData> recentCourses =
      studied.take(8).toList(growable: false);

  final ReadingDoc? continueDoc =
      ref.watch(readingLibraryProvider).continueDoc;

  final bool loggedIn = ref.watch(authSessionProvider).isLoggedIn;
  final Map<String, dynamic>? trial = ref.watch(homeTrialProvider).asData?.value;
  final UserAssetsSnapshot? assets =
      ref.watch(userAssetsProvider).asData?.value;
  final bool inTrial = trial?['in_trial'] == true;
  final bool isMember = (assets?.activeMembership ?? '').trim().isNotEmpty;
  // FSRS memory path is monthly; after known trial expiry, CTA soft-gates.
  // Fail open when trial status has not loaded yet.
  final bool fsrsGated = loggedIn && trial != null && !inTrial && !isMember;

  final bool hasSessionDue = dueCounts.hasSessionDue || effectiveClips > 0;
  final bool hasAnySignal =
      hasSessionDue || examErrors > 0 || !mastery.isEmpty || overdueCount > 0;

  return TodayPathSummary(
    dueCounts: dueCounts,
    effectiveClips: effectiveClips,
    examErrors: examErrors,
    mastery: mastery,
    overdueCount: overdueCount,
    recentCourses: recentCourses,
    continueDoc: continueDoc,
    loggedIn: loggedIn,
    fsrsGated: fsrsGated,
    hasSessionDue: hasSessionDue,
    hasAnySignal: hasAnySignal,
  );
});
