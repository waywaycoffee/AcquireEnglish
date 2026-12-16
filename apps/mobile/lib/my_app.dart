import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_ce/hive.dart';

import 'config/theme/theme_logic.dart';
import 'config/theme/theme_ui_model.dart';
import 'diagnostics.dart';
import 'features/ai_tutor/presentation/companion_digital_human_ball.dart';
import 'features/digital_human/data/phoneme_hint_event_reporter.dart';
import 'features/digital_human/domain/phoneme_hint_telemetry.dart';
import 'features/authentication/presentation/auth_session.dart';
import 'features/ear_grind/data/ear_grind_controller.dart';
import 'features/growth/presentation/growth_badge_host.dart';
import 'features/home/presentation/internal_beta_notice_host.dart';
import 'features/idle_jobs/idle_job_drain.dart';
import 'features/idle_jobs/idle_job_queue.dart';
import 'features/idle_jobs/idle_job_scheduler.dart';
import 'features/import_course/data/bilibili_multipage.dart';
import 'features/import_course/presentation/video_download_progress_host.dart';
import 'features/library/presentation/library_catalog_provider.dart';
import 'features/library/presentation/library_mock_data.dart';
import 'features/membership/presentation/free_trial_seed_bootstrap.dart';
import 'features/onboarding/presentation/auth_guide_keys.dart';
import 'features/settings/presentation/settings_provider.dart';
import 'features/shared/presentation/app_orientation.dart';
import 'features/shared/presentation/coach_overlay_gate.dart';
import 'features/shared/presentation/global_back_bubble.dart';
import 'features/shared/presentation/pad/app_design_tokens.dart';
import 'features/subtitle_completion/overlay_permission_host.dart';
import 'features/word_guard/presentation/fx/reward_toast_host.dart';
import 'features/word_guard/presentation/pet_shell_buddy.dart';
import 'features/subtitle_completion/shared_bilibili_subtitle_sync.dart';
import 'features/subtitle_completion/subtitle_completion_runtime.dart';
import 'features/subtitle_completion/subtitle_completion_scheduler.dart';
import 'features/subtitle_completion/subtitle_completion_status_hub.dart';
import 'features/subtitle_completion/subtitle_completion_status_provider.dart';
import 'features/sync/data/acquire_api_client.dart';
import 'features/sync/data/personal_import_sync.dart';
import 'features/sync/presentation/daily_feed_lifecycle.dart';
import 'features/sync/presentation/user_assets_provider.dart';
import 'flavors/app_flavor.dart';
import 'router/app_router.dart';
import 'features/shared/presentation/perf/route_sweep.dart';

export 'features/shared/presentation/app_orientation.dart';

class MyApp extends ConsumerStatefulWidget {
  const MyApp({super.key});

  @override
  ConsumerState<MyApp> createState() => _MyAppState();
}

class _MyAppState extends ConsumerState<MyApp> with WidgetsBindingObserver {
  bool _deferredBootStarted = false;
  VoidCallback? _routeSync;

