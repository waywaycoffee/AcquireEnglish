import 'dart:async';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// 绘本页图磁盘缓存。
///
/// RAZ 单页图约 1111x1717 / 300KB 以上，一本书 11~12 页就是 4MB 左右。
/// 原来每次打开都靠 `Image.network` 现拉：冷启动要等首张、翻页要等下一张，
/// 网络一般时整本就是"打开很慢"的观感。这里把页图按 URL 哈希落到
/// `<appSupport>/tap_page_cache/`，第二次打开直接读盘，翻页也不再走网络。
///
/// 约束：
/// - 只缓存远程 http/https 资源；
/// - 单文件超过 [_kMaxBytes]（4MB）不落盘，避免异常大图吃空间；
/// - 文件数超过 [_kMaxFiles] 时按修改时间删最旧，容量有界。
class TapPageImageCache {
  const TapPageImageCache._();

  static const int _kMaxBytes = 4 << 20;
  static const int _kMaxFiles = 900;

  static Directory? _dir;
  static Future<Directory>? _dirFuture;
  static final Map<String, Future<File?>> _inflight = <String, Future<File?>>{};

  /// 测试注入用：指定缓存目录，避免依赖 path_provider 插件。
  @visibleForTesting
  static void debugOverrideDirectory(Directory? dir) {
    _dir = dir;
    _dirFuture = dir == null ? null : Future<Directory>.value(dir);
  }

  static Future<Directory> _directory() {
    final Directory? ready = _dir;
    if (ready != null) return Future<Directory>.value(ready);
    return _dirFuture ??= _resolveDirectory();
  }

  static Future<Directory> _resolveDirectory() async {
    final Directory support = await getApplicationSupportDirectory();
    final Directory dir = Directory('${support.path}/tap_page_cache');
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    _dir = dir;
    return dir;
  }

  static String _keyFor(String url) => sha1.convert(url.codeUnits).toString();

  /// 本地文件（已缓存）或 null。
  static Future<File?> cached(String url) async {
    if (!_isRemote(url)) return null;
    try {
      final Directory dir = await _directory();
      final File file = File('${dir.path}/${_keyFor(url)}.img');
      return file.existsSync() ? file : null;
    } catch (error) {
      debugPrint('[tapimg] cache probe failed: $error');
      return null;
    }
  }

  /// 返回本地文件；没有则下载一次后落盘。失败返回 null（调用方回退网络图）。
  static Future<File?> fileFor(String url) {
    if (!_isRemote(url)) return Future<File?>.value();
    return _inflight[url] ??= _resolve(url).whenComplete(() {
      _inflight.remove(url);
    });
  }

  /// 预下载（打开书时先热首几张），不关心结果。
  static void warm(String url) {
    if (!_isRemote(url)) return;
    unawaited(fileFor(url).catchError((Object _) => null));
  }

  static Future<File?> _resolve(String url) async {
    final File? hit = await cached(url);
    if (hit != null) return hit;
    HttpClient? client;
    File? pending;
    try {
      final Directory dir = await _directory();
      client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
      // A single deadline covers DNS, headers and slow or stalled bodies.
      final List<int>? bytes = await _download(
        client,
        url,
      ).timeout(const Duration(seconds: 12));
      if (bytes == null) return null;
      final File file = File('${dir.path}/${_keyFor(url)}.img');
      pending = File(
        '${file.path}.${DateTime.now().microsecondsSinceEpoch}.part',
      );
      await pending.writeAsBytes(bytes);
      await pending.rename(file.path);
      pending = null;
      unawaited(_evictIfNeeded(dir));
      return file;
    } catch (error) {
      debugPrint('[tapimg] download failed: ${error.runtimeType}');
      return null;
    } finally {
      client?.close(force: true);
      if (pending != null) {
        try {
          await pending.delete();
        } on FileSystemException {
          // The temporary file may never have been created.
        }
      }
    }
  }

  static Future<List<int>?> _download(HttpClient client, String url) async {
    final HttpClientRequest request = await client.getUrl(Uri.parse(url));
    final HttpClientResponse response = await request.close();
    if (response.statusCode != HttpStatus.ok ||
        response.contentLength > _kMaxBytes) {
      return null;
    }
    final BytesBuilder buffer = BytesBuilder(copy: false);
    await for (final List<int> chunk in response) {
      if (buffer.length + chunk.length > _kMaxBytes) return null;
      buffer.add(chunk);
    }
    final List<int> bytes = buffer.takeBytes();
    // Proxies sometimes return an HTML or JSON error with HTTP 200.
    // Accept binary page images even when served as application/octet-stream.
    return switch (bytes) {
      [0xff, 0xd8, 0xff, ...] || // JPEG
      [0x89, 0x50, 0x4e, 0x47, ...] || // PNG
      [0x47, 0x49, 0x46, 0x38, ...] || // GIF
      [0x42, 0x4d, ...] || // BMP
      [
        0x52,
        0x49,
        0x46,
        0x46,
        _,
        _,
        _,
        _,
        0x57,
        0x45,
        0x42,
        0x50,
        ...,
      ] || // WebP
      [_, _, _, _, 0x66, 0x74, 0x79, 0x70, ...] => bytes, // AVIF / HEIF
      _ => null,
    };
  }

  static Future<void> _evictIfNeeded(Directory dir) async {
    try {
      final List<File> files = dir
          .listSync()
          .whereType<File>()
          .where((File file) => file.path.endsWith('.img'))
          .toList(growable: false);
      if (files.length <= _kMaxFiles) return;
      final List<File> sorted = files
        ..sort(
          (File a, File b) =>
              a.statSync().modified.compareTo(b.statSync().modified),
        );
      final int drop = sorted.length - _kMaxFiles;
      for (int i = 0; i < drop; i++) {
        try {
          sorted[i].deleteSync();
        } catch (_) {
          // 并发删除/占用忽略
        }
      }
    } catch (error) {
      debugPrint('[tapimg] evict failed: $error');
    }
  }

  static bool _isRemote(String url) =>
      url.startsWith('http://') || url.startsWith('https://');
}
