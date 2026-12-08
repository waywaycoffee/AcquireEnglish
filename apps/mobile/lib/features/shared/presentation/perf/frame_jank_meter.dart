import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

/// 轻量帧耗时计量：仅在 `--dart-define=PERF_LOG=true` 或 profile 模式启用，
/// 用 logcat 汇总 build / raster 的 p50 / p95 / 卡顿帧比例，便于定位掉帧。
class FrameJankMeter {
  FrameJankMeter._();

  static const bool _flag = bool.fromEnvironment('PERF_LOG');

  static bool get enabled => _flag || kProfileMode;

  static final List<int> _build = <int>[];
  static final List<int> _raster = <int>[];
  static int _janky = 0;
  static int _frames = 0;
  static int _worstBuild = 0;
  static int _worstRaster = 0;

  static void start() {
    if (!enabled) return;
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
    // ignore: avoid_print
    print('[perf] frame meter started (perfLog=$_flag profile=$kProfileMode)');
  }

  static void _onTimings(List<FrameTiming> timings) {
    for (final FrameTiming t in timings) {
      _frames += 1;
      _build.add(t.buildDuration.inMicroseconds);
      _raster.add(t.rasterDuration.inMicroseconds);
      final int buildUs = t.buildDuration.inMicroseconds;
      final int rasterUs = t.rasterDuration.inMicroseconds;
      if (buildUs > 16000 || rasterUs > 16000) _janky += 1;
      if (buildUs > _worstBuild) _worstBuild = buildUs;
      if (rasterUs > _worstRaster) _worstRaster = rasterUs;
    }
    if (_frames >= 120) _flush();
  }

  static int _pct(List<int> values, double p) {
    final List<int> sorted = List<int>.of(values)..sort();
    final int idx = ((sorted.length - 1) * p).round().clamp(0, sorted.length - 1);
    return sorted[idx];
  }

  static void _flush() {
    final int p50b = _pct(_build, 0.50);
    final int p95b = _pct(_build, 0.95);
    final int p50r = _pct(_raster, 0.50);
    final int p95r = _pct(_raster, 0.95);
    // ignore: avoid_print
    print('[perf] frames=$_frames janky=$_janky '
        '(${(_janky * 100 / _frames).toStringAsFixed(1)}%) '
        'build p50=${p50b ~/ 1000}ms p95=${p95b ~/ 1000}ms max=${_worstBuild ~/ 1000}ms | '
        'raster p50=${p50r ~/ 1000}ms p95=${p95r ~/ 1000}ms max=${_worstRaster ~/ 1000}ms');
    _frames = 0;
    _janky = 0;
    _build.clear();
    _raster.clear();
    _worstBuild = 0;
    _worstRaster = 0;
  }
}
