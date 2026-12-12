import 'dart:async';
import 'dart:developer' as dev;
import 'dart:io';
import 'dart:ui' show FramePhase;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:path_provider/path_provider.dart';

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

  static File? _sink;

  static void start() {
    // release 构建里 `print` / `developer.log` 常常进不了 logcat，
    // 所以除了 log 还写一份到应用外部目录，`adb pull` 即可取回数据。
    _openSink().then((_) => _emit(
        '[perf] meter enabled=$enabled perfLog=$_flag profile=$kProfileMode'));
    if (!enabled) return;
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
    // 只有帧数达到阈值才落盘会丢掉"短暂交互"（切页、点按钮）的数据，
    // 补一个 2 秒定时 flush，保证低帧场景也有记录。
    Timer.periodic(const Duration(seconds: 2), (_) {
      if (_frames > 0) _flush();
    });
  }

  static Future<void> _openSink() async {
    try {
      final Directory? ext = await getExternalStorageDirectory();
      final Directory base = ext ?? await getApplicationSupportDirectory();
      final Directory dir = Directory('${base.path}/perf');
      await dir.create(recursive: true);
      _sink = File('${dir.path}/frame.log');
      await _sink!.writeAsString(
          '--- session ${DateTime.now().toIso8601String()} ---\n',
          mode: FileMode.append);
    } catch (_) {
      _sink = null;
    }
  }

  /// 串行化落盘：之前每条都直接 unawaited 写，多个来源同时写会互相撕行
  /// （实测出现过 `phase open.mpvOpen` 与帧行碎片混在一起的半行），
  /// 关键阶段行因此可能丢失。这里改成排队写，保证每行完整。
  static Future<void> _writeChain = Future<void>.value();

  static void _emit(String message) {
    dev.log(message, name: 'perf');
    final File? sink = _sink;
    if (sink == null) return;
    final String stamp = DateTime.now().toIso8601String().substring(11, 23);
    final String line = '$stamp $message\n';
    _writeChain = _writeChain.then((_) {
      return sink
          .writeAsString(line, mode: FileMode.append, flush: false)
          .catchError((Object _) => sink);
    });
  }

  // ---- 单次交互（tx）窗口 ----
  // 后台轮询式的 2 秒窗口会把"点一下按钮"这种短暂交互抹平，这里给具体交互
  // （侧栏收起/展开）单独开窗：只统这次交互触发的帧，附带期间的布局次数。

  static String? _txName;
  static int _txFrames = 0;
  static int _txJanky = 0;
  static int _txLayouts = 0;
  static final List<int> _txBuild = <int>[];
  static final List<int> _txRaster = <int>[];
  static int _txWorstBuild = 0;
  static int _txWorstRaster = 0;
  static Timer? _txTimer;
  static int _txStartUs = 0;
  static int _txWindowUs = 0;
  /// 帧时间戳（vsync）与本地墙钟的固定差值，用于把"点击时刻"换算到帧时钟。
  /// vsync 时间戳并不是 epoch 基准，所以每次收到一批帧都重新标定一次。
  static int _vsyncWallOffsetUs = 0;
  // 帧间隔（相邻 post-frame 的时间差）：不依赖 vsync 时钟基准，用来直接反映
  // "这一下卡不卡"——间隔超过一帧（16.7ms）就说明那一帧被拖长了。
  static final List<int> _txIntervals = <int>[];
  static int _txLastTsUs = 0;
  static DateTime? _txDeadline;

  /// 开始统计一次交互，[window] 内（默认 600ms）到达的帧都算进来。
  static void beginTx(String name,
      {Duration window = const Duration(milliseconds: 600)}) {
    if (!enabled) return;
    _txTimer?.cancel();
    _txName = name;
    _txFrames = 0;
    _txJanky = 0;
    _txLayouts = 0;
    _txBuild.clear();
    _txRaster.clear();
    _txWorstBuild = 0;
    _txWorstRaster = 0;
    _txStartUs = DateTime.now().microsecondsSinceEpoch - _vsyncWallOffsetUs;
    _txIntervals.clear();
    _txLastTsUs = 0;
    _txDeadline = DateTime.now().add(window);
    SchedulerBinding.instance.addPostFrameCallback(_txTick);
    _txWindowUs = window.inMicroseconds;
    // FrameTiming 是批量上报的（Flutter 最多约 1 秒一批），所以要等一批到达后
    // 再按 vsync 时间戳归集，不能按"到达时刻"算。
    _txTimer = Timer(window + const Duration(milliseconds: 1300), _flushTx);
  }

  /// 统计交互窗口内的布局次数（`RenderBox.performLayout` 命中数）。
  /// 这是这次优化真正要压下去的指标：旧实现每帧都会重排整页。
  static void countLayout() {
    if (_txName == null) return;
    _txLayouts += 1;
  }

  /// 记录一次子树重排的实际耗时；超过阈值才落盘，用来区分"重排慢"还是
  /// "重排之外还有别的重活"。
  static void layoutCost(String name, int microseconds) {
    if (!enabled) return;
    span('layout.$name', microseconds);
  }

  static void _txFrame(int buildUs, int rasterUs, int vsyncUs) {
    if (_txName == null) return;
    // 只归集这次交互窗口内 vsync 的帧。
    if (vsyncUs < _txStartUs ||
        vsyncUs > _txStartUs + _txWindowUs + 20000) {
      return;
    }
    _txFrames += 1;
    _txBuild.add(buildUs);
    _txRaster.add(rasterUs);
    if (buildUs > 16000 || rasterUs > 16000) _txJanky += 1;
    if (buildUs > _txWorstBuild) _txWorstBuild = buildUs;
    if (rasterUs > _txWorstRaster) _txWorstRaster = rasterUs;
  }

  /// 逐帧记录时间戳差；过了窗口就落盘，不再续约，避免常驻回调。
  static void _txTick(Duration _) {
    if (_txName == null) return;
    final int tsUs =
        SchedulerBinding.instance.currentFrameTimeStamp.inMicroseconds;
    if (_txLastTsUs != 0) {
      final int delta = tsUs - _txLastTsUs;
      if (delta > 0 && delta < 400000) _txIntervals.add(delta);
    }
    _txLastTsUs = tsUs;
    final DateTime? deadline = _txDeadline;
    if (deadline != null && DateTime.now().isAfter(deadline)) {
      _flushTx();
      return;
    }
    SchedulerBinding.instance.addPostFrameCallback(_txTick);
  }

  static String _ms(int us) => (us / 1000).toStringAsFixed(1);

  static void _flushTx() {
    final String? name = _txName;
    if (name == null) return;
    _txTimer?.cancel();
    _txTimer = null;
    final int p50b = _txBuild.isEmpty ? 0 : _pct(_txBuild, 0.50);
    final int p95b = _txBuild.isEmpty ? 0 : _pct(_txBuild, 0.95);
    final int p50r = _txRaster.isEmpty ? 0 : _pct(_txRaster, 0.50);
    final int p95r = _txRaster.isEmpty ? 0 : _pct(_txRaster, 0.95);
    final int p50i = _txIntervals.isEmpty ? 0 : _pct(_txIntervals, 0.50);
    final int p95i = _txIntervals.isEmpty ? 0 : _pct(_txIntervals, 0.95);
    final int maxI =
        _txIntervals.isEmpty ? 0 : _txIntervals.reduce((int a, int b) => a > b ? a : b);
    final int slow = _txIntervals.where((int v) => v > 16700).length;
    final int verySlow = _txIntervals.where((int v) => v > 33400).length;
    _emit('[perf] tx $name frames=$_txFrames intervals=${_txIntervals.length} '
        'iv p50=${_ms(p50i)} p95=${_ms(p95i)} max=${_ms(maxI)} '
        'slow=$slow verySlow=$verySlow layouts=$_txLayouts '
        'janky=$_txJanky '
        'build p50=${_ms(p50b)} p95=${_ms(p95b)} max=${_ms(_txWorstBuild)} '
        'raster p50=${_ms(p50r)} p95=${_ms(p95r)} max=${_ms(_txWorstRaster)} '
        '(ms)');
    _txName = null;
    _txFrames = 0;
    _txJanky = 0;
    _txLayouts = 0;
    _txBuild.clear();
    _txRaster.clear();
    _txWorstBuild = 0;
    _txWorstRaster = 0;
    _txIntervals.clear();
    _txLastTsUs = 0;
    _txDeadline = null;
  }

  static void _onTimings(List<FrameTiming> timings) {
    for (final FrameTiming t in timings) {
      final int vsyncUs = t.timestampInMicroseconds(FramePhase.vsyncStart);
      final int? prev = _lastVsyncUs;
      // 前后台切换、页面暂停会让帧序列出现几百毫秒以上的断档，
      // 这段时间没有帧不等于掉帧，直接开新窗口，避免 fps 被空闲时间稀释。
      if (prev != null && vsyncUs - prev > 500000) {
        _resetWindow(vsyncUs);
      }
      _frames += 1;
      _build.add(t.buildDuration.inMicroseconds);
      _raster.add(t.rasterDuration.inMicroseconds);
      final int buildUs = t.buildDuration.inMicroseconds;
      final int rasterUs = t.rasterDuration.inMicroseconds;
      if (buildUs > 16000 || rasterUs > 16000) _janky += 1;
      _txFrame(buildUs, rasterUs, vsyncUs);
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
    // 标定帧时钟 → 墙钟的偏移（取本批最后一帧），供交互窗口对齐。
    final int wallUs = DateTime.now().microsecondsSinceEpoch;
    if (_lastVsyncUs != null && _lastVsyncUs! > 0) {
      final int offset = wallUs - _lastVsyncUs!;
      // Android 上 vsync 时间戳是开机后的单调时钟（不是 epoch），差值可达
      // 10^15 微秒量级，所以这里不做上限假设，只要不是负数就采用。
      if (offset >= 0) _vsyncWallOffsetUs = offset;
    }
  }

  static void _resetWindow(int vsyncUs) {
    _frames = 0;
    _janky = 0;
    _build.clear();
    _raster.clear();
    _worstBuild = 0;
    _worstRaster = 0;
    _missedVsync = 0;
    _windowStartUs = vsyncUs;
    _lastVsyncUs = vsyncUs;
  }

  /// 记录一段同步耗时（build 内的重活）。超过 [_spanFloorUs] 才落盘，
  /// 用来把"哪一段代码吃掉了这一帧"从猜测变成数字。
  static const int _spanFloorUs = 8000;

  static void span(String name, int microseconds) {
    if (!enabled || microseconds < _spanFloorUs) return;
    _emit('[perf] span $name=${microseconds ~/ 1000}ms');
  }

  /// 直接写一行 perf 记录（用于 UI 心跳/卡死看门狗这类非区间事件）。
  static void note(String message) {
    if (!enabled) return;
    _emit('[perf] $message');
  }

  static final Map<String, int> _accumUs = <String, int>{};
  static final Map<String, int> _accumN = <String, int>{};

  /// 累计型计时：同一窗口内被调用多次（如字幕列表每行各一次）时，按名字
  /// 累加总耗时与次数，随窗口一起落盘，避免单次低于门槛就完全看不见。
  static void spanAccum(String name, int microseconds) {
    if (!enabled) return;
    _accumUs[name] = (_accumUs[name] ?? 0) + microseconds;
    _accumN[name] = (_accumN[name] ?? 0) + 1;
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
    _emit('[perf] frames=$_frames fps=${fps.toStringAsFixed(1)} '
        'missedVsync=$_missedVsync '
        'janky=$_janky (${(_frames == 0 ? 0 : _janky * 100 / _frames).toStringAsFixed(1)}%) '
        'build p50=${p50b ~/ 1000}ms p95=${p95b ~/ 1000}ms max=${_worstBuild ~/ 1000}ms | '
        'raster p50=${p50r ~/ 1000}ms p95=${p95r ~/ 1000}ms max=${_worstRaster ~/ 1000}ms');
    if (_accumUs.isNotEmpty) {
      final List<String> parts = <String>[];
      for (final MapEntry<String, int> e in _accumUs.entries) {
        parts.add(
          '${e.key}=${e.value ~/ 1000}ms/${_accumN[e.key] ?? 0}',
        );
      }
      _emit('[perf] acc ${parts.join(' ')}');
      _accumUs.clear();
      _accumN.clear();
    }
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