  /// 只在第一次拿到 router 时挂监听，把当前分支路径写进 [shellRoutePath]。
  ///
  /// 壳层浮宠这类挂在 `MaterialApp.builder` 上的组件拿不到 `GoRouterState`，
  /// 而在 builder 里同步读 `currentConfiguration` 只在构建那一刻有效，
  /// 所以改成让 router 主动推送。
  void _bindRouteWatcher(GoRouter router) {
    if (_routeSync != null) return;
    void sync() {
      final List<RouteMatchBase> matches =
          router.routerDelegate.currentConfiguration.matches;
      shellRoutePath.value = matches.isEmpty
          ? ''
          : matches.last.matchedLocation;
    }

    if (const bool.fromEnvironment('ROUTE_SWEEP')) {
      unawaited(runRouteSweep(router));
    }
    _routeSync = sync;
    router.routerDelegate.addListener(sync);
    sync();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Re-assert portrait after first frame — Xiaomi can ignore early boot calls.
    // Heavy catalog/ASR/network work waits until 内测须知 is dismissed so that
    // tap is not racing LiveKit leftovers, FGS init, or a catalog merge (ANR).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _attachPhonemeHintReporter();
      ensureDefaultPortraitOrientation();
      sessionBetaNoticeDismissed.addListener(_onBetaNoticeDismissedForBoot);
      _onBetaNoticeDismissedForBoot();
    });
  }

  /// 把埋点队列挂到 `PhonemeHintTelemetry.reporter` 上。
  ///
  /// 放在首帧后：曝光可能发生在首帧之前（页面预加载），但那时丢几条无妨，
  /// 而首帧前读 provider 会和启动期的其他初始化抢同一批依赖。
  void _attachPhonemeHintReporter() {
    if (PhonemeHintTelemetry.reporter != null) {
      return;
    }
    try {
      PhonemeHintTelemetry.reporter = ref
          .read(phonemeHintEventQueueProvider)
          .add;
    } catch (_) {
      // 队列建不起来就当没有埋点，不能影响界面。
    }
  }

  void _onBetaNoticeDismissedForBoot() {
    if (!sessionBetaNoticeDismissed.value || _deferredBootStarted) return;
    _deferredBootStarted = true;
    sessionBetaNoticeDismissed.removeListener(_onBetaNoticeDismissedForBoot);
    unawaited(_startDeferredBootWhenIdle());
  }

  /// Notice dismiss paints first. Entitlements follow a short beat later;
  /// subtitle file scans wait until the home shell has been interactive.
  Future<void> _startDeferredBootWhenIdle() async {
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    await Future<void>.delayed(const Duration(milliseconds: 450));
    if (!mounted) return;
    _startLightDeferredBoot();
    await Future<void>.delayed(const Duration(milliseconds: 2200));
    if (!mounted) return;
    _startSubtitleDeferredBoot();
  }

  void _startLightDeferredBoot() {
    if (ref.read(authSessionProvider).isLoggedIn) {
      // Pull Pro / module entitlements early — import quota checks need this
      // without forcing the user to open 会员中心 first.
      unawaited(ref.read(userAssetsProvider.notifier).refresh());
    }
    unawaited(ref.read(freeTrialSeedBootstrapProvider.future));
  }

  void _startSubtitleDeferredBoot() {
    // Touch status provider so library course UI can show fill progress.
    ref.read(subtitleCompletionStatusProvider);
    configureSharedBilibiliSubtitleApi(ref.read(acquireApiClientProvider));
    // Shared-cache hit (no Whisper job): adopt local EN/ZH paths into catalog.
    SubtitleCompletionStatusHub.instance.bindSharedApplied(({
      required String episodeId,
      String? enPath,
      String? zhPath,
    }) {
      unawaited(() async {
        final List<LibraryCourseData> courses = ref.read(
          libraryCatalogProvider,
        );
        for (final LibraryCourseData course in courses) {
          for (final LibraryEpisodeItem episode in course.episodes) {
            if (episode.id != episodeId) {
              continue;
            }
            await ref
                .read(libraryCatalogProvider.notifier)
                .updateEpisodeLocalMedia(
                  courseId: course.id,
                  episodeId: episodeId,
                  enSubtitlePath: enPath,
                  zhSubtitlePath: zhPath,
                );
            unawaited(
              ref.read(subtitleCompletionStatusProvider.notifier).refresh(),
            );
            return;
          }
        }
      }());
    });
    unawaited(SubtitleCompletionRuntime.instance.init());
    SubtitleCompletionScheduler.instance.attach(
      settingsReader: () => ref.read(learningSettingsProvider),
      catalogReader: () => ref.read(libraryCatalogProvider),
      catalogNotifier: () => ref.read(libraryCatalogProvider.notifier),
      onProgress: (String episodeId, String label) {
        ref
            .read(subtitleCompletionStatusProvider.notifier)
            .reportProgress(episodeId, label);
      },
      onQueueChanged: () {
        unawaited(
          ref.read(subtitleCompletionStatusProvider.notifier).refresh(),
        );
      },
      onPersisted:
          ({
            required String episodeId,
            required String englishPath,
            required String chinesePath,
          }) async {
            await ref
                .read(libraryCatalogProvider.notifier)
                .relinkEpisodeSubtitleFiles(episodeId: episodeId);
            // Also write the exact paths the worker just persisted (covers
            // the race where files land a tick before existsSync).
            final List<LibraryCourseData> courses = ref.read(
              libraryCatalogProvider,
            );
            for (final LibraryCourseData course in courses) {
              for (final LibraryEpisodeItem episode in course.episodes) {
                if (episode.id != episodeId) {
                  continue;
                }
                await ref
                    .read(libraryCatalogProvider.notifier)
                    .updateEpisodeLocalMedia(
                      courseId: course.id,
                      episodeId: episodeId,
                      enSubtitlePath: englishPath,
                      zhSubtitlePath: chinesePath,
                    );
                unawaited(
                  ref.read(subtitleCompletionStatusProvider.notifier).refresh(),
                );
                final AuthSessionState auth = ref.read(authSessionProvider);
                final String? sourceKey = bilibiliEpisodeCacheKey(
                  course: course,
                  episode: episode,
                  sourceUrl: episode.sourceUrl,
                  videoAsset: episode.videoAsset,
                );
                final AcquireApiClient api = ref.read(acquireApiClientProvider);
                // Audit → shared (if quality OK) + always upsert personal.
                unawaited(
                  syncEpisodeSubtitlesToCloud(
                    api: api,
                    isLoggedIn: auth.isLoggedIn,
                    sourceKey: sourceKey,
                    sourceUrl: episode.sourceUrl,
                    englishPath: englishPath,
                    chinesePath: chinesePath,
                    course: course,
                    episode: episode,
                    durationSec: episode.durationMinutes * 60,
                    sourceOrigin: 'asr',
                  ),
                );
                return;
              }
            }
          },
    );
  }

  @override
  void dispose() {
    sessionBetaNoticeDismissed.removeListener(_onBetaNoticeDismissedForBoot);
    SubtitleCompletionStatusHub.instance.bindSharedApplied(null);
    SubtitleCompletionScheduler.instance.detach();
    unawaited(SubtitleCompletionRuntime.instance.dispose());
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 磨耳朵: any-screen background keeps audio-only + FG media notification.
    // Player screen also observes; onAppLifecycle is idempotent.
    final EarGrindController earGrind = ref.read(earGrindProvider.notifier);
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      unawaited(earGrind.onAppLifecycle(AppLifecycleHint.background));
      // 合并写入的播放进度在退后台时必须立刻落盘，避免被杀进程丢进度。
      unawaited(
        ref.read(libraryCatalogProvider.notifier).flushPendingProgress(),
      );
    } else if (state == AppLifecycleState.resumed) {
      unawaited(earGrind.onAppLifecycle(AppLifecycleHint.foreground));
      // Keep non-fullscreen routes portrait after returning from background.
      ensureDefaultPortraitOrientation();
      // Re-scan + drain unfinished ASR subtitle jobs while the app is open.
      SubtitleCompletionScheduler.instance.kick(delay: Duration.zero);
      unawaited(_drainIdleOnResume());
    }
  }

  Future<void> _drainIdleOnResume() async {
    if (!idleJobsEnabled()) return;
    bool wake = false;
    try {
      wake = await consumeIdleWakeFlag();
      if (Hive.isBoxOpen('prefs')) {
        final Box<String> box = Hive.box<String>('prefs');
        if (box.get('subtitle_completion_auto_run_v1') == '1') {
          wake = true;
          await box.put('subtitle_completion_auto_run_v1', '0');
        }
      }
    } catch (_) {}
    if (wake || IdleJobQueue.shared.pending.isNotEmpty) {
      await drainIdleJobs(ref);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Restore JWT into Dio as early as possible.
    final AuthSessionState session = ref.watch(authSessionProvider);
    diagnostics.bind(session.email, session.accessToken);
    final ThemeUiModel currentTheme = ref.watch(themeLogicProvider);
    final GoRouter router = ref.watch(goRouterProvider);
    _bindRouteWatcher(router);
    final bool isDark =
        currentTheme.themeMode == ThemeMode.dark ||
        (currentTheme.themeMode == ThemeMode.system &&
            WidgetsBinding.instance.platformDispatcher.platformBrightness ==
                Brightness.dark);
    AppDesignTokens.brightness = isDark ? Brightness.dark : Brightness.light;
    return WithForegroundTask(
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
          statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
          systemNavigationBarColor: isDark
              ? const Color(0xFF12141A)
              : const Color(0xFFF3F4F7),
          systemNavigationBarIconBrightness: isDark
              ? Brightness.light
              : Brightness.dark,
          systemStatusBarContrastEnforced: false,
          systemNavigationBarContrastEnforced: false,
        ),
        child: MaterialApp.router(
          routerConfig: router,

          /// Localization is not available for the title.
          title: FlavorConfig.appName,
          theme: _buildTheme(Brightness.light),
          darkTheme: _buildTheme(Brightness.dark),

          themeMode: currentTheme.themeMode,
          debugShowCheckedModeBanner: false,
          localizationsDelegates: context.localizationDelegates,
          supportedLocales: context.supportedLocales,
          locale: context.locale,
          builder: (BuildContext context, Widget? child) {
            final MediaQueryData mediaQuery = MediaQuery.of(context);
            return DailyFeedLifecycleHost(
              child: MediaQuery(
                data: mediaQuery.copyWith(
                  textScaler: TextScaler.linear(
                    _textScaleForWidth(mediaQuery.size.width),
                  ),
                ),
                child: InternalBetaNoticeHost(
                  child: GrowthBadgeHost(
                    child: OverlayPermissionHost(
                      child: VideoDownloadProgressHost(
                        child: Stack(
                          fit: StackFit.expand,
                          children: <Widget>[
                            GlobalBackBubble(
                              router: router,
                              probe: appRouteStackProbe,
                              child: child ?? const SizedBox.shrink(),
                            ),
                            const RewardToastHost(),
                            CoachOverlayGate(
                              child: Stack(
                                fit: StackFit.expand,
                                children: <Widget>[
                                  CompanionDigitalHumanBall(
                                    router: router,
                                    surface: CompanionBallSurface.appShell,
                                  ),
                                  const PetShellBuddy(),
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
          },
        ),
      ),
    );
  }
}

/// 只在第一次拿到 router 时挂监听，把当前分支路径写进 [shellRoutePath]。
///
/// 壳层浮宠这类挂在 `MaterialApp.builder` 上的组件拿不到 `GoRouterState`，
/// 而在 builder 里同步读 `currentConfiguration` 只在构建那一刻有效，
/// 所以改成让 router 主动推送。

double _textScaleForWidth(double width) {
  if (width <= 430) {
    return 0.82;
  }
  if (width <= 768) {
    return 0.86;
  }
  if (width <= 1280) {
    return 0.91;
  }
  return 0.95;
}

ThemeData _buildTheme(Brightness brightness) {
  final bool isDark = brightness == Brightness.dark;
  final ColorScheme colorScheme =
      ColorScheme.fromSeed(
        brightness: brightness,
        seedColor: const Color(0xFF0875D8),
        primary: const Color(0xFF0875D8),
        surface: isDark ? const Color(0xFF17181D) : Colors.white,
      ).copyWith(
        primary: const Color(0xFF0875D8),
        onPrimary: Colors.white,
        secondary: const Color(0xFFD9D8DE),
        onSecondary: const Color(0xFF222226),
        surface: isDark ? const Color(0xFF17181D) : Colors.white,
        onSurface: isDark ? Colors.white : const Color(0xFF050505),
      );

  final TextTheme textTheme = ThemeData(brightness: brightness).textTheme.apply(
    fontFamily: 'Nunito',
    bodyColor: colorScheme.onSurface,
    displayColor: colorScheme.onSurface,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: colorScheme,
    fontFamily: 'Nunito',
    textTheme: textTheme,
    visualDensity: const VisualDensity(horizontal: -0.5, vertical: -0.5),
    scaffoldBackgroundColor: isDark
        ? const Color(0xFF101115)
        : const Color(0xFFEFEFF2),
    cardColor: colorScheme.surface,
    dividerColor: isDark ? const Color(0xFF2C2D33) : const Color(0xFFD8D8DD),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: const Color(0xFF0875D8),
        foregroundColor: Colors.white,
        textStyle: const TextStyle(fontWeight: FontWeight.w800),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      ),
    ),
    cardTheme: CardThemeData(
      color: colorScheme.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      margin: EdgeInsets.zero,
    ),
  );
}

Future<void> setPreferredOrientations() {
  return lockPortraitOrientation();
}
