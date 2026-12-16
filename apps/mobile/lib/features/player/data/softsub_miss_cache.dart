import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// 远程字幕（OSS `/media/...`）缺失的跨会话负缓存。
///
/// 背景：B 站视频的字幕回退会去 OSS 取 `subtitles/bilibili/<BV>/<en|zh>.srt`，
/// 而大部分 BV 在 OSS 上并没有这两个文件。旧实现只在 `Documents/bilibili/`
/// 下写 `.miss` 标记，实测仍有同一 BV 在一次会话里被反复探测（每次打开视频
/// 都打一对 GET，一天近万次 404）。
///
/// 这里把"确认不存在"的记录放到 appSupport 目录下的一个 JSON 文件里：
/// - 与课程/文档目录结构无关，任何调用方共用一份；
/// - 进程内先查内存，避免每帧都读盘；
/// - TTL 内直接跳过网络，过期后允许重新探测一次（内容补齐后能自愈）。
class SoftsubMissCache {
  const SoftsubMissCache._();

  /// 缺失记忆的有效期。素材补齐后最多这么久就会重新探测。
  static const Duration ttl = Duration(hours: 72);

  static const String _fileName = 'softsub_miss_cache.json';

  static Map<String, DateTime>? _memory;
  static Future<Map<String, DateTime>>? _loading;
  static Directory? _dirOverride;

  /// 测试注入：指定缓存目录，避免依赖 path_provider 插件。
  @visibleForTesting
  static void debugOverrideDirectory(Directory? dir) {
    _dirOverride = dir;
    _memory = null;
    _loading = null;
  }

  /// 测试注入：替换"当前时间"，用于验证过期行为。
  @visibleForTesting
  static DateTime Function() debugNow = DateTime.now;

  /// TTL 内确认过缺失时返回 true，调用方应跳过网络请求。
  static Future<bool> isFresh(String relPath) async {
    final String key = relPath.trim();
    if (key.isEmpty) {
      return false;
    }
    final Map<String, DateTime> entries = await _entries();
    final DateTime? at = entries[key];
    if (at == null) {
      return false;
    }
    final DateTime now = debugNow();
    final Duration age = now.difference(at);
    if (age.isNegative || age >= ttl) {
      entries.remove(key);
      return false;
    }
    return true;
  }

  /// 记录一次"确认不存在"。
  static Future<void> remember(String relPath) async {
    final String key = relPath.trim();
    if (key.isEmpty) {
      return;
    }
    final Map<String, DateTime> entries = await _entries();
    entries[key] = debugNow();
    await _persist(entries);
  }

  /// 清空全部记录（调试/测试用）。
  @visibleForTesting
  static Future<void> debugClear() async {
    _memory = <String, DateTime>{};
    final File file = await _file();
    try {
      if (file.existsSync()) {
        file.deleteSync();
      }
    } catch (error) {
      debugPrint('[softsub-miss] clear failed: $error');
    }
  }

  static Future<Map<String, DateTime>> _entries() {
    final Map<String, DateTime>? ready = _memory;
    if (ready != null) {
      return Future<Map<String, DateTime>>.value(ready);
    }
    return _loading ??= _load().whenComplete(() => _loading = null);
  }

  static Future<Map<String, DateTime>> _load() async {
    final Map<String, DateTime> entries = <String, DateTime>{};
    try {
      final File file = await _file();
      if (file.existsSync()) {
        final Object? decoded = jsonDecode(await file.readAsString());
        if (decoded is Map) {
          decoded.forEach((Object? k, Object? v) {
            final int? ms = v is int ? v : int.tryParse('$v');
            if (k is String && ms != null) {
              entries[k] = DateTime.fromMillisecondsSinceEpoch(ms);
            }
          });
        }
      }
    } catch (error) {
      debugPrint('[softsub-miss] load failed: $error');
    }
    _memory = entries;
    return entries;
  }

  static Future<void> _persist(Map<String, DateTime> entries) async {
    _memory = entries;
    try {
      final DateTime cutoff = debugNow().subtract(ttl);
      final Map<String, int> payload = <String, int>{};
      entries.forEach((String key, DateTime at) {
        if (at.isAfter(cutoff)) {
          payload[key] = at.millisecondsSinceEpoch;
        }
      });
      final File file = await _file();
      file.parent.createSync(recursive: true);
      File('${file.path}.tmp')
        ..writeAsStringSync(jsonEncode(payload), flush: true)
        ..renameSync(file.path);
    } catch (error) {
      debugPrint('[softsub-miss] persist failed: $error');
    }
  }

  static Future<File> _file() async {
    final Directory? override = _dirOverride;
    final Directory dir =
        override ?? await getApplicationSupportDirectory();
    return File('${dir.path}${Platform.pathSeparator}$_fileName');
  }
}
