import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../authentication/presentation/auth_session.dart';
import '../../daily_path/presentation/today_path_card.dart';
import '../../drama/data/drama_cover_cache.dart';
import '../../import_course/data/bilibili_cover_refresh.dart';
import '../../library/presentation/library_catalog_provider.dart';
import '../../library/presentation/library_mock_data.dart';
import '../../membership/presentation/welcome_pro_claim_host.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../onboarding/presentation/auth_guide_keys.dart';
import '../../onboarding/presentation/feature_tour_provider.dart';
import '../../onboarding/presentation/onboarding_provider.dart'; // readOnboardingCompletedSync
import '../../onboarding/data/feature_tour_prefs.dart';
import '../../player/presentation/learning_resume_provider.dart';
import '../../reading/data/reading_iplus1.dart';
import '../../reading/domain/reading_doc.dart';
import '../../reading/presentation/reading_book_cover.dart';
import '../../reading/presentation/reading_iplus1_provider.dart';
import '../../reading/presentation/reading_library_provider.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/shell_top_chrome.dart';
import '../../../router/app_router.dart';
import '../../sync/data/acquire_api_client.dart';
import '../../sync/presentation/cloud_catalog_sync.dart';
import '../../words/presentation/vocabulary_placement_provider.dart';
import 'home_inpage_tabs.dart';
import 'learning_dashboard_provider.dart';
import 'widgets/today_activity_card.dart';
import 'pad_home_screen.dart' show RecentCourses;
import 'product_feedback_sheet.dart';
import 'widgets/home_recommend_tab.dart';
import 'widgets/learning_activity_stats_card.dart';
import 'widgets/home_config_product_cards.dart';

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

  @override
  void initState() {
    super.initState();
    _deferHeavy =
        readSessionSplashDone() && !sessionBetaNoticeDismissed.value;
    if (_deferHeavy) {
      sessionBetaNoticeDismissed.addListener(_revealAfterNotice);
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
    if (_deferHeavy) {
      final HomeInpageTab tab = widget.focusVocab
          ? HomeInpageTab.settings
          : widget.tab;
      final String title = switch (tab) {
        HomeInpageTab.study => '今日学习',
        HomeInpageTab.recommend => '推荐',
        HomeInpageTab.settings => '配置',
      };
      return _StartupHomeShell(title: title);
    }
    return _LearningHomeLoaded(
      tab: widget.tab,
      focusVocab: widget.focusVocab,
    );
  }
}

