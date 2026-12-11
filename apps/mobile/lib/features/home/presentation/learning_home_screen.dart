import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../authentication/presentation/auth_session.dart';
import '../../daily_review/domain/daily_review.dart';
import '../../daily_review/presentation/daily_review_provider.dart';
import '../../review_hub/presentation/review_recall_theme.dart';
import '../../review_hub/presentation/widgets/review_today_section.dart';
import '../../drama/data/drama_cover_cache.dart';
import '../../import_course/data/bilibili_cover_refresh.dart';
import '../../membership/presentation/welcome_pro_claim_host.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../onboarding/presentation/auth_guide_keys.dart';
import '../../onboarding/presentation/feature_tour_provider.dart';
import '../../onboarding/presentation/onboarding_provider.dart'; // readOnboardingCompletedSync
import '../../onboarding/data/feature_tour_prefs.dart';
import '../../reading/data/reading_iplus1.dart';
import '../../reading/domain/reading_doc.dart';
import '../../reading/presentation/reading_iplus1_provider.dart';
import '../../reading/presentation/reading_library_provider.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/shell_top_chrome.dart';
import '../../../router/app_router.dart';
import '../../../router/rail_branch_stack.dart';
import '../../sync/data/acquire_api_client.dart';
import '../../sync/presentation/cloud_catalog_sync.dart';
import '../../words/presentation/vocabulary_placement_provider.dart';
import 'home_inpage_tabs.dart';
import 'learning_dashboard_provider.dart';
import 'widgets/today_activity_card.dart';
import 'pad_home_screen.dart' show DailyRecommendSection;
import 'product_feedback_sheet.dart';
import 'widgets/learning_activity_stats_card.dart';
import 'widgets/home_config_product_cards.dart';
import '../../shared/presentation/perf/frame_jank_meter.dart';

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
      return _StartupHomeShell(
        title: title,
        destination: AppNavDestination.home,
      );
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
  // 每个 tab 一份滚动控制器 + 保活的滚动视图，切回时不重建元素树。
  final Map<HomeInpageTab, ScrollController> _tabScrolls =
      <HomeInpageTab, ScrollController>{};
  final Map<HomeInpageTab, ({int dataSig, Widget view})> _tabViews =
      <HomeInpageTab, ({int dataSig, Widget view})>{};

  ScrollController _scrollFor(HomeInpageTab tab) => _tabScrolls.putIfAbsent(
        tab,
        () => tab == HomeInpageTab.study
            ? _scrollController
            : ScrollController(),
      );

  HomeInpageTab get _homeTab =>
      widget.focusVocab ? HomeInpageTab.settings : widget.tab;

  /// Rail stays on 学习; 推荐/配置 are in-page tabs.
  AppNavDestination get _railDestination => AppNavDestination.home;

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
    await context.push(
      '${SGRoute.vocabularyPlacement.route}?firstOpen=1&mode=quick',
    );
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
    for (final ScrollController controller in _tabScrolls.values) {
      controller.dispose();
    }
    if (!_tabScrolls.containsKey(HomeInpageTab.study)) {
      _scrollController.dispose();
    }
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
    final Stopwatch buildWatch = Stopwatch()..start();
    // Kick sync without rebuilding the whole home when futures settle.
    ref.listen(cloudCatalogSyncProvider, (_, __) {});
    ref.listen(bilibiliCoverRefreshProvider, (_, __) {});
    // Study tab must not watch recommend-only futures (i+1 lexicon) — those
    // settle mid-scroll and rebuild the entire 学习 ListView.
    final bool watchStudy = _homeTab == HomeInpageTab.study;
    final bool watchRecommend = _homeTab == HomeInpageTab.recommend;
    // Fingerprint only — full library maps must not rebuild ListView mid-scroll.
    final String readingFingerprint = (watchStudy || watchRecommend)
        ? ref.watch(
            readingLibraryProvider.select((ReadingLibraryState s) {
              final ReadingDoc? cont = s.continueDoc;
              final StringBuffer buf = StringBuffer(cont?.id ?? '');
              for (final ReadingDoc d in s.builtin.take(3)) {
                buf
                  ..write('|')
                  ..write(d.id)
                  ..write(':')
                  ..write(d.wordCount);
              }
              return buf.toString();
            }),
          )
        : '';
    final ReadingLibraryState readingLibrary =
        ref.read(readingLibraryProvider);
    final Stopwatch seg = Stopwatch()..start();
    FrameJankMeter.span('page.read', seg.elapsedMicroseconds);
    seg.reset();
    final ({
      int words,
      int phrases,
      int sentences,
      int streak,
      int todayMin,
      int totalDays,
      int totalMin,
    }) activityBits = watchStudy
        ? ref.watch(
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
          )
        : (
            words: 0,
            phrases: 0,
            sentences: 0,
            streak: 0,
            todayMin: 0,
            totalDays: 0,
            totalMin: 0,
          );
    final int dailyNewLimit = watchStudy
        ? ref.watch(
            dailyReviewProvider.select(
              (DailyReviewState s) => s.dailyNewLimit,
            ),
          )
        : 0;
    final AsyncValue<List<ReadingIPlus1Match>> iPlus1Async = watchRecommend
        ? ref.watch(readingIPlus1MatchesProvider)
        : const AsyncValue<List<ReadingIPlus1Match>>.data(
            <ReadingIPlus1Match>[],
          );
    final int wordsToday = activityBits.words;
    final int phrasesToday = activityBits.phrases;
    final int sentencesToday = activityBits.sentences;
    final List<ReadingDoc> articles = () {
      if (!watchRecommend) return const <ReadingDoc>[];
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
    FrameJankMeter.span('page.watch', seg.elapsedMicroseconds);
    seg.reset();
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

    final int dataSig = Object.hash(
      readingFingerprint,
      wordsToday,
      phrasesToday,
      sentencesToday,
      activityBits.streak,
      activityBits.todayMin,
      activityBits.totalDays,
      activityBits.totalMin,
      dailyNewLimit,
      identityHashCode(iPlus1Async),
      articles.length,
    );
    // 整页级缓存已移除：它在 rail 非激活态会无条件复用旧结果，
    // 导致首页主体偶发空白（release 下无报错、重进才恢复）。
    FrameJankMeter.span('home.build.prep', buildWatch.elapsedMicroseconds);

    // 三个 tab 的滚动视图各自保活，切回来直接复用元素树，不再整页重建。
    if (_tabViews[_homeTab]?.dataSig != dataSig) {
      _tabViews[_homeTab] = (
        dataSig: dataSig,
        view: CustomScrollView(
          controller: _scrollFor(_homeTab),
          cacheExtent: 480,
          slivers: <Widget>[
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 96),
              sliver: SliverList(
                delegate: SliverChildListDelegate(
                  switch (_homeTab) {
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
                              const RepaintBoundary(child: TodayActivityCard()),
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
                                          ? '今日新词额度 $dailyNewLimit · 点「今日学习」旁词书可更换'
                                          : '按今日收藏统计 · 点「今日学习」旁词书可更换',
                                      11,
                                      color: muted,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 12),
                              section(
                                KeyedSubtree(
                                  key: ValueKey<String>(
                                    'home-reading-$readingFingerprint',
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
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
                              ),
                              const SizedBox(height: 20),
                              KeyedSubtree(
                                key: _vocabKey,
                                child: const RepaintBoundary(
                                  child: _HomeTodayReviewBlock(),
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
                              text('今日学习日志', 16, bold: true),
                              const SizedBox(height: 8),
                              const RepaintBoundary(
                                child: LearningActivityStatsCard(),
                              ),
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
                              const SizedBox(height: 10),
                              InkWell(
                                onTap: () =>
                                    context.push('/library?tab=dubbing'),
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
                                        Icons.mic_none_rounded,
                                        size: 26,
                                        color: accent,
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: <Widget>[
                                            text('趣配音', 15, bold: true),
                                            text(
                                              '爱快英语 · 视频跟读 · 分享朋友圈',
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
            ),
          ],
        ),
      );
    }

    final Widget built = WelcomeProClaimHost(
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
                          HomeInpageTabBar(
                            value: _homeTab,
                            onChanged: (HomeInpageTab next) {
                              final String route = switch (next) {
                                HomeInpageTab.study => '/home',
                                HomeInpageTab.recommend =>
                                  '/home?tab=recommend',
                                HomeInpageTab.settings => '/home?tab=config',
                              };
                              context.go(route);
                            },
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: IndexedStack(
                        index: _homeTab.index,
                        children: <Widget>[
                          for (final HomeInpageTab tab in HomeInpageTab.values)
                            _tabViews[tab]?.view ?? const SizedBox.expand(),
                        ],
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
    return built;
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

/// Home「今日复习」：落地珊瑚稿的完整复习区块（与复习中心共用 [ReviewTodaySection]）。
class _HomeTodayReviewBlock extends StatelessWidget {
  const _HomeTodayReviewBlock();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
      decoration: BoxDecoration(
        color: ReviewRecallTheme.bg,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: ReviewRecallTheme.border.withValues(alpha: 0.7),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          InkWell(
            onTap: () => context.push('/review'),
            borderRadius: BorderRadius.circular(8),
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      '今日复习',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        color: ReviewRecallTheme.textPrimary,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: ReviewRecallTheme.lime,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          const ReviewTodaySection(),
        ],
      ),
    );
  }
}
