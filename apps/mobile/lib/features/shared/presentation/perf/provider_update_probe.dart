import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'frame_jank_meter.dart';

/// 只在 PERF_LOG 构建里挂上的诊断探针：统计每一秒内哪些 Riverpod provider
/// 真正在发通知，用来回答「这张卡片为什么会被反复重建」。
///
/// 统计结果以 `[perf] prov` 单行落盘（每秒一行，按次数降序取前 8 个），
/// 官方包里这个类不会被实例化。
base class ProviderUpdateProbe extends ProviderObserver {
  ProviderUpdateProbe() {
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _flush());
  }

  Timer? _timer;
  final Map<String, int> _counts = <String, int>{};
  int _total = 0;

  static String _label(ProviderObserverContext ctx) {
    // 不带泛型参数就只剩 "Provider"/"NotifierProvider"，看不出是谁，
    // 所以保留完整类型参数，例如 Provider<List<ReviewSource>>。
    final String raw = ctx.provider.name ?? ctx.provider.toString();
    return raw.length > 64 ? raw.substring(0, 64) : raw;
  }

  @override
  void didAddProvider(
    ProviderObserverContext context,
    Object? value,
  ) {
    // 全量重建（autoDispose 抖动）不会走 didUpdate，单独记一笔。
    final String label = _label(context);
    _adds[label] = (_adds[label] ?? 0) + 1;
  }

  final Map<String, int> _adds = <String, int>{};

  /// 只给少数关键 Notifier 打调用栈，用来看"是谁在改状态"。
  static const Set<String> _tracePrefixes = <String>{
    'NotifierProvider<LibraryCatalogNotifier',
    'NotifierProvider<WordBookNotifier',
  };
  final Map<String, int> _traced = <String, int>{};

  @override
  void didUpdateProvider(
    ProviderObserverContext context,
    Object? previousValue,
    Object? newValue,
  ) {
    final String label = _label(context);
    _counts[label] = (_counts[label] ?? 0) + 1;
    _total++;
    if (!FrameJankMeter.enabled) return;
    for (final String prefix in _tracePrefixes) {
      if (!label.startsWith(prefix)) continue;
      final int n = _traced[label] ?? 0;
      if (n >= 6) break;
      _traced[label] = n + 1;
      final List<String> frames = StackTrace.current
          .toString()
          .split('\n')
          .where((String line) => line.contains('package:'))
          .take(4)
          .map((String line) => line.trim().replaceAll('#', ''))
          .toList(growable: false);
      FrameJankMeter.note('write $label | ${frames.join(' | ')}');
      break;
    }
  }

  void _flush() {
    if (!FrameJankMeter.enabled) return;
    final List<MapEntry<String, int>> entries = _counts.entries.toList()
      ..sort((MapEntry<String, int> a, MapEntry<String, int> b) =>
          b.value.compareTo(a.value));
    final String detail = entries
        .take(10)
        .map((MapEntry<String, int> e) => '${e.key}=${e.value}')
        .join(' ');
    final String adds = _adds.entries
        .take(6)
        .map((MapEntry<String, int> e) => '${e.key}+${e.value}')
        .join(' ');
    FrameJankMeter.note('prov total=$_total ${detail.isEmpty ? "-" : detail}'
        '${adds.isEmpty ? "" : " | adds $adds"}');
    _adds.clear();
    _counts.clear();
    _total = 0;
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
  }
}

/// 生产构建返回空列表，探针不参与。
List<ProviderObserver> perfProviderObservers() {
  if (!FrameJankMeter.enabled) return const <ProviderObserver>[];
  return <ProviderObserver>[ProviderUpdateProbe()];
}
