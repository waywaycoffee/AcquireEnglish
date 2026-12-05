import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../authentication/presentation/auth_session.dart';
import '../../daily_review/data/memory_item_store.dart';
import '../../daily_review/domain/daily_review.dart';
import '../../daily_review/domain/memory_item.dart';
import '../../daily_review/presentation/daily_review_provider.dart';
import '../../exam/data/exam_error_book_store.dart';
import '../../exam/domain/exam_profile.dart';
import '../../exam/presentation/exam_profile_provider.dart';
import '../../home/presentation/widgets/home_membership_section.dart';
import '../../player/domain/episode_clip_due.dart';
import '../../reading/data/reading_gloss.dart';
import '../../sync/data/user_assets_service.dart';
import '../../sync/presentation/user_assets_provider.dart';
import '../../words/domain/word_review_settings.dart';
import '../../words/presentation/learner_level_provider.dart';
import '../../words/presentation/word_review_settings_provider.dart';
import '../domain/course_plan.dart';
import '../domain/scene_mastery.dart';
import '../domain/today_review_summary.dart';
import '../domain/today_task.dart';
import 'course_plan_provider.dart';
import 'today_path_provider.dart';

/// Paint model for home「今日复习」— computed once per dependency tick.
class HomeTodayReviewSummary {
  const HomeTodayReviewSummary({
    required this.dueCounts,
    required this.effectiveClips,
    required this.newAvailable,
    required this.examErrors,
    required this.mastery,
    required this.overdueCount,
    required this.loggedIn,
    required this.fsrsGated,
  });

  final TodayReviewDueCounts dueCounts;
  final int effectiveClips;
  /// Favorites / enrolled cards waiting for first FSRS grade today.
  final int newAvailable;
  final int examErrors;
  final SceneMasterySnapshot mastery;
  final int overdueCount;
  final bool loggedIn;
  final bool fsrsGated;

  bool get hasSessionDue =>
      dueCounts.hasSessionDue || effectiveClips > 0 || newAvailable > 0;

  bool get hasDueOnly =>
      dueCounts.hasSessionDue || effectiveClips > 0;
}

/// Avoids re-running [reviewPlanForLearnerLevel] inside the scrollable card
/// build method on every unrelated Riverpod tick.
final Provider<HomeTodayReviewSummary> homeTodayReviewSummaryProvider =
    Provider<HomeTodayReviewSummary>((Ref ref) {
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
  final List<MemoryItem> memoryItems = ref.watch(memoryItemStoreProvider);
  final int clipDue = countDueClips(
    memoryItems: memoryItems,
    records: review.records,
    now: now,
  );
  final int effectiveClips = clipDue > 0 ? clipDue : dueCounts.clips;

  final String? familyId = ref.watch(
    examProfileProvider.select((ExamProfile profile) => profile.familyId),
  );
  final int examErrors = ref.watch(
    examErrorBookProvider.select((List<ExamErrorItem> all) {
      if (familyId == null || familyId.isEmpty) return all.length;
      return all
          .where(
            (ExamErrorItem e) =>
                e.familyId == familyId || e.familyId.isEmpty,
          )
          .length;
    }),
  );

  final List<CoursePlan> plans = ref.watch(
    coursePlanProvider.select((CoursePlanCatalog state) => state.plans),
  );
  final SceneMasterySnapshot mastery = computeSceneMastery(
    plans: plans,
    memoryItems: memoryItems,
    records: review.records,
    now: now,
  );

  final int overdueCount = path.tasks
      .where((TodayTask t) => t.overdue && !t.doneToday)
      .length;

  final bool loggedIn = ref.watch(
    authSessionProvider.select((AuthSessionState s) => s.isLoggedIn),
  );
  final Map<String, dynamic>? trial = ref.watch(
    homeTrialProvider.select(
      (AsyncValue<Map<String, dynamic>?> async) => async.asData?.value,
    ),
  );
  final String membership = ref.watch(
    userAssetsProvider.select(
      (AsyncValue<UserAssetsSnapshot?> async) =>
          (async.asData?.value?.activeMembership ?? '').trim(),
    ),
  );
  final bool inTrial = trial?['in_trial'] == true;
  final bool isMember = membership.isNotEmpty;
  final bool fsrsGated =
      loggedIn && trial != null && !inTrial && !isMember;

  return HomeTodayReviewSummary(
    dueCounts: dueCounts,
    effectiveClips: effectiveClips,
    newAvailable: plan.newAvailable,
    examErrors: examErrors,
    mastery: mastery,
    overdueCount: overdueCount,
    loggedIn: loggedIn,
    fsrsGated: fsrsGated,
  );
});
