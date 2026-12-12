import 'dart:async';

import 'frame_jank_meter.dart';

/// UI 心跳看门狗：定位「点一下卡 5 秒」这类同步阻塞。
///
/// 原理：UI isolate 上每 200ms 打一次心跳；如果两次心跳之间超过 800ms，
/// 说明这期间 UI 线程被同步代码占住，写一行
/// `[perf] uistall 5373ms last=player.resolve` 落盘。
/// `last` 是最后一次 [mark] 打下的阶段标记，用来把卡死切到某一段。
///
/// 只在 PERF_LOG / profile 下启动，release 正式包零开销。
class UiStallWatchdog {
  UiStallWatchdog._();

  /// 当前阶段。调用点在真正可能同步阻塞的地方前后各打一次。
  static String phase = 'boot';

  /// 距上次心跳超过这个值就认为 UI 被阻塞。
  static const int _thresholdUs = 800 * 1000;

  static const Duration _tick = Duration(milliseconds: 200);

  static Timer? _timer;
  static int _lastUs = 0;

  static void mark(String name) {
    if (!FrameJankMeter.enabled) return;
    phase = name;
    // 无论有没有卡死都留一条时间线，便于事后算相邻阶段之间的耗时。
    FrameJankMeter.note('phase $name');
  }

  static void start() {
    if (!FrameJankMeter.enabled) return;
    _timer?.cancel();
    _lastUs = DateTime.now().microsecondsSinceEpoch;
    _timer = Timer.periodic(_tick, (_) {
      final int now = DateTime.now().microsecondsSinceEpoch;
      final int gap = now - _lastUs;
      _lastUs = now;
      if (gap > _thresholdUs) {
        FrameJankMeter.note('uistall ${(gap / 1000).round()}ms last=$phase');
      }
    });
  }

  static void stop() {
    _timer?.cancel();
    _timer = null;
  }
}
