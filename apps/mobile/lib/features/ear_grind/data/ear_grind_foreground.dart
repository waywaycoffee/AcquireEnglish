import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

/// Keeps media_kit audio alive while the screen is off / locked.
///
/// ## Single-slot FGS note
/// `flutter_foreground_task` exposes **one** process-wide foreground service.
/// `stop()` maps to `FlutterForegroundTask.stopService()`, which is **global** —
/// it stops whichever feature currently holds the slot (磨耳朵 `serviceId` 4202
/// or subtitle fill `4201`). Prefer `stop()` only when `ownsRunningService` is
/// true; otherwise the notification is left for the other owner.
class EarGrindForeground {
  EarGrindForeground._();

  static const int serviceId = 4202;
  static const String _ownerKey = 'ae_fgs_owner';
  static const String _ownerValue = 'ear_grind';
  static const String playRoute = '/ear-grind/play';

  static bool _inited = false;

  /// True only after a successful [startService] from this helper in-process.
  /// Used so [stop] does not tear down an unrelated subtitle/dataSync FGS.
  static bool ownsRunningService = false;

  static const List<NotificationButton> _mediaButtons = <NotificationButton>[
    NotificationButton(id: 'toggle', text: '播放/暂停'),
    NotificationButton(id: 'open', text: '打开'),
  ];

  static Future<void> ensureInit() async {
    if (_inited || kIsWeb || !(Platform.isAndroid || Platform.isIOS)) {
      return;
    }
    FlutterForegroundTask.initCommunicationPort();
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'ear_grind_media',
        channelName: '磨耳朵播放',
        channelDescription: '息屏或锁屏时继续播放导入的音频/视频声音',
        onlyAlertOnce: true,
        showWhen: true,
        // PUBLIC so title/body/buttons remain on the lock screen.
        visibility: NotificationVisibility.VISIBILITY_PUBLIC,
      ),
      iosNotificationOptions: const IOSNotificationOptions(),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.repeat(15000),
        allowWakeLock: true,
      ),
    );
    try {
      FlutterForegroundTask.setOnLockScreenVisibility(true);
    } catch (_) {}
    _inited = true;
  }

  static Future<void> requestPermissions() async {
    if (kIsWeb || !Platform.isAndroid) return;
    await ensureInit();
    try {
      final NotificationPermission p =
          await FlutterForegroundTask.checkNotificationPermission();
      if (p != NotificationPermission.granted) {
        await FlutterForegroundTask.requestNotificationPermission();
      }
    } catch (_) {}
    try {
      if (!await FlutterForegroundTask.isIgnoringBatteryOptimizations) {
        await FlutterForegroundTask.requestIgnoreBatteryOptimization();
      }
    } catch (_) {}
  }

  static Future<void> start({
    required String title,
    required String body,
  }) async {
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) return;
    await ensureInit();
    await requestPermissions();
    final bool running = await FlutterForegroundTask.isRunningService;
    if (running) {
      // Slot already taken (often subtitle fill). Re-badge for media controls
      // so lock-screen / shade stay useful, but do not claim stop ownership.
      await FlutterForegroundTask.updateService(
        notificationTitle: title,
        notificationText: body,
        notificationButtons: _mediaButtons,
        notificationInitialRoute: playRoute,
        callback: earGrindForegroundCallback,
      );
      final String? owner =
          await FlutterForegroundTask.getData<String>(key: _ownerKey);
      if (owner == _ownerValue) {
        ownsRunningService = true;
      }
      return;
    }
    final ServiceRequestResult started =
        await FlutterForegroundTask.startService(
      serviceId: serviceId,
      serviceTypes: const <ForegroundServiceTypes>[
        ForegroundServiceTypes.mediaPlayback,
      ],
      notificationTitle: title,
      notificationText: body,
      notificationButtons: _mediaButtons,
      notificationInitialRoute: playRoute,
      callback: earGrindForegroundCallback,
    );
    if (started is ServiceRequestFailure) {
      debugPrint('ear grind fg start failed: ${started.error}');
      ownsRunningService = false;
      return;
    }
    ownsRunningService = true;
    try {
      await FlutterForegroundTask.saveData(
        key: _ownerKey,
        value: _ownerValue,
      );
    } catch (_) {}
  }

  static Future<void> update({
    required String title,
    required String body,
  }) async {
    if (!await FlutterForegroundTask.isRunningService) return;
    await FlutterForegroundTask.updateService(
      notificationTitle: title,
      notificationText: body,
      notificationButtons: _mediaButtons,
      notificationInitialRoute: playRoute,
    );
  }

  /// Stops the process-wide FGS **only** when this helper started (or still
  /// owns) it. Otherwise no-ops so subtitle/dataSync FGS is not clobbered.
  ///
  /// Callers that must force-clear the slot should use
  /// `FlutterForegroundTask.stopService()` directly and accept the global stop.
  static Future<void> stop() async {
    if (kIsWeb) return;
    try {
      final bool running = await FlutterForegroundTask.isRunningService;
      if (!running) {
        ownsRunningService = false;
        await _clearOwnerMark();
        return;
      }
      final String? owner =
          await FlutterForegroundTask.getData<String>(key: _ownerKey);
      final bool ours = ownsRunningService || owner == _ownerValue;
      if (!ours) {
        debugPrint(
          'ear grind fg stop skipped: FGS owned by ${owner ?? "other"} '
          '(stopService is global)',
        );
        return;
      }
      await FlutterForegroundTask.stopService();
      ownsRunningService = false;
      await _clearOwnerMark();
    } catch (_) {
      ownsRunningService = false;
    }
  }

  static Future<void> _clearOwnerMark() async {
    try {
      final String? owner =
          await FlutterForegroundTask.getData<String>(key: _ownerKey);
      if (owner == _ownerValue) {
        await FlutterForegroundTask.removeData(key: _ownerKey);
      }
    } catch (_) {}
  }
}

@pragma('vm:entry-point')
void earGrindForegroundCallback() {
  FlutterForegroundTask.setTaskHandler(_EarGrindFgHandler());
}

class _EarGrindFgHandler extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {}

  @override
  void onRepeatEvent(DateTime timestamp) {
    // Keep isolate warm; playback lives on the main isolate via media_kit.
  }

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {}

  @override
  void onNotificationButtonPressed(String id) {
    if (id == 'open') {
      FlutterForegroundTask.launchApp(EarGrindForeground.playRoute);
      return;
    }
    FlutterForegroundTask.sendDataToMain(<String, dynamic>{'cmd': id});
  }

  @override
  void onNotificationPressed() {
    FlutterForegroundTask.launchApp(EarGrindForeground.playRoute);
  }
}
