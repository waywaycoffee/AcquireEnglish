// ignore_for_file: always_put_control_body_on_new_line

import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_displaymode/flutter_displaymode.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stack_trace/stack_trace.dart' as stack_trace;
import 'package:window_manager/window_manager.dart';

import 'constants/strings.dart';
import 'core/diagnostics/sentry_setup.dart';
import 'diagnostics.dart';
import 'features/shared/presentation/perf/provider_update_probe.dart';
import 'features/digital_human/domain/phoneme_hint_for_word.dart';
import 'features/digital_human/domain/phoneme_lexicon.dart';
import 'features/import_course/domain/video_cover_extractor.dart';
import 'features/player/presentation/player_backend.dart';
import 'features/player/presentation/video_playback_guard.dart';
import 'features/player/presentation/transcript_reader_window.dart';
import 'features/onboarding/presentation/auth_guide_keys.dart';
import 'features/subtitle_completion/subtitle_completion_runtime.dart';
import 'features/subtitle_completion/subtitle_overlay_entry.dart';
import 'features/sync/presentation/daily_feed_background.dart';
import 'flavors/app_flavor.dart';
import 'hive/hive.dart';
import 'features/shared/presentation/media/cover_disk_cache.dart';
import 'features/shared/presentation/perf/frame_jank_meter.dart';
import 'features/shared/presentation/perf/ui_stall_watchdog.dart';
import 'my_app.dart';

/// Try using const constructors as much as possible!

Future<void> main(List<String> args) async {
  FlavorConfig.setFlavor(AppFlavor.prod);
  await bootstrap(args: args);
}

/// System overlay floating ball (flutter_overlay_window hard-codes this name).
@pragma('vm:entry-point')
void overlayMain() {
  runSubtitleOverlayApp();
}

Future<void> bootstrap({List<String> args = const <String>[]}) async {
  /// Initialize packages
  WidgetsFlutterBinding.ensureInitialized();
  // Sentry 放在最前面，启动期出的错也能报上来；未配置 DSN 时直接跑原流程。
  await startWithSentry(() => _bootstrap(args));
}

Future<void> _bootstrap(List<String> args) async {
  diagnostics.install();
  if (await maybeRunTranscriptReaderWindow()) {
    return;
  }
  await _configureDesktopWindow();
  await EasyLocalization.ensureInitialized();
  initializeVideoPlayerBackend();
  // 切到后台/被系统隐藏时把视频声音收掉，避免锁屏后继续出声。
  VideoPlaybackLifecycleGuard.instance.register();
  await initHive();
  restoreStartupAcknowledgements();
  // 图片缓存上限：唯一一处设置，页面里不要再各自调高。
  // 默认 100MB/1000 张对低内存机过大，封面解码后每张约 0.3–1MB，
  // 64MB 足够覆盖首屏 + 两屏惯性滚动，再大只是在和系统 swap 抢内存。
  PaintingBinding.instance.imageCache
    ..maximumSize = 180
    ..maximumSizeBytes = 64 << 20;
  // 封面缓存目录必须早于首帧解析，否则首屏只能走网络逐张解码（“一张一张出”）。
  try {
    await CoverDiskCache.init();
  } catch (_) {}
  // 单词音素表（CMUdict 离线生成）；失败时 phonemesForWord 自动回落拼写规则。
  await PhonemeLexicon.instance.load();
  phonemeLexiconLookup = PhonemeLexicon.instance.lookup;
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    // The cached engine may start in a background service before MainActivity
    // attaches the platform channels. Never gate runApp on those calls.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_configureAndroidDisplay());
    });
  } else {
    await setPreferredOrientations();
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  if (kReleaseMode) {
    /// Disable debugPrint in release mode
    /// This will prevent any debugPrint statements from being executed
    /// and will not print anything to the console.
    /// You can also use a custom implementation if needed
    debugPrint = (String? message, {int? wrapWidth}) {};
  }

  runApp(
    ProviderScope(
      observers: perfProviderObservers(),
      child: EasyLocalization(
        supportedLocales: const <Locale>[
          Locale('zh'),
          Locale('en'),
          Locale('tr'),
        ],
        path: Strings.localizationsPath,
        fallbackLocale: const Locale('zh'),
        startLocale: const Locale('zh'),
        child: const MyApp(),
      ),
    ),
  );

  FrameJankMeter.start();
  UiStallWatchdog.start();
  UiStallWatchdog.mark('boot');
  // 首帧之后换个阶段名，这样「启动期同步阻塞」和「点开视频同步阻塞」
  // 事后能靠阶段名区分开，不用再靠时间猜。
  WidgetsBinding.instance.addPostFrameCallback((_) {
    UiStallWatchdog.mark('app.firstFrame');
  });

  /// Add this line to get the error stack trace in release mode
  FlutterError.demangleStackTrace = (StackTrace stack) {
    if (stack is stack_trace.Trace) return stack.vmTrace;
    if (stack is stack_trace.Chain) return stack.toTrace().vmTrace;
    return stack;
  };

  // Heavy Android boot work after the startup notice is gone — never block
  // 启动页, the notice tap, or the first home frame.
  // LiveKit/WebRTC is initialized lazily on first oral-coach connect (see
  // LiveKitOralClient); eager init here caused ANR + SIGKILL on mid-range phones.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(_bootPlatformAfterBetaNotice());
  });
}

Future<void> _configureAndroidDisplay() async {
  // MainActivity applies the initial portrait lock natively.
  try {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge)
        .timeout(const Duration(seconds: 2));
    await FlutterDisplayMode.setHighRefreshRate()
        .timeout(const Duration(seconds: 2));
  } catch (error) {
    debugPrint('Display preferences unavailable: $error');
  }
}

Future<void> _bootPlatformAfterBetaNotice() async {
  await waitUntilSessionBetaNoticeDismissed();
  await Future<void>.delayed(const Duration(milliseconds: 1800));
  await registerDailyFeedBackground();
  await _finishAndroidBoot();
  // 封面磁盘缓存目录要在首帧后尽早解析，之后列表才能同步命中本地文件。
  try {
    await CoverDiskCache.init();
  } catch (_) {}
}

Future<void> _finishAndroidBoot() async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
    return;
  }
  try {
    await initializeVideoCoverExtractor();
  } catch (_) {}
  // Port must exist before any FGS callbacks from subtitle completion.
  try {
    await SubtitleCompletionRuntime.instance.init();
  } catch (_) {}
  // Ask notification / overlay — FGS + 悬浮球 need them on Android 13+.
  try {
    await SubtitleCompletionRuntime.instance.requestPermissions();
  } catch (_) {}
}

Future<void> _configureDesktopWindow() async {
  if (kIsWeb ||
      (defaultTargetPlatform != TargetPlatform.macOS &&
          defaultTargetPlatform != TargetPlatform.windows &&
          defaultTargetPlatform != TargetPlatform.linux)) {
    return;
  }
  await windowManager.ensureInitialized();
  final WindowOptions options = defaultTargetPlatform == TargetPlatform.macOS
      ? const WindowOptions(
          titleBarStyle: TitleBarStyle.hidden,
          windowButtonVisibility: true,
        )
      : const WindowOptions();
  await windowManager.waitUntilReadyToShow(options);
}
