import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../constants/strings.dart';
import '../../../ai_tutor/data/companion_teach_queue_store.dart';
import '../../../ai_tutor/presentation/companion_ball_controller.dart';
import '../../../ai_tutor/presentation/companion_jingjiang_batch.dart';
import '../../../authentication/presentation/account_storage.dart';
import '../../../community/data/english_browse_actions.dart';
import '../../../daily_path/data/journey_reminder.dart';
import '../../../daily_path/data/today_journey_store.dart';
import '../../../daily_path/domain/today_task.dart';
import '../../../daily_path/presentation/today_learning_setup.dart';
import '../../../daily_path/presentation/today_path_provider.dart';
import '../../../daily_path/presentation/today_video_seed.dart';
import '../../../daily_review/domain/daily_review.dart';
import '../../../daily_review/presentation/daily_review_provider.dart';
import '../../../daily_review/presentation/syllabus_overlap_dialog.dart';
import '../../../learner_model/data/journey_feedback_store.dart';
import '../../../learner_model/domain/journey_next_step.dart';
import '../../../learner_model/domain/learner_skill_profile.dart';
import '../../../learner_model/domain/learning_recommendation.dart';
import '../../../import_course/data/bilibili_cover_refresh.dart';
import '../../../import_course/data/bilibili_import_service.dart';
import '../../../learner_model/presentation/learner_skill_profile_provider.dart';
import '../../../library/domain/episode_local_ready.dart';
import '../../../library/presentation/library_catalog_provider.dart';
import '../../../library/presentation/library_mock_data.dart';
import '../../../library/presentation/widgets/ensuring_course_poster.dart';
import '../../../onboarding/domain/onboarding_profile.dart';
import '../../../onboarding/presentation/focus_recommendation.dart';
import '../../../onboarding/presentation/onboarding_provider.dart';
import '../../../player/presentation/learning_resume_provider.dart';
import '../../../reading/data/reading_slice_store.dart';
import '../../../reading/domain/reading_doc.dart';
import '../../../reading/presentation/reading_book_cover.dart';
import '../../../reading/presentation/reading_library_provider.dart';
import '../../../settings/presentation/settings_provider.dart';
import '../../../shared/presentation/media/cover_image.dart';
import '../../../shared/presentation/pad/app_design_tokens.dart';
import '../../../shared/presentation/perf/frame_jank_meter.dart';
import '../../../sync/data/acquire_api_client.dart';
import '../../../sync/presentation/daily_feed_provider.dart';
import '../../../words/domain/syllabus_book.dart';
import '../../../words/presentation/syllabus_books_provider.dart';
import '../../../words/domain/scene_memory_rules.dart';
import '../../../words/presentation/word_book_cover.dart';
import '../../../words/presentation/word_book_provider.dart';
import '../../../words/presentation/word_review_settings_provider.dart';
import '../learning_dashboard_provider.dart';

/// Opens the same reorder sheet used by [TodayActivityCard] (首页「调整顺序」).
List<TodayLearningStep> _personalOrder(WidgetRef ref, TodayJourneyStore store) {
  if (store.hasCustomOrder) return store.learningOrder;
  final profile = ref.read(learnerSkillProfileProvider);
  final stable = LearnerSkill.values.where((skill) => !profile.estimate(skill).calibrating);
  if (stable.length < 2) return store.learningOrder;
  int rank(LearnerSkill skill) => learnerBandIndex(profile.estimate(skill).band);
  final weakest = stable.reduce((a,b) => rank(a) <= rank(b) ? a : b);
  if (stable.where((s) => rank(s) == rank(weakest)).length != 1) return store.learningOrder;
  final priority = switch (weakest) {
    LearnerSkill.listening => TodayLearningStep.video,
    LearnerSkill.reading => TodayLearningStep.reading,
    LearnerSkill.speaking => TodayLearningStep.guidedOrTutor,
    LearnerSkill.vocab => TodayLearningStep.reviewWords,
  };
  return [priority, ...store.learningOrder.where((s) => s != priority)];
}

Future<void> showTodayQuotaEditor(
  BuildContext context,
  WidgetRef ref, {
  TodayJourneyStore? store,
}) async {
  final String account = ref.read(studyAccountProvider);
  final DateTime today = DateUtils.dateOnly(DateTime.now());
  final TodayJourneyStore target = store ?? TodayJourneyStore(account, today);
  final TodayStudyPlan todayPlan = target.studyPlan;
  final TodayStudyPlan plan = todayPlan.quotasConfigured
      ? todayPlan
      : TodayJourneyStore(
          account,
          DateTime(today.year, today.month, today.day - 1),
        ).studyPlan;
  final ({
    int videoMinutes,
    int vocabCount,
    int readingWords,
    int readingMinutes,
  })? picked = await showModalBottomSheet<
    ({int videoMinutes, int vocabCount, int readingWords, int readingMinutes})
  >(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: AppDesignTokens.appWhite,
    builder: (_) => _TodayQuotaSheet(
      videoMinutes: plan.minutesFor(TodayStudyTrack.video),
      vocabCount: plan.quotasConfigured ? plan.vocabCount : 20,
      readingWords: plan.quotasConfigured ? plan.readingWords : 500,
      readingMinutes: plan.minutesFor(TodayStudyTrack.reading),
    ),
  );
  if (picked == null ||
      !context.mounted ||
      account != ref.read(studyAccountProvider)) {
    return;
  }
  await target.saveQuotas(
    videoMinutes: picked.videoMinutes,
    vocabCount: picked.vocabCount,
    readingWords: picked.readingWords,
    readingMinutes: picked.readingMinutes,
  );
  if (context.mounted && account == ref.read(studyAccountProvider)) {
    await ref
        .read(wordReviewSettingsProvider.notifier)
        .setDailyNewLimit(picked.vocabCount);
  }
}

