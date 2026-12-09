import 'dart:ui' show FramePhase;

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
  static int? _windowStartUs;
  static int? _lastVsyncUs;
  static int _missedVsync = 0;

  static void start() {
    if (!enabled) return;
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
    // ignore: avoid_print
    print('[perf] frame meter started (perfLog=$_flag profile=$kProfileMode)');
  }

  static void _onTimings(List<FrameTiming> timings) {
    for (final FrameTiming t in timings) {
      final int vsyncUs = t.timestampInMicroseconds(FramePhase.vsyncStart);
      _frames += 1;
      _build.add(t.buildDuration.inMicroseconds);
      _raster.add(t.rasterDuration.inMicroseconds);
      final int buildUs = t.buildDuration.inMicroseconds;
      final int rasterUs = t.rasterDuration.inMicroseconds;
      if (buildUs > 16000 || rasterUs > 16000) _janky += 1;
      if (buildUs > _worstBuild) _worstBuild = buildUs;
      if (rasterUs > _worstRaster) _worstRaster = rasterUs;
      _windowStartUs ??= vsyncUs;
      final int? last = _lastVsyncUs;
      if (last != null && vsyncUs > last) {
        // 61Hz/120Hz 设备按 16.67ms 为一帧下限估算漏掉的 vsync 次数。
        final int gapUs = vsyncUs - last;
        final int slots = (gapUs / 16667.0).round();
        if (slots > 1) _missedVsync += slots - 1;
      }
      _lastVsyncUs = vsyncUs;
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
    final int windowUs =
        (_lastVsyncUs ?? 0) - (_windowStartUs ?? 0);
    final double fps = windowUs > 0 ? (_frames * 1e6 / windowUs) : 0;
    // ignore: avoid_print
    print('[perf] frames=$_frames fps=${fps.toStringAsFixed(1)} '
        'missedVsync=$_missedVsync '
        'janky=$_janky (${(_frames == 0 ? 0 : _janky * 100 / _frames).toStringAsFixed(1)}%) '
        'build p50=${p50b ~/ 1000}ms p95=${p95b ~/ 1000}ms max=${_worstBuild ~/ 1000}ms | '
        'raster p50=${p50r ~/ 1000}ms p95=${p95r ~/ 1000}ms max=${_worstRaster ~/ 1000}ms');
    _frames = 0;
    _janky = 0;
    _build.clear();
    _raster.clear();
    _worstBuild = 0;
    _worstRaster = 0;
    _windowStartUs = null;
    _missedVsync = 0;
  }
}
