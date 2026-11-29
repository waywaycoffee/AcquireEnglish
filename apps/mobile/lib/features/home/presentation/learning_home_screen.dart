import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../authentication/presentation/auth_session.dart';
import '../../daily_path/presentation/today_path_card.dart';
import '../../daily_review/domain/daily_review.dart';
import '../../daily_review/domain/daily_review.dart';
import '../../daily_review/presentation/daily_review_provider.dart';
import '../../digital_human/presentation/digital_human_picker.dart';
import '../../drama/data/drama_cover_cache.dart';
import '../../exam/domain/exam_profile.dart';
import '../../import_course/data/bilibili_cover_refresh.dart';
import '../../learner_model/domain/learner_skill_profile.dart';
import '../../learner_model/presentation/learner_skill_profile_provider.dart';
import '../../library/presentation/library_catalog_provider.dart';
import '../../library/presentation/library_mock_data.dart';
import '../../membership/presentation/welcome_pro_claim_host.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../onboarding/presentation/auth_guide_keys.dart';
import '../../onboarding/presentation/feature_tour_keys.dart';
import '../../onboarding/presentation/feature_tour_provider.dart';
import '../../onboarding/presentation/onboarding_provider.dart'; // readOnboardingCompletedSync
import '../../onboarding/data/feature_tour_prefs.dart';
import '../../player/presentation/learning_resume_provider.dart';
import '../../reading/data/reading_iplus1.dart';
import '../../reading/domain/reading_doc.dart';
import '../../reading/presentation/reading_iplus1_provider.dart';
import '../../reading/presentation/reading_library_provider.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/shell_top_chrome.dart';
import '../../../router/app_router.dart';
import '../../sync/data/acquire_api_client.dart';
import '../../sync/presentation/cloud_catalog_sync.dart';
import '../../sync/presentation/daily_feed_provider.dart';
import '../../words/presentation/estimated_vocabulary_provider.dart';
import '../../words/presentation/vocabulary_placement_provider.dart';
import 'home_inpage_tabs.dart';
import 'learning_dashboard_provider.dart';
import 'widgets/today_activity_card.dart';
import 'pad_home_screen.dart' show DailyRecommendSection, RecentCourses;
import 'product_feedback_sheet.dart';
import 'widgets/continue_learning_poster.dart';
import 'widgets/learning_activity_stats_card.dart';
import 'widgets/level_vocab_book_modules.dart';

class LearningHomeScreen extends StatefulWidget {
  const LearningHomeScreen({
    super.key,
    this.tab = HomeInpageTab.study,
    this.focusVocab = false,
  });

  /// Left-rail column: 学习 / 推荐 / 配置.
  final HomeInpageTab tab;

  /// When true (legacy `/home?focus=vocab`), open 配置 (词书 / 水平).
  final bool focusVocab;

  @override
  State<LearningHomeScreen> createState() => _LearningHomeGateState();
}

/// Keeps the first frame after 内测须知 off the catalog / review / word-book
/// decode. The shell is already in the tree under the notice, so dismiss only
/// removes the overlay; the heavy home mounts on the following frame.
class _LearningHomeGateState extends State<LearningHomeScreen> {
  late bool _deferHeavy;

  /// 推荐 / 配置 are separate rail pages. Paint the shell first so the tap
  /// is not stuck behind the dashboard's provider reads.
  bool _holdFirstFrame = false;

  @override
  void initState() {
    super.initState();
    _deferHeavy =
        readSessionSplashDone() && !sessionBetaNoticeDismissed.value;
    _holdFirstFrame = !_deferHeavy &&
        (widget.focusVocab || widget.tab != HomeInpageTab.study);
    if (_deferHeavy) {
      sessionBetaNoticeDismissed.addListener(_revealAfterNotice);
    } else if (_holdFirstFrame) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() => _holdFirstFrame = false);
      });
    }
  }

  void _revealAfterNotice() {
    if (!sessionBetaNoticeDismissed.value) return;
    sessionBetaNoticeDismissed.removeListener(_revealAfterNotice);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _deferHeavy = false);
    });
  }

  @override
  void dispose() {
    sessionBetaNoticeDismissed.removeListener(_revealAfterNotice);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_deferHeavy || _holdFirstFrame) {
      final HomeInpageTab tab = widget.focusVocab
          ? HomeInpageTab.settings
          : widget.tab;
      final String title = switch (tab) {
        HomeInpageTab.study => '今日学习',
        HomeInpageTab.recommend => '推荐',
        HomeInpageTab.settings => '配置',
      };
      final AppNavDestination destination = switch (tab) {
        HomeInpageTab.study => AppNavDestination.home,
        HomeInpageTab.recommend => AppNavDestination.homeRecommend,
        HomeInpageTab.settings => AppNavDestination.homeConfig,
      };
      return _StartupHomeShell(title: title, destination: destination);
    }
    return _LearningHomeLoaded(
      tab: widget.tab,
      focusVocab: widget.focusVocab,
    );
  }
}