class _StartupHomeShell extends StatelessWidget {
  const _StartupHomeShell({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return PadScaffold(
      currentDestination: AppNavDestination.home,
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

  /// In-page tabs stay on `/home`; rail keeps 学习 expandable.
  static const AppNavDestination _railDestination = AppNavDestination.home;

  void _switchHomeTab(HomeInpageTab tab) {
    final String target = switch (tab) {
      HomeInpageTab.study => '/home',
      HomeInpageTab.recommend => '/home?tab=recommend',
      HomeInpageTab.settings => widget.focusVocab
          ? '/home?tab=config&focus=vocab'
          : '/home?tab=config',
    };
    final String here = GoRouterState.of(context).uri.toString();
    if (here != target) {
      context.go(target);
    }
  }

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
    final AsyncValue<List<ReadingIPlus1Match>> iPlus1Async =
        ref.watch(readingIPlus1MatchesProvider);
    final int wordsToday = activityBits.words;
    final int phrasesToday = activityBits.phrases;
    final int sentencesToday = activityBits.sentences;
    final AuthSessionState auth = ref.watch(authSessionProvider);
    final String displayName = () {
      final String raw = auth.displayName.trim();
      if (raw.isNotEmpty) return raw;
      final String email = auth.email.trim();
      if (email.contains('@')) return email.split('@').first;
      return 'Learner';
    }();
    final String greeting = _homeGreeting(DateTime.now());
    final ContinueLearningTarget? continueVideo =
        ref.watch(continueLearningTargetProvider);
    final List<LibraryCourseData> recentCourses = () {
      final List<LibraryCourseData> studied = ref
          .watch(recentLearningCoursesProvider)
          .where(
            (LibraryCourseData course) =>
                course.lastStudiedAtMs != null || course.progressPercent > 0,
          )
          .toList(growable: true);
      if (continueVideo != null &&
          !studied.any(
            (LibraryCourseData c) => c.id == continueVideo.course.id,
          )) {
        studied.insert(0, continueVideo.course);
      }
      return studied.take(6).toList(growable: false);
    }();
    final List<ReadingDoc> articles = () {
      final List<ReadingDoc> ranked = iPlus1Async.maybeWhen(
        data: (List<ReadingIPlus1Match> matches) => matches
            .map((ReadingIPlus1Match m) => m.doc)
            .take(8)
            .toList(growable: false),
        orElse: () => const <ReadingDoc>[],
      );
      if (ranked.isNotEmpty) return ranked;
      // Fallback while lexicon loads: keep a short builtin slice.
      return readingLibrary.builtin.take(8).toList(growable: false);
    }();
    final Color bg = AppDesignTokens.softWhite;
    final Color surface = AppDesignTokens.appWhite;
    final Color ink = AppDesignTokens.textPrimary;
    final Color muted = AppDesignTokens.textSecondary;
    final Color accent = AppDesignTokens.navAccent;

    Widget text(String value, double size, {bool bold = false, Color? color}) =>
        Text(
          value,
          style: TextStyle(
            fontSize: size,
            fontWeight: bold ? FontWeight.w700 : FontWeight.normal,
            color: color ?? ink,
          ),
        );
    const String pageSubtitle = "Let's keep building your English edge.";
    final List<ReadingDoc> readingCovers = () {
      final List<ReadingDoc> covers = <ReadingDoc>[];
      if (readingLibrary.continueDoc != null) {
        covers.add(readingLibrary.continueDoc!);
      }
      for (final ReadingDoc d in readingLibrary.builtin) {
        if (covers.any((ReadingDoc x) => x.id == d.id)) continue;
        covers.add(d);
        if (covers.length >= 2) break;
      }
      return covers;
    }();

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
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          const ShellTopChrome(
                            searchHint: '搜索视频',
                            filesLabeled: true,
                          ),
                          Text(
                            'ACQUIRE ENGLISH',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.65,
                              color: AppDesignTokens.brandTeal,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: <Widget>[
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      pageTitle,
                                      style: TextStyle(
                                        fontSize: 26,
                                        fontWeight: FontWeight.w900,
                                        color: ink,
                                        height: 1.05,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      pageSubtitle,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        height: 1.3,
                                        color: muted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: '优化建议',
                                visualDensity: VisualDensity.compact,
                                onPressed: () =>
                                    showProductFeedbackSheet(context, ref),
                                icon: Icon(
                                  Icons.lightbulb_outline,
                                  color: accent,
                                ),
                              ),
                              IconButton(
                                tooltip: '我的',
                                visualDensity: VisualDensity.compact,
                                onPressed: () => context.go('/settings'),
                                icon: Icon(
                                  Icons.person_outline,
                                  color: accent,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Text(
                            '$greeting, $displayName!',
                            style: TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w900,
                              color: ink,
                              height: 1.15,
                            ),
                          ),
                          const SizedBox(height: 4),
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
                    HomeInpageTabBar(
                      value: _homeTab,
                      onChanged: _switchHomeTab,
                    ),
                    Expanded(
                      child: ListView(
                        controller: _scrollController,
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 96),
                        children: switch (_homeTab) {
                          HomeInpageTab.study => <Widget>[
                              Row(
                                children: <Widget>[
                                  text('今日学习', 16, bold: true),
                                  Icon(
                                    Icons.chevron_right_rounded,
                                    color: accent,
                                    size: 20,
                                  ),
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
                              const SizedBox(height: 10),
                              const TodayActivityCard(),
                              const SizedBox(height: 14),
                              Text(
                                '单词$wordsToday    短语$phrasesToday    句子$sentencesToday',
                                style: TextStyle(
                                  color: ink,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14,
                                ),
                              ),
                              const SizedBox(height: 18),
                              Row(
                                children: <Widget>[
                                  text('Reading covers', 16, bold: true),
                                  Icon(
                                    Icons.chevron_right_rounded,
                                    color: accent,
                                    size: 20,
                                  ),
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
                              const SizedBox(height: 10),
                              _HomeReadingCoversRow(
                                docs: readingCovers,
                                accent: accent,
                                muted: muted,
                                ink: ink,
                                surface: surface,
                                unknownRates: <String, double>{
                                  for (final ReadingIPlus1Match m
                                      in iPlus1Async.asData?.value ??
                                          const <ReadingIPlus1Match>[])
                                    m.doc.id: m.unknownRate,
                                },
                              ),
                              const SizedBox(height: 20),
                              KeyedSubtree(
                                key: _vocabKey,
                                child: const TodayPathCard(),
                              ),
                              const SizedBox(height: 18),
                              Row(
                                children: <Widget>[
                                  text('最近看过', 16, bold: true),
                                  Icon(
                                    Icons.chevron_right_rounded,
                                    color: accent,
                                    size: 20,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              if (recentCourses.isEmpty)
                                text('暂无近期内容', 12, color: muted)
                              else
                                RecentCourses(
                                  courses: recentCourses
                                      .take(3)
                                      .toList(growable: false),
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
                              const SizedBox(height: 20),
                              Row(
                                children: <Widget>[
                                  Icon(
                                    Icons.info_outline_rounded,
                                    size: 18,
                                    color: muted,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: text('今日学习日志', 15, bold: true),
                                  ),
                                  Icon(
                                    Icons.calendar_today_outlined,
                                    size: 16,
                                    color: muted,
                                  ),
                                  const SizedBox(width: 6),
                                  text(
                                    activityBits.todayMin > 0
                                        ? '今日 ${activityBits.todayMin} 分钟'
                                        : '无学习记录',
                                    12,
                                    color: muted,
                                  ),
                                  Icon(
                                    Icons.chevron_right_rounded,
                                    color: accent,
                                    size: 20,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              const LearningActivityStatsCard(),
                            ],
                          HomeInpageTab.recommend => <Widget>[
                              _RecommendSectionHeader(
                                title: 'i+1 视频',
                                action: '按水平',
                                ink: ink,
                                accent: accent,
                                onAction: () => context.go(
                                  AppNavDestination.library.route,
                                ),
                              ),
                              const SizedBox(height: 10),
                              const DailyRecommendSection(limit: 6),
                              const SizedBox(height: 22),
                              _RecommendSectionHeader(
                                title: 'i+1 书籍',
                                action: '按水平',
                                ink: ink,
                                accent: accent,
                                onAction: () => context.push('/reading'),
                              ),
                              const SizedBox(height: 10),
                              if (articles.isEmpty)
                                InkWell(
                                  onTap: () => context.push('/reading'),
                                  borderRadius: BorderRadius.circular(14),
                                  child: Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.all(14),
                                    decoration: BoxDecoration(
                                      color: surface,
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                        color: AppDesignTokens.borderGray,
                                      ),
                                    ),
                                    child: Row(
                                      children: <Widget>[
                                        Icon(
                                          Icons.auto_stories_outlined,
                                          color: accent,
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: text(
                                            '打开阅读书库',
                                            14,
                                            bold: true,
                                          ),
                                        ),
                                        Icon(
                                          Icons.chevron_right,
                                          color: muted,
                                        ),
                                      ],
                                    ),
                                  ),
                                )
                              else
                                SizedBox(
                                  height: 132,
                                  child: ListView.separated(
                                    scrollDirection: Axis.horizontal,
                                    itemCount: articles.length,
                                    separatorBuilder: (_, __) =>
                                        const SizedBox(width: 10),
                                    itemBuilder:
                                        (BuildContext context, int index) {
                                      final ReadingDoc article =
                                          articles[index];
                                      final ReadingIPlus1Match? match =
                                          iPlus1Async.asData?.value
                                              .where(
                                                (ReadingIPlus1Match m) =>
                                                    m.doc.id == article.id,
                                              )
                                              .firstOrNull;
                                      final String subtitle = match == null
                                          ? '${article.level} · ${article.wordCount} 词'
                                          : '${match.band.labelCn} · ${match.rateLabel}';
                                      return _RecommendBookCoverCard(
                                        title: article.displayTitle,
                                        subtitle: subtitle,
                                        coverUrl: article.coverUrl,
                                        accent: accent,
                                        ink: ink,
                                        muted: muted,
                                        surface: surface,
                                        onTap: () => context.push(
                                          '/reading/${Uri.encodeComponent(article.id)}',
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              const SizedBox(height: 22),
                              _RecommendSectionHeader(
                                title: '课程',
                                action: null,
                                ink: ink,
                                accent: accent,
                              ),
                              const SizedBox(height: 10),
                              LayoutBuilder(
                                builder:
                                    (BuildContext context, BoxConstraints c) =>
                                        Wrap(
                                  spacing: 10,
                                  runSpacing: 10,
                                  children: <Widget>[
                                    for (final (
                                          String,
                                          String,
                                          IconData,
                                          String
                                        ) m in modules)
                                      SizedBox(
                                        width: (c.maxWidth - 10) / 2,
                                        child: InkWell(
                                          onTap: () => context.push(m.$4),
                                          borderRadius:
                                              BorderRadius.circular(14),
                                          child: Container(
                                            padding: const EdgeInsets.all(12),
                                            decoration: BoxDecoration(
                                              color: surface,
                                              borderRadius:
                                                  BorderRadius.circular(14),
                                              border: Border.all(
                                                color:
                                                    AppDesignTokens.borderGray,
                                              ),
                                            ),
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: <Widget>[
                                                Icon(m.$3, color: accent),
                                                const SizedBox(height: 8),
                                                text(m.$1, 14, bold: true),
                                                const SizedBox(height: 2),
                                                text(m.$2, 11, color: muted),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 12),
                              InkWell(
                                onTap: () => context.push('/peer-oral'),
                                borderRadius: BorderRadius.circular(14),
                                child: Container(
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: surface,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: AppDesignTokens.borderGray,
                                    ),
                                  ),
                                  child: Row(
                                    children: <Widget>[
                                      Icon(
                                        Icons.record_voice_over_outlined,
                                        size: 26,
                                        color: accent,
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: <Widget>[
                                            text('真人口语', 15, bold: true),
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
                              const HomeConfigProductCards(),
                            ]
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

class _RecommendSectionHeader extends StatelessWidget {
  const _RecommendSectionHeader({
    required this.title,
    required this.action,
    required this.ink,
    required this.accent,
    this.onAction,
  });

  final String title;
  final String? action;
  final Color ink;
  final Color accent;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Text(
          title,
          style: TextStyle(
            color: ink,
            fontWeight: FontWeight.w800,
            fontSize: 16,
          ),
        ),
        const Spacer(),
        if (action != null)
          InkWell(
            onTap: onAction,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: Text(
                action!,
                style: TextStyle(
                  color: accent,
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _RecommendBookCoverCard extends StatelessWidget {
  const _RecommendBookCoverCard({
    required this.title,
    required this.subtitle,
    required this.coverUrl,
    required this.accent,
    required this.ink,
    required this.muted,
    required this.surface,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final String coverUrl;
  final Color accent;
  final Color ink;
  final Color muted;
  final Color surface;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 118,
      child: Material(
        color: surface,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppDesignTokens.borderGray),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: coverUrl.trim().isEmpty
                        ? ColoredBox(
                            color: AppDesignTokens.borderGray
                                .withValues(alpha: 0.45),
                            child: Center(
                              child: Icon(
                                Icons.menu_book_rounded,
                                color: accent,
                              ),
                            ),
                          )
                        : Image.network(
                            coverUrl,
                            fit: BoxFit.cover,
                            width: double.infinity,
                            errorBuilder: (_, __, ___) => ColoredBox(
                              color: AppDesignTokens.borderGray
                                  .withValues(alpha: 0.45),
                              child: Center(
                                child: Icon(
                                  Icons.menu_book_rounded,
                                  color: accent,
                                ),
                              ),
                            ),
                          ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: ink,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: muted,
                    fontWeight: FontWeight.w600,
                    fontSize: 10,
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

class _HomeReadingCoversRow extends StatelessWidget {
  const _HomeReadingCoversRow({
    required this.docs,
    required this.accent,
    required this.muted,
    required this.ink,
    required this.surface,
    this.unknownRates = const <String, double>{},
  });

  final List<ReadingDoc> docs;
  final Color accent;
  final Color muted;
  final Color ink;
  final Color surface;
  final Map<String, double> unknownRates;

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
    return SizedBox(
      height: 168,
      child: Row(
        children: <Widget>[
          for (int i = 0; i < docs.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(width: 10),
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => context.push(
                  '/reading/${Uri.encodeComponent(docs[i].id)}',
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      ReadingBookCover(
                        title: docs[i].displayTitle,
                        coverUrl: docs[i].coverUrl,
                        standing: false,
                        paletteIndex: i,
                      ),
                      Positioned(
                        left: 8,
                        top: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: accent,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            () {
                              final double? rate = unknownRates[docs[i].id];
                              if (rate != null) {
                                final int count =
                                    (docs[i].wordCount * rate).round().clamp(
                                          1,
                                          999,
                                        );
                                return '生词 $count';
                              }
                              final int approx =
                                  (docs[i].wordCount * 0.08).round().clamp(
                                        1,
                                        999,
                                      );
                              return '生词 $approx';
                            }(),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

String _homeGreeting(DateTime now) {
  final int hour = now.hour;
  if (hour >= 5 && hour < 11) return 'Good morning';
  if (hour >= 11 && hour < 14) return 'Good afternoon';
  if (hour >= 14 && hour < 18) return 'Good afternoon';
  return 'Good evening';
}