Future<void> showTodayLearningOrderEditor(
  BuildContext context,
  WidgetRef ref,
) async {
  final String account = ref.read(studyAccountProvider);
  final TodayJourneyStore store = TodayJourneyStore(account, DateTime.now());
  final List<TodayLearningStep> order =
      List<TodayLearningStep>.of(_personalOrder(ref, store));
  final bool? saved = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    backgroundColor: AppDesignTokens.appWhite,
    builder: (BuildContext sheetContext) => SafeArea(
      child: StatefulBuilder(
        builder: (BuildContext context, StateSetter refresh) => Column(
          children: <Widget>[
            ListTile(
              title: Text(
                '拖动调整今日学习顺序',
                style: TextStyle(color: AppDesignTokens.textPrimary),
              ),
            ),
            Expanded(
              child: ReorderableListView(
                onReorder: (int oldIndex, int newIndex) => refresh(() {
                  if (newIndex > oldIndex) newIndex -= 1;
                  order.insert(newIndex, order.removeAt(oldIndex));
                }),
                children: <Widget>[
                  for (final TodayLearningStep step in order)
                    ListTile(
                      key: ValueKey<TodayLearningStep>(step),
                      title: Text(step.label),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.pop(sheetContext, true),
                  child: const Text('保存顺序'),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  if (saved == true) {
    await store.saveLearningOrder(order);
  }
}

class TodayActivityCard extends ConsumerStatefulWidget {
  const TodayActivityCard({super.key});

  @override
  ConsumerState<TodayActivityCard> createState() => _TodayActivityCardState();
}

class _TodayActivityCardState extends ConsumerState<TodayActivityCard> {
  // 词书整本遍历代价高（上千条 × 两次），只在词书对象或日期变化时重算。
  List<WordEntry>? _statsWords;
  String? _statsDay;
  String _statsFingerprint = '';
  int _statsShots = 0;
  int _statsCollected = 0;

  bool _busy = false;
  bool _syncScheduled = false;

  DateTime _nextDay(DateTime today) =>
      DateTime(today.year, today.month, today.day + 1);

  /// Unified FSRS due count via todayPath (reviewSources), not wordBook SM2.
  int _unifiedDueCount() {
    final TodayPathState path = ref.read(todayPathProvider);
    int total = 0;
    for (final TodayTask task in path.tasks) {
      if (task.doneToday) continue;
      if (task.count > 0) {
        total += task.count;
      } else {
        total += 1;
      }
    }
    return total;
  }
  Future<bool> _syncProgress(TodayJourneyStore store) async {
    final TodayStudyPlan plan = store.studyPlan;
    if (!plan.quotasConfigured) return false;
    final LearningDailyRecord today = ref.read(learningActivityProvider).today;
    final int videoMs = math.max(plan.videoDoneMs, today.videoStudyMilliseconds);
    final int vocabFromActivity = _newWordsToday();
    final int vocab = math.max(plan.vocabDone, vocabFromActivity);
    int readingWords = plan.readingWordsDone;
    final ReadingLibraryState library = ref.read(readingLibraryProvider);
    final String account = ref.read(studyAccountProvider);
    for (final String key in today.readArticleKeys) {
      final ReadingDoc? doc = library.docById(key);
      if (doc == null) continue;
      // Serial-slice books are credited per finished slice, not by % of book.
      if (ReadingSliceStore.hasSeries(account, doc.id)) continue;
      final ReadingProgress? progress = library.progressFor(doc.id);
      final double pct = (progress?.percent ?? 0).clamp(0.0, 1.0);
      readingWords = math.max(
        readingWords,
        (doc.wordCount * pct).round(),
      );
    }
    final ReadingDoc? cont = library.continueDoc;
    if (cont != null && !ReadingSliceStore.hasSeries(account, cont.id)) {
      final ReadingProgress? progress = library.progressFor(cont.id);
      final double pct = (progress?.percent ?? 0).clamp(0.0, 1.0);
      readingWords = math.max(readingWords, (cont.wordCount * pct).round());
    }
    if (videoMs != plan.videoDoneMs ||
        vocab != plan.vocabDone ||
        readingWords != plan.readingWordsDone) {
      await store.saveProgress(
        videoDoneMs: videoMs,
        vocabDone: vocab,
        readingWordsDone: readingWords,
      );
      return true;
    }
    return false;
  }

  void _scheduleProgressSync(TodayJourneyStore store) {
    if (_syncScheduled || !store.canPersist) return;
    _syncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        if (!mounted) return;
        final bool seeded = await _ensureTodayContinuity(store);
        if (!mounted) return;
        final bool changed = await _syncProgress(store);
        if ((seeded || changed) && mounted) setState(() {});
      } finally {
        _syncScheduled = false;
      }
    });
  }

  /// Silently carry yesterday's quotas + materials so continue opens the next
  /// episode without a force-select popup. Explicit change stays on「今日学习 ›」.
  Future<bool> _ensureTodayContinuity(TodayJourneyStore store) async {
    final TodayJourneyStore yesterday = TodayJourneyStore(
      ref.read(studyAccountProvider),
      DateTime.now().subtract(const Duration(days: 1)),
    );
    bool changed = false;

    if (!store.studyPlan.quotasConfigured) {
      final TodayStudyPlan y = yesterday.studyPlan;
      final int videoMinutes = y.quotasConfigured ? y.videoMinutes : 20;
      final int vocabCount = y.quotasConfigured
          ? (yesterday.vocabBaseCount > 0
              ? yesterday.vocabBaseCount
              : y.vocabCount)
          : 20;
      final int readingWords = y.quotasConfigured ? y.readingWords : 500;
      await store.saveQuotas(
        videoMinutes: videoMinutes,
        vocabCount: vocabCount,
        readingWords: readingWords,
        readingMinutes: y.quotasConfigured ? y.readingMinutes : 10,
      );
      await ref
          .read(wordReviewSettingsProvider.notifier)
          .setDailyNewLimit(vocabCount);
      changed = true;
    }

    for (final TodayStudyTrack track in <TodayStudyTrack>[
      TodayStudyTrack.video,
      TodayStudyTrack.reading,
    ]) {
      if (store.selectedMaterials(track).isNotEmpty) continue;
      final List<JourneyActivity> prior =
          yesterday.selectedMaterials(track);
      if (prior.isEmpty) continue;
      await store.saveSelectedMaterials(track, prior);
      changed = true;
    }

    // First open / empty day: seed a level×age video with cover (like reading).
    if (store.selectedMaterials(TodayStudyTrack.video).isEmpty) {
      final bool seeded = await seedDefaultTodayVideoIfEmpty(ref, store);
      if (seeded) changed = true;
    }

    return changed;
  }

  Future<void> _editQuotas(TodayJourneyStore store) async {
    await showTodayQuotaEditor(context, ref, store: store);
    if (mounted) setState(() {});
  }

  JourneyTask? _videoPursuit() {
    final ContinueLearningTarget? resume =
        ref.read(continueLearningTargetProvider);
    if (resume == null) return null;
    final List<LibraryEpisodeItem> episodes = resume.course.episodes
        .where((LibraryEpisodeItem episode) => !episode.videoMissing)
        .toList();
    if (episodes.isEmpty) return null;
    int index = episodes.indexWhere(
      (LibraryEpisodeItem episode) => episode.id == resume.episode.id,
    );
    if (index < 0) {
      if (resume.episode.videoMissing) {
        final int rawIndex = resume.course.episodes.indexWhere(
          (LibraryEpisodeItem e) => e.id == resume.episode.id,
        );
        if (rawIndex >= 0) {
          for (int i = rawIndex + 1; i < resume.course.episodes.length; i++) {
            final LibraryEpisodeItem candidate = resume.course.episodes[i];
            if (candidate.videoMissing) continue;
            index = episodes.indexWhere(
              (LibraryEpisodeItem e) => e.id == candidate.id,
            );
            break;
          }
        }
      }
      if (index < 0) return null;
    }
    final LibraryEpisodeItem current = episodes[index];
    final LibraryEpisodeItem? next =
        index + 1 < episodes.length ? episodes[index + 1] : null;
    String routeOf(LibraryEpisodeItem episode) =>
        '/episodes/${Uri.encodeComponent(episode.id)}';
    String episodeLabel(LibraryEpisodeItem episode, int episodeIndex) {
      final String raw = episode.title.trim();
      if (raw.contains('第') && raw.contains('集')) return '继续$raw';
      return '继续第${episodeIndex + 1}集 · $raw';
    }

    final bool confirmedSeries = index >= 1 ||
        resume.course.completedEpisodes >= 1 ||
        (ref.read(lastLearningEpisodeProvider) ?? '').isNotEmpty;
    return seriesContinueTarget(
      SeriesProgress(
        itemCount: episodes.length,
        lastIndex: index,
        lastCompleted: current.completed || current.progressPercent >= 95,
        confirmed: confirmedSeries,
        currentTitle: episodeLabel(current, index),
        currentRoute: routeOf(current),
        nextTitle: next == null ? '' : episodeLabel(next, index + 1),
        nextRoute: next == null ? '' : routeOf(next),
      ),
      enabled: true,
      module: LearnModule.video,
    );
  }

  JourneyTask? _vocabPursuit() {
    final SyllabusBooksState books = ref.read(syllabusBooksProvider);
    final SyllabusBook? book = books.activeBook;
    if (book != null && !books.isComplete(book)) {
      return JourneyTask(
        route: syllabusBookSessionRoute(book.id),
        title: '背词 · ${book.title}',
        module: LearnModule.vocab,
      );
    }
    return const JourneyTask(
      route: '/words/syllabus?selectForStudy=1',
      title: '选择一本词书',
      module: LearnModule.vocab,
    );
  }

  JourneyTask? _readingPursuit() {
    final ReadingLibraryState library = ref.read(readingLibraryProvider);
    final ReadingDoc? continueDoc = library.continueDoc;
    final ReadingActiveSlice? serial = ref.read(readingActiveSliceProvider);
    final ReadingDoc? preferred = _resolveTodayReadingDoc(
      slice: serial,
      todayReadings: TodayJourneyStore(
        ref.read(studyAccountProvider),
        DateTime.now(),
      ).selectedMaterials(TodayStudyTrack.reading),
      continueDoc: continueDoc,
      library: library,
    );
    if (preferred != null &&
        serial != null &&
        !serial.finished &&
        serial.doc.id == preferred.id) {
      return JourneyTask(
        route:
            '/reading/${Uri.encodeComponent(serial.doc.id)}'
            '?slice=${serial.progress.currentIndex}',
        title: '读${serial.doc.displayTitle} · 第 ${serial.slice.fraction} 片',
        module: LearnModule.reading,
      );
    }
    final ReadingDoc? book = preferred ?? continueDoc;
    if (book != null) {
      return JourneyTask(
        route: '/reading/${Uri.encodeComponent(book.id)}',
        title: '继续读${book.displayTitle}',
        module: LearnModule.reading,
      );
    }
    final LearnerSkillProfile profile = ref.read(learnerSkillProfileProvider);
    final FocusRecommendation article = buildFocusRecommendation(
      profile: ref.read(onboardingProvider).copyWith(focusId: 'reading'),
      prefs: ref.read(learningPreferencesProvider),
      courses: const <LibraryCourseData>[],
      readingDocs: ref.read(readingLibraryProvider).all,
      activeBook: null,
      levelOverride: profile.recommendationEstimate(LearnerSkill.reading).band,
    );
    if (article.route.startsWith('/reading/')) {
      return JourneyTask(
        route: article.route,
        title: article.title,
        module: LearnModule.reading,
      );
    }
    return const JourneyTask(
      route: '/reading',
      title: '打开书库选一篇',
      module: LearnModule.reading,
    );
  }

  JourneyTask? _pursuitFor(TodayStudyTrack track) {
    return switch (track) {
      TodayStudyTrack.video => _videoPursuit(),
      TodayStudyTrack.vocab => _vocabPursuit(),
      TodayStudyTrack.reading => _readingPursuit(),
    };
  }

  String _trackLabel(TodayStudyTrack track) => switch (track) {
        TodayStudyTrack.video => '视频',
        TodayStudyTrack.vocab => '背单词',
        TodayStudyTrack.reading => '阅读',
      };

  Future<void> _seedTomorrow(
    String account,
    DateTime today,
    TodayJourneyStore store,
  ) async {
    final TodayJourneyStore tomorrow = TodayJourneyStore(
      account,
      _nextDay(today),
    );
    if (tomorrow.studyPlan.quotasConfigured) return;
    final TodayStudyPlan plan = store.studyPlan;
    await tomorrow.saveQuotas(
      videoMinutes: plan.videoMinutes,
      vocabCount: plan.vocabCount,
      readingWords: plan.readingWords,
      readingMinutes: plan.readingMinutes,
    );
    final TodayStudyTrack? last = plan.lastTrack ?? plan.nextTrack;
    final JourneyTask? pursuit =
        last == null ? null : _pursuitFor(last);
    if (pursuit != null) {
      await tomorrow.saveActivity(
        journeyActivity(route: pursuit.route, title: pursuit.title),
        planned: true,
        reason: '接着昨天继续${_trackLabel(last!)}',
      );
    }
    // Carry today's picked materials so tomorrow continues the same series.
    for (final TodayStudyTrack track in <TodayStudyTrack>[
      TodayStudyTrack.video,
      TodayStudyTrack.reading,
    ]) {
      final List<JourneyActivity> materials =
          store.selectedMaterials(track);
      if (materials.isEmpty) continue;
      if (tomorrow.selectedMaterials(track).isNotEmpty) continue;
      await tomorrow.saveSelectedMaterials(track, materials);
    }
    if (ref.read(learningSettingsProvider).reminder && pursuit != null) {
      await scheduleJourneyReminder(
        day: _nextDay(today),
        title: pursuit.title,
        body: '点下一步，接着昨天继续学',
      );
    }
  }

  int _newWordsToday() => ref
      .read(dailyReviewProvider)
      .days[reviewDayKey(ref.read(reviewClockProvider)())]
      ?.newLearned ?? 0;

  bool _hasDueWords() {
    final DailyReviewState review = ref.read(dailyReviewProvider);
    final DateTime now = ref.read(reviewClockProvider)();
    return ref.read(reviewSourcesProvider).any((ReviewSource source) {
      final ReviewRecord? record = review.records[source.key];
      return source.kind == ReviewKind.word &&
          !source.key.startsWith('recommended:') &&
          record != null && !record.isNew && !record.card.due.isAfter(now);
    });
  }

  TodayLearningStep? _nextLearningStep(TodayJourneyStore store) {
    final TodayStudyPlan plan = store.studyPlan;
    final SyllabusBooksState books = ref.read(syllabusBooksProvider);
    final SyllabusBook? book = books.activeBook;
    final DailyReviewState review = ref.read(dailyReviewProvider);
    final int learned = _newWordsToday();
    return _personalOrder(ref, store).where((TodayLearningStep step) => switch (step) {
      TodayLearningStep.newWords =>
        !plan.vocabTrackDone && learned < plan.vocabCount &&
            learned < review.dailyNewLimit &&
            (book == null || !books.isComplete(book)),
      TodayLearningStep.video => !plan.videoDone,
      TodayLearningStep.reviewWords => _hasDueWords(),
      TodayLearningStep.reading => !plan.readingDone,
      TodayLearningStep.guidedOrTutor => !store.oralTrackDone,
      TodayLearningStep.photoChat => !store.oralIntroDone,
    }).firstOrNull;
  }

  Future<void> _editLearningOrder(TodayJourneyStore store) async {
    await showTodayLearningOrderEditor(context, ref);
    if (mounted) setState(() {});
  }

  Future<void> _runNext() async {
    if (_busy) return;
    setState(() => _busy = true);
    final DateTime today = DateTime.now();
    final String account = ref.read(studyAccountProvider);
    final TodayJourneyStore store = TodayJourneyStore(account, today);
    try {
      await _ensureTodayContinuity(store);
      if (!mounted || !store.studyPlan.quotasConfigured) return;
      await _syncProgress(store);
      while (mounted && ref.read(studyAccountProvider) == account) {
        final TodayLearningStep? step = _nextLearningStep(store);
        if (step == null) {
          await _seedTomorrow(account, today, store);
          await store.saveStage(JourneyStage.done);
          return;
        }
        await store.saveStage(JourneyStage.learn);
        if (!mounted) return;
        if (step == TodayLearningStep.photoChat) {
          await offerTodayOralIntro(
            context,
            ref,
            alreadyDone: store.oralIntroDone,
            markDone: store.markOralIntroDone,
          );
        } else if ((step, store.selectedMaterial(TodayStudyTrack.video))
            case (TodayLearningStep.video, final JourneyActivity selected)) {
          // Prefer next episode of yesterday's / today's picked series.
          await _openSelectedVideo(selected);
        } else if (step == TodayLearningStep.video) {
          final JourneyTask? pursuit = _videoPursuit();
          if (pursuit != null) {
            await context.push(pursuit.route);
          } else if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('点「今日学习」旁三角选择要看的视频'),
              ),
            );
          }
          return;
        } else {
          final String route = switch (step) {
            TodayLearningStep.newWords => _vocabPursuit()!.route,
            TodayLearningStep.video => _videoPursuit()?.route ?? '/library',
            TodayLearningStep.reviewWords => '/review/session?due=1&kind=word',
            TodayLearningStep.reading =>
              store.selectedMaterial(TodayStudyTrack.reading)?.route ??
                  _readingPursuit()!.route,
            TodayLearningStep.guidedOrTutor => '/ai-tutor',
            TodayLearningStep.photoChat => '/ai-tutor/photo',
          };
          if (step == TodayLearningStep.guidedOrTutor &&
              ref.read(companionBallProvider).mode.isJingjiang) {
            final CompanionTeachQueueStore teachQueue =
                CompanionTeachQueueStore(account, today);
            if (teachQueue.canOfferBatch(store.studyPlan)) {
              await offerJingjiangBatchIfReady(context, ref, forcePrompt: true);
              if (!mounted || ref.read(studyAccountProvider) != account) {
                return;
              }
              await _syncProgress(store);
              if (!mounted || _nextLearningStep(store) == step) return;
              continue;
            }
          }
          await context.push(route);
        }
        if (!mounted || ref.read(studyAccountProvider) != account) return;
        await _syncProgress(store);
        if (!mounted || _nextLearningStep(store) == step) return;
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openRefreshBatch({TodayStudyTrack? trackHint}) async {
    final List<ScoredLearnCandidate> picks = _refreshCandidates();
    if (!mounted) return;
    final ScoredLearnCandidate? chosen =
        await showModalBottomSheet<ScoredLearnCandidate>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: AppDesignTokens.appWhite,
      builder: (_) => _RefreshBatchSheet(
        candidates: picks,
        onFeedback: (ScoredLearnCandidate item, LearnFeedback feedback) async {
          await JourneyFeedbackStore(
            ref.read(studyAccountProvider),
          ).apply(
            id: item.candidate.route,
            module: item.candidate.module,
            feedback: feedback,
          );
        },
      ),
    );
    if (!mounted || chosen == null) return;
    final TodayJourneyStore store = TodayJourneyStore(
      ref.read(studyAccountProvider),
      DateTime.now(),
    );
    final TodayStudyTrack track = switch (chosen.candidate.module) {
      LearnModule.video => TodayStudyTrack.video,
      LearnModule.vocab => TodayStudyTrack.vocab,
      LearnModule.reading || LearnModule.oral => TodayStudyTrack.reading,
    };
    await store.saveProgress(lastTrack: trackHint ?? track);
    await store.saveActivity(journeyActivity(
      route: chosen.candidate.route,
      title: chosen.candidate.title,
    ));
    await context.push(chosen.candidate.route);
    if (mounted) setState(() {});
  }

  List<ScoredLearnCandidate> _refreshCandidates() {
    final LearnerSkillProfile profile = ref.read(learnerSkillProfileProvider);
    final OnboardingProfile onboarding = ref.read(onboardingProvider);
    final JourneyFeedbackStore feedback = JourneyFeedbackStore(
      ref.read(studyAccountProvider),
    );
    final AcquirePreferencesDto prefs = ref.read(learningPreferencesProvider);
    final List<LibraryCourseData> courses = ref.read(libraryCatalogProvider);
    final ReadingLibraryState reading = ref.read(readingLibraryProvider);
    final List<LearnCandidate> candidates = <LearnCandidate>[];

    // Up to 5 video picks via level + interest ranking.
    // Prefer subtitle-ready / smooth-play episodes (Minecraft packs etc.).
    final List<String> interestTags = <String>[
      ...onboarding.interestIds,
      ...prefs.tags,
    ];
    final bool wantsGames = interestTags.any(
      (String t) =>
          t == 'games' ||
          t.contains('游戏') ||
          t.toLowerCase().contains('minecraft'),
    );
    final List<LearnCandidate> videoPool = <LearnCandidate>[];
    for (final LibraryCourseData course in courses) {
      for (final LibraryEpisodeItem episode in course.episodes) {
        if (episode.videoMissing) continue;
        final String route = '/episodes/${Uri.encodeComponent(episode.id)}';
        if (feedback.isHidden(route)) continue;
        final bool subtitleReady =
            episodeHasEnglishStudySubtitles(episode);
        final bool gameHit = episodeLooksLikeMinecraft(course, episode) ||
            courseLooksLikeMinecraft(course);
        videoPool.add(
          LearnCandidate(
            id: route,
            title: episode.title,
            route: route,
            module: LearnModule.video,
            contentBand: contentBandOrFallback(
              course.level,
              profile.recommendationEstimate(LearnerSkill.listening).band,
            ),
            interestMatch: onboarding.focusId == 'video' ||
                (onboarding.focusId?.isEmpty ?? true) ||
                (wantsGames && gameHit),
            subtitleReady: subtitleReady,
          ),
        );
      }
    }
    videoPool.sort((LearnCandidate a, LearnCandidate b) {
      final int bySubs =
          (b.subtitleReady ? 1 : 0).compareTo(a.subtitleReady ? 1 : 0);
      if (bySubs != 0) return bySubs;
      return 0;
    });
    final List<ScoredLearnCandidate> rankedVideo = rankLearnCandidates(
      candidates: videoPool,
      profile: profile,
      difficultyShift: feedback.difficultyShifts,
    );
    for (final ScoredLearnCandidate item in rankedVideo.take(5)) {
      candidates.add(item.candidate);
    }

    // Reading candidates (several).
    final List<LearnCandidate> readingPool = <LearnCandidate>[];
    for (final ReadingDoc doc in reading.all) {
      final String route = '/reading/${Uri.encodeComponent(doc.id)}';
      if (feedback.isHidden(route)) continue;
      readingPool.add(
        LearnCandidate(
          id: route,
          title: doc.displayTitle,
          route: route,
          module: LearnModule.reading,
          contentBand: contentBandOrFallback(
            doc.level,
            profile.recommendationEstimate(LearnerSkill.reading).band,
          ),
          interestMatch: onboarding.focusId == 'reading',
          pursuit: reading.continueDoc?.id == doc.id,
        ),
      );
    }
    if (readingPool.isEmpty) {
      final FocusRecommendation article = buildFocusRecommendation(
        profile: onboarding.copyWith(focusId: 'reading'),
        prefs: prefs,
        courses: const <LibraryCourseData>[],
        readingDocs: reading.all,
        activeBook: null,
        levelOverride:
            profile.recommendationEstimate(LearnerSkill.reading).band,
      );
      if (article.route.startsWith('/reading/')) {
        readingPool.add(
          LearnCandidate(
            id: article.route,
            title: article.title,
            route: article.route,
            module: LearnModule.reading,
            contentBand: contentBandOrFallback(
              article.contentBand,
              profile.recommendationEstimate(LearnerSkill.reading).band,
            ),
            interestMatch: true,
          ),
        );
      }
    }
    final List<ScoredLearnCandidate> rankedReading = rankLearnCandidates(
      candidates: readingPool,
      profile: profile,
      difficultyShift: feedback.difficultyShifts,
    );
    for (final ScoredLearnCandidate item in rankedReading.take(5)) {
      candidates.add(item.candidate);
    }

    // Vocab: prefer active book level band.
    final SyllabusBooksState books = ref.read(syllabusBooksProvider);
    final SyllabusBook? selected = books.activeBook;
    final SyllabusBook? active =
        selected != null && !books.isComplete(selected) ? selected : null;
    candidates.add(
      LearnCandidate(
        id: active?.id ?? 'vocab-books',
        title: active == null ? '打开词书挑一组新词' : '继续背 · ${active.title}',
        route: active == null
            ? '/words/syllabus'
            : syllabusBookSessionRoute(active.id),
        module: LearnModule.vocab,
        contentBand: profile.estimate(LearnerSkill.vocab).band,
        interestMatch: onboarding.focusId == 'vocab',
        pursuit: active != null,
        notInterested: feedback.isHidden('/words'),
      ),
    );

    return rankLearnCandidates(
      candidates: candidates,
      profile: profile,
      difficultyShift: feedback.difficultyShifts,
    );
  }

  Future<void> _openSelectedVideo(JourneyActivity selected) async {
    final Uri uri = Uri.parse(selected.route);
    final String? url = uri.queryParameters['watchUrl'];
    String? episodeId = uri.pathSegments.firstOrNull == 'episodes'
        ? uri.pathSegments.lastOrNull : null;
    if (url != null) {
      try {
        episodeId = await ensureEnglishBrowseEpisode(ref, item: AcquireDailyFeedItemDto(
          id: url, bvid: '', title: selected.title, watchUrl: url, author: '',
        ));
      } catch (_) {
        // The source may be temporarily unavailable.
      }
    }
    if (!mounted) return;
    final String? courseId = uri.queryParameters['courseId'];
    final LibraryCourseData? course = ref.read(libraryCatalogProvider).where(
      (LibraryCourseData course) => course.id == courseId ||
          (episodeId != null && course.episodes.any((episode) => episode.id == episodeId)),
    ).firstOrNull;
    final LibraryEpisodeItem? episode = course == null ? null : nextStudyEpisode(
      course,
      lastEpisodeId: ref.read(lastLearningEpisodeProvider),
    );
    final String? id = episode?.id ?? (course == null ? episodeId : null);
    if (id == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('暂时无法播放这项素材，可重试或重新选择。')),
      );
      return;
    }
    await context.push(Uri(
      pathSegments: <String>['', 'episodes', id],
      queryParameters: course == null ? null : <String, String>{'courseId': course.id},
    ).toString());
  }

  Future<void> _chooseStudyMaterial() async {
    final String account = ref.read(studyAccountProvider);
    final TodayJourneyStore store = TodayJourneyStore(account, DateTime.now());
    final List<JourneyActivity> videos =
        store.selectedMaterials(TodayStudyTrack.video);
    final List<JourneyActivity> readings =
        store.selectedMaterials(TodayStudyTrack.reading);
    final String? route = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: AppDesignTokens.appWhite,
      builder: (BuildContext sheetContext) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const ListTile(
                title: Text('更换今日学习内容'),
                subtitle: Text('未改动时会优先接着昨天的下一集'),
              ),
              ListTile(
                leading: const Icon(Icons.play_circle_outline),
                title: Text(videos.isEmpty ? '选择要看的视频' : '更换视频'),
                subtitle: Text(
                  videos.isEmpty
                      ? '尚未选择 · 可接着上次进度'
                      : videos.map((JourneyActivity e) => e.title).join(' · '),
                ),
                onTap: () => Navigator.pop(sheetContext, 'select-video'),
              ),
              ListTile(
                leading: const Icon(Icons.auto_stories_outlined),
                title: Text(readings.isEmpty ? '选择要读的书' : '更换读物'),
                subtitle: Text(
                  readings.isEmpty
                      ? '尚未选择 · 可接着上次进度'
                      : readings.map((JourneyActivity e) => e.title).join(' · '),
                ),
                onTap: () => Navigator.pop(sheetContext, 'select-reading'),
              ),
              ListTile(
                leading: const Icon(Icons.photo_camera_outlined),
                title: const Text(Strings.photoChat),
                onTap: () => Navigator.pop(sheetContext, '/ai-tutor/photo'),
              ),
            ],
          ),
        ),
      ),
    );
    if (route == null || !mounted || ref.read(studyAccountProvider) != account) {
      return;
    }
    if (route == 'select-video') {
      // Library adds materials itself (multi-select + duration confirm).
      await context.push('/library?selectForStudy=1');
      if (mounted) setState(() {});
      return;
    }
    if (route == 'select-reading') {
      await context.push('/reading?selectForStudy=1');
      if (mounted) setState(() {});
      return;
    }
    await context.push(route);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final Stopwatch buildWatch = Stopwatch()..start();
    final String account = ref.watch(studyAccountProvider);
    final Stopwatch seg = Stopwatch()..start();
    // Only watch fields that paint this card. Action handlers use ref.read.
    ref
      ..watch(
        continueLearningTargetProvider.select(
          (ContinueLearningTarget? t) => t?.episode.id,
        ),
      )
      ..watch(
        learningActivityProvider.select(
          (LearningActivityState a) => (
            a.today.videoStudyMilliseconds,
            a.today.savedWordCount,
            a.today.readingStudyMilliseconds,
          ),
        ),
      )
      ..watch(
        dailyReviewProvider.select((DailyReviewState s) {
          final ReviewDay? day =
              s.days[reviewDayKey(ref.read(reviewClockProvider)())];
          return (day?.newLearned, day?.reviews, s.dailyNewLimit);
        }),
      )
      ..watch(
        syllabusBooksProvider.select(
          (SyllabusBooksState b) => (
            b.activeBookId,
            b.activeBook?.title,
            b.activeBook?.coverUrl,
          ),
        ),
      )
      ..watch(readingActiveSliceProvider)
      ..watch(readingLibraryProvider.select((ReadingLibraryState s) => s.ready));
    FrameJankMeter.span('card.watchMain', seg.elapsedMicroseconds);
    seg.reset();
    ref.watch(
      wordBookProvider.select(
        (List<WordEntry> words) => _photoOcrStatsFingerprint(words),
      ),
    );
    FrameJankMeter.span('card.watchWords', seg.elapsedMicroseconds);
    FrameJankMeter.span('card.watch', seg.elapsedMicroseconds);
    final DateTime today = DateTime.now();
    final TodayJourneyStore store = TodayJourneyStore(account, today);
    _scheduleProgressSync(store);
    final TodayStudyPlan plan = store.studyPlan;
    seg.reset();
    FrameJankMeter.span('card.store', seg.elapsedMicroseconds);
    final int due = _unifiedDueCount();
    final TodayLearningStep? nextStep = _nextLearningStep(store);
    seg.reset();
    FrameJankMeter.span('card.due', seg.elapsedMicroseconds);
    final List<JourneyActivity> todayVideos =
        store.selectedMaterials(TodayStudyTrack.video);
    final List<JourneyActivity> todayReadings =
        store.selectedMaterials(TodayStudyTrack.reading);
    seg.reset();
    FrameJankMeter.span('card.materials', seg.elapsedMicroseconds);
    final SyllabusBook? activeBook = ref.watch(syllabusBooksProvider).activeBook;
    final ReadingActiveSlice? readingSlice =
        ref.watch(readingActiveSliceProvider);
    final ReadingLibraryState readingLibrary =
        ref.read(readingLibraryProvider);
    final ReadingDoc? readingDoc = _resolveTodayReadingDoc(
      slice: readingSlice,
      todayReadings: todayReadings,
      continueDoc: readingLibrary.continueDoc,
      library: readingLibrary,
    );
    final ({int shotsToday, int collectedWords}) photoStats =
        _photoOcrStats(ref.read(wordBookProvider), today);
    FrameJankMeter.span('card.photo', seg.elapsedMicroseconds);
    FrameJankMeter.span('todayCard.prep', buildWatch.elapsedMicroseconds);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        DecoratedBox(
          decoration: BoxDecoration(
            color: AppDesignTokens.appWhite,
            borderRadius: BorderRadius.circular(20),
            boxShadow: AppDesignTokens.toyCardShadow,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  nextStep == null && plan.quotasConfigured
                      ? '今日计划已完成'
                      : (todayVideos.isNotEmpty || todayReadings.isNotEmpty
                          ? '接着昨天的内容继续'
                          : '按计划接着学'),
                  style: TextStyle(
                    color: AppDesignTokens.navAccent,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: <Widget>[
                    TextButton(
                      onPressed: _chooseStudyMaterial,
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        foregroundColor: AppDesignTokens.textPrimary,
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            '今日学习',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 24,
                            ),
                          ),
                          Icon(Icons.arrow_drop_down_rounded, size: 28),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: ActionChip(
                          avatar: Icon(
                            Icons.menu_book_outlined,
                            size: 16,
                            color: AppDesignTokens.navAccent,
                          ),
                          label: Text(
                            (activeBook?.title.trim().isNotEmpty ?? false)
                                ? activeBook!.title.trim()
                                : '选择词书',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppDesignTokens.textPrimary,
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                            ),
                          ),
                          backgroundColor: AppDesignTokens.appWhite,
                          side: BorderSide(
                            color: AppDesignTokens.borderGray,
                          ),
                          onPressed: () => context.push(
                            '/words/syllabus?selectForStudy=1',
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _TodayLearningHubGrid(
                  videoTile: _buildVideoModuleTile(
                    plan: plan,
                    videos: todayVideos,
                  ),
                  readingTile: _buildReadingModuleTile(
                    plan: plan,
                    slice: readingSlice,
                    doc: readingDoc,
                  ),
                  photoTile: _buildPhotoModuleTile(photoStats),
                  vocabTile: _buildVocabModuleTile(
                    plan: plan,
                    book: activeBook,
                    due: due,
                  ),
                ),
                if (plan.quotasConfigured &&
                    plan.vocabCount > 0 &&
                    plan.vocabTrackDone) ...<Widget>[
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      key: const Key('home-vocab-bonus'),
                      onPressed:
                          _busy ? null : () => unawaited(_addMoreVocab(store)),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('再背几个'),
                    ),
                  ),
                ],
                const JingjiangBatchHomeBanner(),
                const SizedBox(height: 14),
                Text(
                  _personalOrder(ref, store).map((TodayLearningStep step) => step.label).join(' → '),
                ),
                TextButton(
                  onPressed: _busy ? null : () => _editLearningOrder(store),
                  child: const Text('调整学习顺序'),
                ),
                if (nextStep != null || !plan.quotasConfigured) ...<Widget>[
                  const SizedBox(height: 12),
                  _JourneyNextStepPanel(
                    stepLabel: nextStep == null ? '设好今日配额' : nextStep.label,
                    detail: nextStep == null
                        ? '三轨填好后会自动串好复习与新学'
                        : _nextStepPanelDetail(nextStep, due),
                  ),
                ],
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: _busy || (plan.quotasConfigured && nextStep == null)
                      ? null
                      : _runNext,
                  child: Text(nextStep == null && plan.quotasConfigured
                      ? '今日计划已完成'
                      : nextStep == null || !plan.quotasConfigured
                          ? '继续学习'
                          : '继续学习 · ${nextStep.label}'),
                ),
                if (plan.quotasConfigured) ...<Widget>[
                  const SizedBox(height: 8),
                  Row(
                    children: <Widget>[
                      TextButton(
                        onPressed: _busy ? null : () => _editQuotas(store),
                        child: Text(
                          '改配额',
                          style: TextStyle(
                            color: AppDesignTokens.textSecondary,
                          ),
                        ),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: _busy ? null : () => _openRefreshBatch(),
                        child: Text(
                          '刷一批',
                          style: TextStyle(
                            color: AppDesignTokens.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.center,
          child: TextButton(
            onPressed: _busy
                ? null
                : () => context.push(
                      due > 0 ? '/review/session?due=1' : '/review',
                    ),
            child: Text(
              due > 0 ? '去今日复习 · 到期 $due' : '自己去复习 / 词书',
              style: TextStyle(color: AppDesignTokens.textSecondary),
            ),
          ),
        ),
      ],
    );
  }

  String _nextStepPanelDetail(TodayLearningStep step, int due) {
    return switch (step) {
      TodayLearningStep.reviewWords => due > 0
          ? '到期 $due 项 · 做完自动进下一轨'
          : '到期复习优先',
      TodayLearningStep.newWords => '按今日单词配额继续新学',
      TodayLearningStep.video => '点继续会打开今日视频或上次进度',
      TodayLearningStep.reading => '按今日阅读字数配额继续',
      TodayLearningStep.guidedOrTutor => '数字人 / 伴学跟练一段',
      TodayLearningStep.photoChat => '拍照识别场景，开口聊几句',
    };
  }

  ReadingDoc? _resolveReadingDoc(List<JourneyActivity> readings) {
    if (readings.isEmpty) return null;
    final ReadingLibraryState library = ref.read(readingLibraryProvider);
    for (final JourneyActivity item in readings) {
      final Uri uri = Uri.tryParse(item.route) ?? Uri();
      final List<String> parts = uri.pathSegments;
      final int idx = parts.indexOf('reading');
      if (idx >= 0 && idx + 1 < parts.length) {
        final String id = Uri.decodeComponent(parts[idx + 1]);
        final ReadingDoc? doc = library.docById(id);
        if (doc != null) return doc;
      }
      final ReadingDoc? byTitle = library.all
          .where((ReadingDoc d) => d.displayTitle == item.title.trim())
          .firstOrNull;
      if (byTitle != null) return byTitle;
    }
    return null;
  }

  /// Prefer the book opened most recently today over a stale pinned/serial
  /// selection (e.g. still showing Pride after reading Wizard of Oz).
  ReadingDoc? _resolveTodayReadingDoc({
    required ReadingActiveSlice? slice,
    required List<JourneyActivity> todayReadings,
    required ReadingDoc? continueDoc,
    required ReadingLibraryState library,
  }) {
    final ReadingDoc? pinned = _resolveReadingDoc(todayReadings);
    if (continueDoc != null) {
      final DateTime? opened =
          library.progressFor(continueDoc.id)?.lastOpenedAt;
      if (opened != null) {
        final DateTime now = DateTime.now();
        final bool openedToday = opened.year == now.year &&
            opened.month == now.month &&
            opened.day == now.day;
        if (openedToday) {
          final int openedMs = opened.millisecondsSinceEpoch;
          final int sliceMs = slice?.progress.updatedAtMs ?? 0;
          if (slice == null ||
              slice.doc.id != continueDoc.id ||
              openedMs >= sliceMs) {
            return continueDoc;
          }
        }
      }
    }
    return slice?.doc ?? pinned ?? continueDoc;
  }

  /// Stable select key so unrelated favorite edits do not rebuild this card.
  void _ensurePhotoStats(List<WordEntry> favorites, String day) {
    if (identical(_statsWords, favorites) && _statsDay == day) return;
    _statsWords = favorites;
    _statsDay = day;
    _statsFingerprint = _computePhotoStatsFingerprint(favorites, day);
    final ({int shotsToday, int collectedWords}) value =
        _computePhotoOcrStats(favorites, day);
    _statsShots = value.shotsToday;
    _statsCollected = value.collectedWords;
  }

  String _photoOcrStatsFingerprint(List<WordEntry> favorites) {
    _ensurePhotoStats(favorites, reviewDayKey(DateTime.now()));
    return _statsFingerprint;
  }

  static String _computePhotoStatsFingerprint(
    List<WordEntry> favorites,
    String day,
  ) {
    final StringBuffer buf = StringBuffer(day);
    for (final WordEntry entry in favorites) {
      if (!entry.favorite) continue;
      if (!entry.occurrences.any(isPhotoOcrOccurrence)) continue;
      final int? ms = entry.collectedAtMs;
      if (ms == null) continue;
      final DateTime collectedAt =
          DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
      if (reviewDayKey(collectedAt) != day) continue;
      buf
        ..write('|')
        ..write(entry.entryId)
        ..write(':')
        ..write(ms);
    }
    return buf.toString();
  }

  ({int shotsToday, int collectedWords}) _photoOcrStats(
    List<WordEntry> favorites,
    DateTime today,
  ) {
    _ensurePhotoStats(favorites, reviewDayKey(today));
    return (shotsToday: _statsShots, collectedWords: _statsCollected);
  }

  static ({int shotsToday, int collectedWords}) _computePhotoOcrStats(
    List<WordEntry> favorites,
    String day,
  ) {
    final Set<String> shotKeys = <String>{};
    int collected = 0;
    for (final WordEntry entry in favorites) {
      if (!entry.favorite) continue;
      final List<WordOccurrence> photoHits = entry.occurrences
          .where(isPhotoOcrOccurrence)
          .toList(growable: false);
      if (photoHits.isEmpty) continue;
      final int? ms = entry.collectedAtMs;
      if (ms == null) continue;
      final DateTime collectedAt =
          DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
      if (reviewDayKey(collectedAt) != day) continue;
      collected += 1;
      WordOccurrence? todayHit;
      for (final WordOccurrence o in photoHits) {
        todayHit = o;
        break;
      }
      shotKeys.add(photoOcrShotKey(entry, todayHit ?? photoHits.first));
    }
    return (shotsToday: shotKeys.length, collectedWords: collected);
  }

  Widget _buildVideoModuleTile({
    required TodayStudyPlan plan,
    required List<JourneyActivity> videos,
  }) {
    final JourneyActivity? first = videos.isEmpty ? null : videos.first;
    final String subtitle = first == null
        ? '按水平与年龄为你推荐'
        : (first.title.trim().isEmpty ? '今日视频' : first.title.trim());
    final double progress =
        plan.videoMinutes <= 0 ? 0 : plan.videoProgress.clamp(0.0, 1.0);
    final String progressLabel = plan.videoMinutes <= 0
        ? '今日跳过'
        : '进度 ${(progress * 100).round()}%';
    return _TodayModuleTile(
      label: '视频',
      subtitle: subtitle,
      progressLabel: progressLabel,
      progress: progress,
      showBar: plan.videoMinutes > 0,
      cta: first == null ? '去选视频 ›' : '继续看 ›',
      onTap: () {
        if (first != null) {
          unawaited(_openSelectedVideo(first));
          return;
        }
        unawaited(context.push('/library?selectForStudy=1&v=home'));
      },
      cover: first == null
          ? const _TodayModuleCoverPlaceholder(
              icon: Icons.play_circle_fill_rounded,
              tint: Color(0xFF355F8A),
            )
          : Builder(
              builder: (BuildContext context) {
                final resolved = _resolveJourneyVideo(ref, first);
                final BorderRadius radius = BorderRadius.circular(14);
                return Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    _JourneyVideoCover(
                      course: resolved.course,
                      episode: resolved.episode,
                      route: first.route,
                      borderRadius: radius,
                    ),
                    Center(
                      child: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.38),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.play_arrow_rounded,
                          color: Colors.white,
                          size: 24,
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
    );
  }

  Widget _buildReadingModuleTile({
    required TodayStudyPlan plan,
    required ReadingActiveSlice? slice,
    required ReadingDoc? doc,
  }) {
    final ReadingDoc? book = doc;
    final String subtitle = slice != null
        ? '第 ${slice.slice.fraction} 片 · ~${slice.slice.estimatedMinutes} 分'
        : (book == null ? '从书库挑一本今日读物' : book.displayTitle);
    final double ring = slice?.progress.fractionDone ??
        (plan.readingWords <= 0 ? 0 : plan.readingProgress.clamp(0.0, 1.0));
    final String progressLabel = slice != null
        ? '全书 ${(ring * 100).round()}%'
        : (plan.readingWords <= 0
            ? '今日跳过'
            : '${plan.readingWordsDone}/${plan.readingWords} 词');
    return _TodayModuleTile(
      label: '阅读',
      subtitle: subtitle,
      progressLabel: progressLabel,
      progress: ring,
      showBar: false,
      showRing: true,
      cta: book == null ? '去选读物 ›' : '继续读 ›',
      onTap: () {
        final JourneyTask? task = _readingPursuit();
        unawaited(context.push(task?.route ?? '/reading'));
      },
      cover: book == null
          ? const _TodayModuleCoverPlaceholder(
              icon: Icons.menu_book_rounded,
              tint: Color(0xFF8B5A2B),
            )
          : ReadingBookCover(
              title: book.displayTitle,
              level: book.level,
              coverUrl: book.coverUrl,
            ),
    );
  }

  Widget _buildPhotoModuleTile(({int shotsToday, int collectedWords}) stats) {
    return _TodayModuleTile(
      label: Strings.photoChat,
      subtitle: '拍下物品，聊几句英语',
      progressLabel: '今日 ${stats.shotsToday} 张 · 收藏 ${stats.collectedWords}',
      progress: 0,
      showBar: false,
      cta: '去拍照 ›',
      onTap: () => context.push('/ai-tutor/photo'),
      cover: const _TodayModuleCoverPlaceholder(
        icon: Icons.photo_camera_rounded,
        tint: Color(0xFF007C73),
      ),
    );
  }

  Widget _buildVocabModuleTile({
    required TodayStudyPlan plan,
    required SyllabusBook? book,
    required int due,
  }) {
    final String subtitle = book == null
        ? '先选一本词书再开始'
        : '${book.title} · 新词 ${plan.vocabDone}/${plan.vocabCount} · 复习 $due';
    final double progress =
        plan.vocabCount <= 0 ? 0 : plan.vocabProgress.clamp(0.0, 1.0);
    final String progressLabel = plan.vocabCount <= 0
        ? '今日跳过'
        : '配额 ${(progress * 100).round()}%';
    return _TodayModuleTile(
      label: '背单词',
      subtitle: subtitle,
      progressLabel: progressLabel,
      progress: progress,
      showBar: plan.vocabCount > 0,
      cta: book == null ? '去选词书 ›' : '去背词 ›',
      onTap: () {
        final JourneyTask task = _vocabPursuit()!;
        unawaited(context.push(task.route));
      },
      cover: book == null
          ? const _TodayModuleCoverPlaceholder(
              icon: Icons.auto_stories_rounded,
              tint: Color(0xFF5640A0),
            )
          : ColoredBox(
              color: const Color(0xFF2A2140),
              child: Center(
                child: WordBookCover(
                  title: book.title,
                  coverUrl: book.coverUrl,
                  width: 72,
                  height: 112,
                  badge: book.kind.labelCn,
                ),
              ),
            ),
    );
  }

  Future<void> _addMoreVocab(TodayJourneyStore store) async {
    final int? n = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: AppDesignTokens.appWhite,
      showDragHandle: true,
      builder: (BuildContext sheetContext) {
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '再背几个？',
                  style: TextStyle(
                    color: AppDesignTokens.textPrimary,
                    fontWeight: FontWeight.w800,
                    fontSize: 18,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '今日额度加完后可继续新学，不影响明天的基础配额。',
                  style: TextStyle(
                    color: AppDesignTokens.textSecondary,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    for (final int n in const <int>[5, 10, 15, 20, 30])
                      ActionChip(
                        label: Text('+$n'),
                        onPressed: () => Navigator.pop(sheetContext, n),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
    if (n == null || !mounted) return;
    final int effective = await store.addVocabBonus(n);
    await ref.read(wordReviewSettingsProvider.notifier).setDailyNewLimit(
          effective.clamp(0, 150),
        );
    if (mounted) setState(() {});
  }
}

String? _bvidFromWatchUrl(String raw) {
  final String url = raw.trim();
  if (url.isEmpty) return null;
  final RegExpMatch? m = RegExp(
    r'(BV[\w]+)',
    caseSensitive: false,
  ).firstMatch(url);
  return m?.group(1);
}

({LibraryCourseData? course, LibraryEpisodeItem? episode})
    _resolveJourneyVideo(WidgetRef ref, JourneyActivity item) {
  final Uri uri = Uri.tryParse(item.route) ?? Uri();
  final String? courseId = uri.queryParameters['courseId'];
  final String? watchUrl = uri.queryParameters['watchUrl'];
  final String? bvid = watchUrl == null ? null : _bvidFromWatchUrl(watchUrl);
  String? episodeId = uri.pathSegments.isNotEmpty &&
          uri.pathSegments.first == 'episodes'
      ? uri.pathSegments.lastOrNull
      : null;
  episodeId ??= uri.queryParameters['episodeId'];

  bool episodeMatches(LibraryEpisodeItem e) {
    if (episodeId != null && e.id == episodeId) return true;
    if (bvid == null || bvid.isEmpty) return false;
    final String hay =
        '${e.sourceUrl ?? ''} ${e.videoAsset ?? ''} ${e.id}'.toLowerCase();
    return hay.contains(bvid.toLowerCase());
  }

  bool courseMatches(LibraryCourseData c) {
    if (courseId != null && c.id == courseId) return true;
    if (c.episodes.any(episodeMatches)) return true;
    if (bvid != null && bvid.isNotEmpty) {
      final String hay =
          '${c.id} ${c.sourceLabel} ${c.coverImage}'.toLowerCase();
      if (hay.contains(bvid.toLowerCase())) return true;
    }
    if (watchUrl != null && watchUrl.isNotEmpty) {
      for (final LibraryEpisodeItem e in c.episodes) {
        final String hay = '${e.sourceUrl ?? ''} ${e.videoAsset ?? ''}';
        if (hay.contains(watchUrl)) return true;
      }
    }
    return false;
  }

  // Only rebuild when the matched course cover / episode identity changes —
  // full catalog progress ticks must not invalidate the home video strip.
  ref.watch(
    libraryCatalogProvider.select((Iterable<LibraryCourseData> catalog) {
      final LibraryCourseData? hit = catalog.where(courseMatches).firstOrNull;
      if (hit == null) return null;
      final LibraryEpisodeItem? ep =
          hit.episodes.where(episodeMatches).firstOrNull ??
              (hit.episodes.isEmpty ? null : hit.episodes.first);
      return (
        hit.id,
        hit.coverImage,
        ep?.id,
        ep?.coverImage,
      );
    }),
  );

  final Iterable<LibraryCourseData> catalog = ref.read(libraryCatalogProvider);
  final LibraryCourseData? course = catalog.where(courseMatches).firstOrNull;
  LibraryEpisodeItem? episode;
  if (course != null) {
    episode = course.episodes.where(episodeMatches).firstOrNull;
    episode ??= course.episodes.isEmpty ? null : course.episodes.first;
  }
  return (course: course, episode: episode);
}

class _TodayLearningHubGrid extends StatelessWidget {
  const _TodayLearningHubGrid({
    required this.videoTile,
    required this.readingTile,
    required this.photoTile,
    required this.vocabTile,
  });

  final Widget videoTile;
  final Widget readingTile;
  final Widget photoTile;
  final Widget vocabTile;

  @override
  Widget build(BuildContext context) {
    // Tiles already use AspectRatio — avoid IntrinsicHeight (2× layout cost
    // on every parent rebuild during home scroll).
    return Column(
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(child: videoTile),
            const SizedBox(width: 12),
            Expanded(child: readingTile),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: <Widget>[
            Expanded(child: photoTile),
            const SizedBox(width: 12),
            Expanded(child: vocabTile),
          ],
        ),
      ],
    );
  }
}

class _TodayModuleTile extends StatelessWidget {
  const _TodayModuleTile({
    required this.label,
    required this.subtitle,
    required this.progressLabel,
    required this.progress,
    required this.cta,
    required this.onTap,
    required this.cover,
    this.showBar = true,
    this.showRing = false,
  });

  final String label;
  final String subtitle;
  final String progressLabel;
  final double progress;
  final String cta;
  final VoidCallback onTap;
  final Widget cover;
  final bool showBar;
  final bool showRing;

  @override
  Widget build(BuildContext context) {
    final BorderRadius radius = BorderRadius.circular(16);
    return Material(
      color: Colors.transparent,
      borderRadius: radius,
      child: InkWell(
        borderRadius: radius,
        onTap: onTap,
        child: ClipRRect(
          borderRadius: radius,
          child: AspectRatio(
            aspectRatio: 0.82,
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                cover,
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: <Color>[
                        Color(0x33000000),
                        Color(0x00000000),
                        Color(0xCC000000),
                      ],
                      stops: <double>[0, 0.42, 1],
                    ),
                  ),
                ),
                Positioned(
                  left: 10,
                  top: 10,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.25),
                      ),
                    ),
                    child: Text(
                      label,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
                if (showRing)
                  Positioned(
                    right: 10,
                    top: 10,
                    child: SizedBox(
                      width: 28,
                      height: 28,
                      child: CircularProgressIndicator(
                        value: progress.clamp(0.0, 1.0),
                        strokeWidth: 3,
                        strokeCap: StrokeCap.round,
                        color: AppDesignTokens.navAccent,
                        backgroundColor: Colors.white.withValues(alpha: 0.25),
                      ),
                    ),
                  ),
                Positioned(
                  left: 10,
                  right: 10,
                  bottom: 10,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                          height: 1.2,
                          shadows: <Shadow>[
                            Shadow(blurRadius: 8, color: Colors.black54),
                          ],
                        ),
                      ),
                      if (progressLabel.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 4),
                        Text(
                          progressLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.9),
                            fontWeight: FontWeight.w700,
                            fontSize: 11,
                          ),
                        ),
                      ],
                      if (showBar) ...<Widget>[
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            value: progress.clamp(0.0, 1.0),
                            minHeight: 5,
                            color: AppDesignTokens.navAccent,
                            backgroundColor:
                                Colors.white.withValues(alpha: 0.22),
                          ),
                        ),
                      ],
                      const SizedBox(height: 6),
                      Text(
                        cta,
                        style: TextStyle(
                          color: AppDesignTokens.navAccent,
                          fontWeight: FontWeight.w800,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TodayModuleCoverPlaceholder extends StatelessWidget {
  const _TodayModuleCoverPlaceholder({
    required this.icon,
    required this.tint,
  });

  final IconData icon;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: tint.withValues(alpha: 0.35),
      child: Center(
        child: Icon(icon, color: Colors.white.withValues(alpha: 0.9), size: 34),
      ),
    );
  }
}

class _JourneyVideoCover extends ConsumerStatefulWidget {
  const _JourneyVideoCover({
    required this.course,
    required this.episode,
    required this.route,
    required this.borderRadius,
  });

  final LibraryCourseData? course;
  final LibraryEpisodeItem? episode;
  final String route;
  final BorderRadius borderRadius;

  @override
  ConsumerState<_JourneyVideoCover> createState() => _JourneyVideoCoverState();
}

class _JourneyVideoCoverState extends ConsumerState<_JourneyVideoCover> {
  String? _fetched;
  String? _fetchKey;

  @override
  void initState() {
    super.initState();
    unawaited(_ensure());
  }

  @override
  void didUpdateWidget(covariant _JourneyVideoCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.route != widget.route ||
        oldWidget.course?.id != widget.course?.id ||
        oldWidget.episode?.id != widget.episode?.id) {
      unawaited(_ensure());
    }
  }

  String? _routeCoverHint() {
    final Uri uri = Uri.tryParse(widget.route) ?? Uri();
    final String fromQuery = (uri.queryParameters['coverUrl'] ?? '').trim();
    if (fromQuery.isNotEmpty) return fromQuery;
    final String watchUrl = (uri.queryParameters['watchUrl'] ?? '').trim();
    if (watchUrl.isEmpty) return null;
    final String? bvid = _bvidFromWatchUrl(watchUrl);
    final List<AcquireDailyFeedItemDto> feed = ref.read(dailyFeedProvider);
    for (final AcquireDailyFeedItemDto item in feed) {
      final String cover = (item.coverUrl ?? '').trim();
      if (cover.isEmpty) continue;
      if (item.watchUrl.trim() == watchUrl) return cover;
      if (bvid != null &&
          bvid.isNotEmpty &&
          (item.bvid.toLowerCase() == bvid.toLowerCase() ||
              item.watchUrl.toLowerCase().contains(bvid.toLowerCase()))) {
        return cover;
      }
    }
    return null;
  }

  Future<void> _ensure() async {
    if (widget.course != null) {
      final String existing = displayCoverForCourse(
        course: widget.course!,
        episode: widget.episode,
      );
      if (isDisplayableCover(existing)) return;
    }
    final Uri uri = Uri.tryParse(widget.route) ?? Uri();
    final String watchUrl = (uri.queryParameters['watchUrl'] ?? '').trim();
    final String? hint = _routeCoverHint();
    if (hint != null && hint.isNotEmpty) {
      if (_fetched != hint) {
        setState(() => _fetched = hint);
      }
    }
    final String resolveKey = watchUrl.isNotEmpty
        ? watchUrl
        : (widget.course?.id ?? widget.route);
    if (resolveKey.isEmpty) return;
    if (_fetchKey == resolveKey &&
        _fetched != null &&
        isDisplayableCover(_fetched!)) {
      return;
    }
    _fetchKey = resolveKey;
    final String source = watchUrl.isNotEmpty
        ? watchUrl
        : (widget.course?.id ?? '');
    if (source.isEmpty) return;
    try {
      final String cookie =
          ref.read(learningSettingsProvider).resolvedBilibiliCookieHeader;
      final String? cover = await BilibiliImportService.withCookie(cookie)
          .resolveCoverImage(source);
      if (!mounted || cover == null || cover.isEmpty) return;
      setState(() => _fetched = cover);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final String? live = _fetched ?? _routeCoverHint();
    if (widget.course != null) {
      final String catalog = displayCoverForCourse(
        course: widget.course!,
        episode: widget.episode,
      );
      if (isDisplayableCover(catalog) || live == null || live.isEmpty) {
        return EnsuringCoursePoster(
          course: widget.course!,
          episode: widget.episode,
          borderRadius: widget.borderRadius,
        );
      }
    }
    if (live != null && live.isNotEmpty) {
      return CoverImage(
        path: live,
        fit: BoxFit.cover,
        // Home strip is ~148px tall; cap decode to avoid full CDN bitmaps
        // thrashing the image cache after a few scroll passes.
        cacheExtent: 320,
        errorBuilder: (_, __, ___) => _placeholder(),
      );
    }
    return _placeholder();
  }

  Widget _placeholder() {
    return ColoredBox(
      color: AppDesignTokens.appWhite,
      child: Center(
        child: Icon(
          Icons.play_circle_fill_rounded,
          color: AppDesignTokens.navAccent,
          size: 36,
        ),
      ),
    );
  }
}

class _JourneyNextStepPanel extends StatelessWidget {
  const _JourneyNextStepPanel({
    required this.stepLabel,
    required this.detail,
  });

  final String stepLabel;
  final String detail;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: AppDesignTokens.selectedSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppDesignTokens.brandGreen.withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '下一步 · $stepLabel',
            style: TextStyle(
              color: AppDesignTokens.textPrimary,
              fontWeight: FontWeight.w800,
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            detail,
            style: TextStyle(
              color: AppDesignTokens.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _TodayQuotaSheet extends StatefulWidget {
  const _TodayQuotaSheet({
    required this.videoMinutes,
    required this.vocabCount,
    required this.readingWords,
    required this.readingMinutes,
  });

  final int videoMinutes;
  final int vocabCount;
  final int readingWords;
  final int readingMinutes;

  @override
  State<_TodayQuotaSheet> createState() => _TodayQuotaSheetState();
}

class _TodayQuotaSheetState extends State<_TodayQuotaSheet> {
  late int _video = widget.videoMinutes;
  late int _vocab = widget.vocabCount;
  late int _reading = widget.readingWords;
  late int _readingMinutes = widget.readingMinutes;

  Widget _chipRow({
    required String label,
    required List<int> presets,
    required int value,
    required String unit,
    required ValueChanged<int> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          style: TextStyle(
            color: AppDesignTokens.textPrimary,
            fontWeight: FontWeight.w700,
            fontSize: 14,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            ChoiceChip(
              label: const Text('跳过'),
              selected: value == 0,
              onSelected: (_) => onChanged(0),
            ),
            for (final int preset in presets)
              ChoiceChip(
                label: Text('$preset$unit'),
                selected: value == preset,
                onSelected: (_) => onChanged(preset),
              ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool canSave =
        _video > 0 || _vocab > 0 || _reading > 0 || _readingMinutes > 0;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              '今天学多少？',
              style: TextStyle(
                color: AppDesignTokens.textPrimary,
                fontWeight: FontWeight.w800,
                fontSize: 20,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '视频和阅读达到各自的时长目标后，会弹出当天的达标奖励。',
              style: TextStyle(
                color: AppDesignTokens.textSecondary,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 16),
            _chipRow(
              label: '视频时长',
              presets: const <int>[10, 15, 20, 30],
              value: _video,
              unit: ' 分钟',
              onChanged: (int v) => setState(() => _video = v),
            ),
            const SizedBox(height: 14),
            _chipRow(
              label: '今天背几个单词',
              presets: const <int>[5, 10, 15, 20, 30, 50],
              value: _vocab,
              unit: ' 个',
              onChanged: (int v) => setState(() => _vocab = v),
            ),
            const SizedBox(height: 14),
            _chipRow(
              label: '阅读词数',
              presets: const <int>[300, 500, 800],
              value: _reading,
              unit: ' 词',
              onChanged: (int v) => setState(() => _reading = v),
            ),
            const SizedBox(height: 14),
            _chipRow(
              label: '阅读时长',
              presets: const <int>[5, 10, 15, 20, 30],
              value: _readingMinutes,
              unit: ' 分钟',
              onChanged: (int v) => setState(() => _readingMinutes = v),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: !canSave
                    ? null
                    : () => Navigator.pop(context, (
                        videoMinutes: _video,
                        vocabCount: _vocab,
                        readingWords: _reading,
                        readingMinutes: _readingMinutes,
                      )),
                style: FilledButton.styleFrom(
                  backgroundColor: AppDesignTokens.navAccent,
                  foregroundColor: AppDesignTokens.onAccent,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                child: const Text(
                  '保存配额',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RefreshBatchSheet extends StatelessWidget {
  const _RefreshBatchSheet({
    required this.candidates,
    required this.onFeedback,
  });

  final List<ScoredLearnCandidate> candidates;
  final Future<void> Function(ScoredLearnCandidate, LearnFeedback) onFeedback;

  @override
  Widget build(BuildContext context) {
    final List<ScoredLearnCandidate> videos = candidates
        .where((ScoredLearnCandidate c) => c.candidate.module == LearnModule.video)
        .take(5)
        .toList();
    final List<ScoredLearnCandidate> readings = candidates
        .where(
          (ScoredLearnCandidate c) => c.candidate.module == LearnModule.reading,
        )
        .take(5)
        .toList();
    final List<ScoredLearnCandidate> vocabs = candidates
        .where((ScoredLearnCandidate c) => c.candidate.module == LearnModule.vocab)
        .take(2)
        .toList();

    Widget section(String title, List<ScoredLearnCandidate> items) {
      if (items.isEmpty) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: Text(
              title,
              style: TextStyle(
                color: AppDesignTokens.textPrimary,
                fontWeight: FontWeight.w800,
                fontSize: 14,
              ),
            ),
          ),
          for (final ScoredLearnCandidate item in items)
            ListTile(
              title: Text(
                item.candidate.title,
                style: TextStyle(color: AppDesignTokens.textPrimary),
              ),
              subtitle: Text(
                item.reason,
                style: TextStyle(color: AppDesignTokens.textSecondary),
              ),
              trailing: IconButton(
                icon: Icon(
                  Icons.swap_horiz,
                  color: AppDesignTokens.textSecondary,
                ),
                onPressed: () async {
                  await onFeedback(item, LearnFeedback.swap);
                },
              ),
              onLongPress: () async {
                await onFeedback(item, LearnFeedback.notInterested);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('七天内不再默认推荐这条')),
                  );
                }
              },
              onTap: () => Navigator.pop(context, item),
            ),
        ],
      );
    }

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .78,
        ),
        child: ListView(
          shrinkWrap: true,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                '刷一批',
                style: TextStyle(
                  color: AppDesignTokens.textPrimary,
                  fontWeight: FontWeight.w800,
                  fontSize: 20,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                '按当前水平与兴趣推荐。点选一条开始；长按可「不感兴趣」。',
                style: TextStyle(
                  color: AppDesignTokens.textSecondary,
                  fontSize: 13,
                ),
              ),
            ),
            section('视频 · 最多 5 条', videos),
            section('阅读', readings),
            section('背单词', vocabs),
            if (videos.isEmpty && readings.isEmpty && vocabs.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  '暂时没有匹配的推荐，去书库或视频库逛逛吧。',
                  style: TextStyle(color: AppDesignTokens.textSecondary),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