class _StartupHomeShell extends StatelessWidget {
  const _StartupHomeShell({required this.title, required this.destination});

  final String title;
  final AppNavDestination destination;

  @override
  Widget build(BuildContext context) {
    return PadScaffold(
      currentDestination: destination,
      showContinueLearning: false,
      body: ColoredBox(
        color: AppDesignTokens.softWhite,
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const ShellTopChrome(searchHint: '搜索视频', filesLabeled: true),
                Text(
                  'ACQUIRE ENGLISH',
                  style: TextStyle(
                    color: AppDesignTokens.textSecondary,
                    fontSize: 11,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  title,
                  style: TextStyle(
                    color: AppDesignTokens.textPrimary,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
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

class _LearningHomeLoaded extends ConsumerStatefulWidget {
  const _LearningHomeLoaded({
    this.tab = HomeInpageTab.study,
    this.focusVocab = false,
  });

  final HomeInpageTab tab;
  final bool focusVocab;

  @override
  ConsumerState<_LearningHomeLoaded> createState() =>
      _LearningHomeScreenState();
}

class _LearningHomeScreenState extends ConsumerState<_LearningHomeLoaded> {
  final GlobalKey _vocabKey = GlobalKey();
  final ScrollController _scrollController = ScrollController();

  HomeInpageTab get _homeTab =>
      widget.focusVocab ? HomeInpageTab.settings : widget.tab;

  AppNavDestination get _railDestination => switch (_homeTab) {
        HomeInpageTab.study => AppNavDestination.home,
        HomeInpageTab.recommend => AppNavDestination.homeRecommend,
        HomeInpageTab.settings => AppNavDestination.homeConfig,
      };

  @override
  void initState() {
    super.initState();
    // Disk scan and dialogs wait until after the first home frame so they
    // cannot sit on the same turn as the notice dismiss.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      primeDramaCoverCacheSyncFromPersisted();
      unawaited(primeDramaCoverCacheFromDisk());
      if (_homeTab == HomeInpageTab.settings && widget.focusVocab) {
        _scrollToVocab();
      }
      unawaited(_pollFingerprintNotifications());
      _maybeStartFeatureTour();
      unawaited(_maybeRemindVocabularyPlacement());
    });
  }

  void _maybeStartFeatureTour() {
    if (!mounted) return;
    final AuthSessionState auth = ref.read(authSessionProvider);
    if (!auth.isLoggedIn) return;
    if (!readOnboardingCompletedSync()) return;
    if (readHomeFeatureTourSeen()) return;
    ref.read(featureTourProvider.notifier).start();
  }

  Future<void> _maybeRemindVocabularyPlacement() async {
    if (!mounted) return;
    final AuthSessionState auth = ref.read(authSessionProvider);
    if (!auth.isLoggedIn) return;
    final bool hasPlacement = hasCompletedVocabularyPlacement(
      ref.read(vocabularyPlacementProvider),
    );
    if (!consumeVocabularyPlacementReminder(hasPlacement: hasPlacement)) {
      return;
    }
    final bool? go = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        backgroundColor: AppDesignTokens.appWhite,
        title: Text(
          '还没测词汇量',
          style: TextStyle(color: AppDesignTokens.textPrimary),
        ),
        content: Text(
          '测完后今日学习的难度会更准。可以现在测，也可以稍后。',
          style: TextStyle(color: AppDesignTokens.textSecondary),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('稍后'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('去测试'),
          ),
        ],
      ),
    );
    if (!mounted || go != true) return;
    await context.push('${SGRoute.vocabularyPlacement.route}?firstOpen=1');
  }

  Future<void> _pollFingerprintNotifications() async {
    final AuthSessionState auth = ref.read(authSessionProvider);
    if (!auth.isLoggedIn || !mounted) return;
    final List<Map<String, dynamic>> items =
        await ref.read(acquireApiClientProvider).listFingerprintNotifications();
    if (!mounted || items.isEmpty) return;
    final List<String> ids = <String>[
      for (final Map<String, dynamic> item in items)
        if ('${item['upload_task_id'] ?? ''}'.isNotEmpty)
          '${item['upload_task_id']}',
    ];
    final String title = items.length == 1
        ? '${items.first['message'] ?? '云端解析完成'}'
        : '有 ${items.length} 个教材解析已完成';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(title),
        duration: const Duration(seconds: 5),
        action: SnackBarAction(
          label: '查看',
          onPressed: () => context.push('/material-courses'),
        ),
      ),
    );
    await ref.read(acquireApiClientProvider).ackFingerprintNotifications(
          uploadTaskIds: ids,
        );
  }

  @override
  void didUpdateWidget(covariant _LearningHomeLoaded oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focusVocab && !oldWidget.focusVocab) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToVocab());
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToVocab() {
    final BuildContext? target = _vocabKey.currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
      alignment: 0.08,
    );
  }

  @override
  Widget build(BuildContext context) {
    // Kick sync without rebuilding the whole home when futures settle.
    ref.listen(cloudCatalogSyncProvider, (_, __) {});
    ref.listen(bilibiliCoverRefreshProvider, (_, __) {});
    // Catalog progress writes must not rebuild the whole home. Watch the
    // episode id and the recent-course id order, then read the objects.
    final String? resumeEpisodeId = ref.watch(
      continueLearningTargetProvider.select(
        (ContinueLearningTarget? target) => target?.episode.id,
      ),
    );
    final ContinueLearningTarget? video = resumeEpisodeId == null
        ? null
        : ref.read(continueLearningTargetProvider);
    final String recentCourseIds = ref.watch(
      recentLearningCoursesProvider.select(
        (List<LibraryCourseData> courses) =>
            courses.take(8).map((LibraryCourseData c) => c.id).join(','),
      ),
    );
    final List<LibraryCourseData> recentCourses = () {
      final List<LibraryCourseData> studied = ref
          .read(recentLearningCoursesProvider)
          .where(
            (LibraryCourseData course) =>
                course.lastStudiedAtMs != null || course.progressPercent > 0,
          )
          .toList(growable: true);
      // Always surface the resume target even if lastStudiedAtMs wasn't written.
      if (video != null &&
          !studied.any((LibraryCourseData c) => c.id == video.course.id)) {
        studied.insert(0, video.course);
      }
      return studied.take(8).toList(growable: false);
    }();
    final AcquirePreferencesDto prefs = ref.watch(learningPreferencesProvider);
    final int? vocabulary = ref.watch(estimatedVocabularyProvider);
    final PlacementRow placement = ref.watch(vocabularyPlacementProvider);
    final int? placementEstimate = placement['estimate'] as int?;
    final LearnerSkillProfile skillProfile = ref.watch(
      learnerSkillProfileProvider,
    );
    final SkillEstimate vocabSkill = skillProfile.estimate(LearnerSkill.vocab);
    final String prefsLevel = prefs.level.trim();
    final bool hasPlacement = hasCompletedVocabularyPlacement(placement);
    final String levelLabel = () {
      if (!hasPlacement) {
        return '还没测词汇量 · 点这里去测';
      }
      final String band = vocabSkill.label;
      if (vocabulary != null) {
        return '$band · 词 ≈ $vocabulary';
      }
      if (prefsLevel.isNotEmpty) {
        return '$band · 先验 $prefsLevel';
      }
      return '$band · 去成长页抽测';
    }();
    final readingLibrary = ref.watch(readingLibraryProvider);
    final ({
      int words,
      int phrases,
      int sentences,
      int streak,
      int todayMin,
      int totalDays,
      int totalMin,
    }) activityBits = ref.watch(
      learningActivityProvider.select(
        (LearningActivityState activity) => (
          words: activity.today.savedWordCount,
          phrases: activity.today.savedPhraseCount,
          sentences: activity.today.savedSentenceCount,
          streak: activity.streakDays,
          todayMin: activity.todayStudyMinutes,
          totalDays: activity.totalStudyDays,
          totalMin: activity.totalStudyMinutes,
        ),
      ),
    );
    final DailyReviewState reviewState = ref.watch(dailyReviewProvider);
    final AsyncValue<List<ReadingIPlus1Match>> iPlus1Async =
        ref.watch(readingIPlus1MatchesProvider);
    final int wordsToday = activityBits.words;
    final int phrasesToday = activityBits.phrases;
    final int sentencesToday = activityBits.sentences;
    final int dailyNewLimit = reviewState.dailyNewLimit;
    final List<ReadingDoc> articles = () {
      final List<ReadingDoc> ranked = iPlus1Async.maybeWhen(
        data: (List<ReadingIPlus1Match> matches) => matches
            .map((ReadingIPlus1Match m) => m.doc)
            .take(3)
            .toList(growable: false),
        orElse: () => const <ReadingDoc>[],
      );
      if (ranked.isNotEmpty) return ranked;
      // Fallback while lexicon loads: keep a short builtin slice.
      return readingLibrary.builtin.take(3).toList(growable: false);
    }();
    final Color bg = AppDesignTokens.softWhite;
    final Color surface = AppDesignTokens.appWhite;
    final Color ink = AppDesignTokens.textPrimary;
    final Color muted = AppDesignTokens.textSecondary;
    final Color accent = AppDesignTokens.navAccent;

    Widget section(Widget child, {Color? color}) => Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: color ?? surface,
        borderRadius: BorderRadius.circular(20),
      ),
      child: child,
    );
    Widget text(String value, double size, {bool bold = false, Color? color}) =>
        Text(
          value,
          style: TextStyle(
            fontSize: size,
            fontWeight: bold ? FontWeight.w700 : FontWeight.normal,
            color: color ?? ink,
          ),
        );
    final List<(String, String, IconData, String)> modules =
        <(String, String, IconData, String)>[
          ('国际音标', 'BBC跟读 + 基础练习', Icons.graphic_eq, '/courses/british-ipa'),
          ('美式音标', '慢速跟读 · 20 音', Icons.record_voice_over_outlined, '/courses/american-ipa'),
          ('自然拼读', 'Nessy跟读 + 基础练习', Icons.spellcheck, '/courses/phonics'),
          ('应用语块', '整句学，直接用', Icons.chat_bubble_outline, '/learn/chunks'),
          ('场景对话', '在情境里开口', Icons.forum_outlined, '/learn/dialogue'),
          (
            '核心口语9000句',
            '151 情景课 · 跟读练习',
            Icons.school_outlined,
            '/courses/oral-core-9000',
          ),
        ];


    final String pageTitle = switch (_homeTab) {
      HomeInpageTab.study => '今日学习',
      HomeInpageTab.recommend => '推荐',
      HomeInpageTab.settings => '配置',
    };
    final String pageSubtitle = switch (_homeTab) {
      HomeInpageTab.study => '词书、阅读与复习 — 按你的节奏推进',
      HomeInpageTab.recommend => '按水平推荐的视频、读物与课程',
      HomeInpageTab.settings => '目标、词书、水平与数字人',
    };

    return WelcomeProClaimHost(
      child: PadScaffold(
        currentDestination: _railDestination,
        showContinueLearning: false,
        body: ColoredBox(
          color: bg,
          child: SafeArea(
            bottom: false,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: Column(
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          const ShellTopChrome(searchHint: '搜索视频', filesLabeled: true),
                          const SizedBox(height: 2),
                          Text(
                            'ACQUIRE ENGLISH',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.65,
                              color: AppDesignTokens.brandTeal,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      pageTitle,
                                      style: TextStyle(
                                        fontSize: 28,
                                        fontWeight: FontWeight.w900,
                                        color: ink,
                                        height: 1.1,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      pageSubtitle,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        height: 1.35,
                                        color: muted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Column(
                                children: <Widget>[
                                  IconButton(
                                    tooltip: '优化建议',
                                    onPressed: () =>
                                        showProductFeedbackSheet(context, ref),
                                    icon: Icon(
                                      Icons.lightbulb_outline,
                                      color: accent,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: '我的',
                                    onPressed: () => context.go('/settings'),
                                    icon: Icon(
                                      Icons.person_outline,
                                      color: accent,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: ListView(
                        controller: _scrollController,
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
                        children: switch (_homeTab) {
                          HomeInpageTab.study => <Widget>[
                              Row(
                                children: <Widget>[
                                  text('学习清单', 16, bold: true),
                                  const Spacer(),
                                  InkWell(
                                    onTap: () => unawaited(
                                      showTodayLearningOrderEditor(
                                        context,
                                        ref,
                                      ),
                                    ),
                                    child: text(
                                      '调整顺序',
                                      12,
                                      color: accent,
                                      bold: true,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              const TodayActivityCard(),
                              const SizedBox(height: 12),
                              section(
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    text('今日词书任务', 14, bold: true),
                                    const SizedBox(height: 8),
                                    Row(
                                      children: <Widget>[
                                        Expanded(
                                          child: text(
                                            '单词 $wordsToday',
                                            13,
                                            bold: true,
                                          ),
                                        ),
                                        Expanded(
                                          child: text(
                                            '短语 $phrasesToday',
                                            13,
                                            bold: true,
                                          ),
                                        ),
                                        Expanded(
                                          child: text(
                                            '句子 $sentencesToday',
                                            13,
                                            bold: true,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    text(
                                      dailyNewLimit > 0
                                          ? '今日新词额度 $dailyNewLimit · 左侧「配置」可换词书'
                                          : '按今日收藏统计 · 左侧「配置」可换词书',
                                      11,
                                      color: muted,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 12),
                              section(
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Row(
                                      children: <Widget>[
                                        text('今日阅读', 14, bold: true),
                                        const Spacer(),
                                        InkWell(
                                          onTap: () => context.push(
                                            '/reading?selectForStudy=1',
                                          ),
                                          child: text(
                                            '换一本',
                                            12,
                                            color: accent,
                                            bold: true,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    _HomeReadingCoversRow(
                                      docs: () {
                                        final List<ReadingDoc> covers =
                                            <ReadingDoc>[];
                                        if (readingLibrary.continueDoc !=
                                            null) {
                                          covers.add(
                                            readingLibrary.continueDoc!,
                                          );
                                        }
                                        for (final ReadingDoc d
                                            in readingLibrary.builtin) {
                                          if (covers.any(
                                            (ReadingDoc x) => x.id == d.id,
                                          )) {
                                            continue;
                                          }
                                          covers.add(d);
                                          if (covers.length >= 3) break;
                                        }
                                        return covers;
                                      }(),
                                      accent: accent,
                                      muted: muted,
                                      ink: ink,
                                      surface: surface,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 20),
                              KeyedSubtree(
                                key: _vocabKey,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    text('今日复习', 16, bold: true),
                                    const SizedBox(height: 4),
                                    text(
                                      '词汇复习计数 + 视频场景掌握度（复习模块稍后单独设计）',
                                      12,
                                      color: muted,
                                    ),
                                    const SizedBox(height: 8),
                                    const TodayPathCard(),
                                    const SizedBox(height: 8),
                                    section(
                                      text(
                                        '视频场景练习掌握度 · 占位结构已就绪',
                                        13,
                                        color: muted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 20),
                              Row(
                                children: <Widget>[
                                  Icon(
                                    Icons.local_fire_department_outlined,
                                    color: accent,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: text(
                                      '连续学习 ${activityBits.streak} 天',
                                      13,
                                    ),
                                  ),
                                  text(
                                    '今日 ${activityBits.todayMin} 分钟',
                                    12,
                                    color: muted,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 16),
                              text('最近看过', 16, bold: true),
                              const SizedBox(height: 10),
                              KeyedSubtree(
                                key: FeatureTourKeys.recentWatched,
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: <Widget>[
                                    if (readingLibrary.continueDoc != null) ...<Widget>[
                                      Card(
                                        child: ListTile(
                                          leading: Icon(
                                            Icons.menu_book_rounded,
                                            color: accent,
                                          ),
                                          title: Text(
                                            readingLibrary
                                                .continueDoc!.displayTitle,
                                          ),
                                          subtitle: const Text('继续阅读'),
                                          trailing:
                                              const Icon(Icons.chevron_right),
                                          onTap: () => context.push(
                                            '/reading/${Uri.encodeComponent(readingLibrary.continueDoc!.id)}',
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                    ],
                                    if (recentCourses.isEmpty &&
                                        readingLibrary.continueDoc == null)
                                      section(
                                        text(
                                          '还没有最近记录。看完视频或打开文章后会出现在这里。',
                                          13,
                                          color: muted,
                                        ),
                                      )
                                    else if (recentCourses.isNotEmpty)
                                      RecentCourses(
                                        key: ValueKey<String>(recentCourseIds),
                                        courses: recentCourses,
                                        onTap: (LibraryCourseData course) =>
                                            context.push(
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
                              const SizedBox(height: 16),
                              text('今日学习日志', 16, bold: true),
                              const SizedBox(height: 8),
                              const LearningActivityStatsCard(),
                              const SizedBox(height: 8),
                              section(
                                text(
                                  '累计学习 ${activityBits.totalDays} 天 · ${activityBits.totalMin} 分钟',
                                  14,
                                  bold: true,
                                ),
                              ),
                            ],
                          HomeInpageTab.recommend => <Widget>[
                              text('i+1 视频', 16, bold: true),
                              const SizedBox(height: 8),
                              text('按你的水平推荐', 12, color: muted),
                              const SizedBox(height: 10),
                              const DailyRecommendSection(limit: 6),
                              const SizedBox(height: 20),
                              text('i+1 书籍', 16, bold: true),
                              const SizedBox(height: 8),
                              if (articles.isEmpty)
                                ListTile(
                                  leading:
                                      const Icon(Icons.auto_stories_outlined),
                                  title: const Text('打开阅读书库'),
                                  onTap: () => context.push('/reading'),
                                ),
                              for (final ReadingDoc article in articles)
                                Card(
                                  child: ListTile(
                                    leading: const Icon(
                                      Icons.auto_stories_outlined,
                                    ),
                                    title: Text(article.displayTitle),
                                    subtitle: Text(
                                      () {
                                        final ReadingIPlus1Match? match =
                                            iPlus1Async.asData?.value
                                                .where(
                                                  (ReadingIPlus1Match m) =>
                                                      m.doc.id == article.id,
                                                )
                                                .firstOrNull;
                                        if (match == null) {
                                          return '${article.level} · ${article.wordCount} 词';
                                        }
                                        return '${match.band.labelCn} · ${match.rateLabel} · ${article.wordCount} 词';
                                      }(),
                                    ),
                                    trailing: const Icon(Icons.chevron_right),
                                    onTap: () => context.push(
                                      '/reading/${Uri.encodeComponent(article.id)}',
                                    ),
                                  ),
                                ),
                              const SizedBox(height: 20),
                              text('课程', 16, bold: true),
                              const SizedBox(height: 4),
                              text('原「技能模块」', 12, color: muted),
                              const SizedBox(height: 12),
                              LayoutBuilder(
                                builder:
                                    (BuildContext context, BoxConstraints c) =>
                                        Wrap(
                                  spacing: 12,
                                  runSpacing: 12,
                                  children: <Widget>[
                                    for (final (
                                          String,
                                          String,
                                          IconData,
                                          String
                                        ) m in modules)
                                      SizedBox(
                                        width: (c.maxWidth - 12) / 2,
                                        child: InkWell(
                                          onTap: () => context.push(m.$4),
                                          borderRadius:
                                              BorderRadius.circular(20),
                                          child: section(
                                            Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: <Widget>[
                                                Icon(m.$3, color: accent),
                                                const SizedBox(height: 10),
                                                text(m.$1, 15, bold: true),
                                                text(m.$2, 11, color: muted),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 14),
                              InkWell(
                                onTap: () => context.push('/peer-oral'),
                                child: section(
                                  Row(
                                    children: <Widget>[
                                      Icon(
                                        Icons.record_voice_over_outlined,
                                        size: 28,
                                        color: accent,
                                      ),
                                      const SizedBox(width: 14),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: <Widget>[
                                            text('真人口语', 16, bold: true),
                                            text(
                                              '话题房间 · 邀请 · AI改写',
                                              11,
                                              color: muted,
                                            ),
                                          ],
                                        ),
                                      ),
                                      Icon(Icons.chevron_right, color: accent),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          HomeInpageTab.settings => <Widget>[
                              text('学习目标', 16, bold: true),
                              const SizedBox(height: 8),
                              Material(
                                key: const Key('home-learning-goal'),
                                color: surface,
                                borderRadius: BorderRadius.circular(16),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(16),
                                  onTap: () => context.push('/learning-goal'),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 14,
                                    ),
                                    child: Row(
                                      children: <Widget>[
                                        Icon(
                                          Icons.flag_rounded,
                                          color: accent,
                                          size: 22,
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: <Widget>[
                                              text('考试 / 阶段目标', 15, bold: true),
                                              const SizedBox(height: 2),
                                              text(
                                                '用于选材难度，不会根据成绩自动改目标',
                                                12,
                                                color: muted,
                                              ),
                                            ],
                                          ),
                                        ),
                                        Icon(
                                          Icons.chevron_right,
                                          color: accent,
                                          size: 20,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 20),
                              text('设置词书', 16, bold: true),
                              const SizedBox(height: 8),
                              const LevelVocabBookModules(),
                              const SizedBox(height: 20),
                              text('水平测试', 16, bold: true),
                              const SizedBox(height: 8),
                              Material(
                                key: const Key('home-vocabulary-estimate'),
                                color: surface,
                                borderRadius: BorderRadius.circular(16),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 8,
                                  ),
                                  child: Row(
                                    children: <Widget>[
                                      Expanded(
                                        child: InkWell(
                                          borderRadius:
                                              BorderRadius.circular(12),
                                          onTap: () => context.push(
                                            hasPlacement
                                                ? SGRoute.growth.route
                                                : '${SGRoute.vocabularyPlacement.route}?firstOpen=1',
                                          ),
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(
                                              vertical: 4,
                                            ),
                                            child: Row(
                                              children: <Widget>[
                                                Icon(
                                                  Icons.insights_outlined,
                                                  color: accent,
                                                  size: 22,
                                                ),
                                                const SizedBox(width: 10),
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: <Widget>[
                                                      text(
                                                        '我的英语水平',
                                                        12,
                                                        color: muted,
                                                      ),
                                                      const SizedBox(height: 2),
                                                      text(
                                                        levelLabel,
                                                        15,
                                                        bold: true,
                                                      ),
                                                      if (hasPlacement &&
                                                          placementEstimate !=
                                                              null) ...<Widget>[
                                                        const SizedBox(
                                                          height: 2,
                                                        ),
                                                        text(
                                                          '词汇量测试约 $placementEstimate',
                                                          11,
                                                          color: muted,
                                                        ),
                                                      ],
                                                    ],
                                                  ),
                                                ),
                                                if (!hasPlacement) ...<Widget>[
                                                  text(
                                                    '去测试',
                                                    13,
                                                    color: accent,
                                                    bold: true,
                                                  ),
                                                  Icon(
                                                    Icons.chevron_right,
                                                    color: accent,
                                                    size: 20,
                                                  ),
                                                ],
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                      if (hasPlacement)
                                        TextButton(
                                          key: const Key(
                                            'home-vocabulary-retest',
                                          ),
                                          onPressed: () => context.push(
                                            '${SGRoute.vocabularyPlacement.route}?retest=1',
                                          ),
                                          child: text(
                                            '重新测试',
                                            13,
                                            color: accent,
                                            bold: true,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 20),
                              text('选定数字人', 16, bold: true),
                              const SizedBox(height: 8),
                              const DigitalHumanPicker(),
                            ],
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HomeReadingCoversRow extends StatelessWidget {
  const _HomeReadingCoversRow({
    required this.docs,
    required this.accent,
    required this.muted,
    required this.ink,
    required this.surface,
  });

  final List<ReadingDoc> docs;
  final Color accent;
  final Color muted;
  final Color ink;
  final Color surface;

  @override
  Widget build(BuildContext context) {
    if (docs.isEmpty) {
      return InkWell(
        onTap: () => context.push('/reading'),
        child: Text(
          '还没有今日阅读书 · 去书架选一本',
          style: TextStyle(color: muted, fontSize: 13),
        ),
      );
    }
    return Row(
      children: <Widget>[
        for (int i = 0; i < docs.length; i++) ...<Widget>[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => context.push(
                '/reading/${Uri.encodeComponent(docs[i].id)}',
              ),
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppDesignTokens.borderGray),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Icon(Icons.menu_book_rounded, color: accent, size: 22),
                    const SizedBox(height: 6),
                    Text(
                      docs[i].displayTitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: ink,
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '待学约 ${docs[i].wordCount} 词',
                      style: TextStyle(
                        color: accent,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
