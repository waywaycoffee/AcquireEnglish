import 'dart:io';

import 'frame_jank_meter.dart';

/// 真机 A/B 开关：不重新打包也能关掉某一块，用来判断"卡顿来自哪一段"。
///
/// 只在 `PERF_LOG` / profile 下读文件（正式包零开销、零副作用）：
/// ```
/// adb shell "echo cover=off > /sdcard/Android/data/com.acquire.english/files/perf/ab.txt"
/// adb shell am force-stop com.acquire.english
/// ```
/// 目前支持：
/// - `cover=off`：所有 `CoverImage` 不解析图片，只画灰块（验证图片解码/IO 嫌疑）
/// - `today.covers=off`：首页/看看「Reading covers」整行不构建
/// - `watch.sections=off`：看看只保留顶栏与频道条
class PerfAb {
  PerfAb._();

  static Map<String, String>? _cache;

  static Map<String, String> get _map {
    final Map<String, String>? cached = _cache;
    if (cached != null) return cached;
    final Map<String, String> parsed = <String, String>{};
    if (FrameJankMeter.enabled) {
      try {
        final File file = File(
          '/sdcard/Android/data/com.acquire.english/files/perf/ab.txt',
        );
        if (file.existsSync()) {
          for (final String line in file.readAsLinesSync()) {
            final String text = line.trim();
            if (text.isEmpty || text.startsWith('#')) continue;
            final int eq = text.indexOf('=');
            if (eq <= 0) continue;
            parsed[text.substring(0, eq).trim()] =
                text.substring(eq + 1).trim();
          }
        }
      } catch (_) {
        // 读不到就当全开。
      }
    }
    _cache = parsed;
    return parsed;
  }

  static bool isOff(String key) =>
      _map[key] == 'off' || _map['all'] == 'off';
}
