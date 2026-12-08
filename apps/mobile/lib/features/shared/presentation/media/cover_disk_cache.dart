import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:path_provider/path_provider.dart';

/// 封面磁盘缓存。
///
/// 竞品（小鹦看看）的"打开就全出来"来自把条目固定的封面提前落盘，打开时读磁盘
/// 而不是逐张发请求。这里做同一件事：封面首次下载后按 URL 哈希写入
/// `<appSupport>/cover_cache/`，之后任何页面都用 `Image.file` 直读。
///
/// 设计约束：
/// - 只缓存远程图（http/https），本地 asset/文件路径不进来；
/// - 单张超过 [_kMaxBytes] 的图直接放弃缓存，避免大图把空间吃掉；
/// - 缓存目录超过 [_kMaxFiles] 时按修改时间删最旧，保持有界。
class CoverDiskCache {
  CoverDiskCache._();

  static const int _kMaxBytes = 2 << 20;
  static const int _kMaxFiles = 1200;

  static Directory? _dir;
  static Future<Directory>? _dirFuture;
  static final Set<String> _inflight = <String>{};
  static final Set<String> _failed = <String>{};

  /// 启动后调用一次，解析缓存目录；解析完成后 [cachedFile] 才能同步命中。
  static Future<void> init() async {
    await _directory();
  }

  static Future<Directory> _directory() {
    final Directory? ready = _dir;
    if (ready != null) return Future<Directory>.value(ready);
    return _dirFuture ??= _resolveDirectory();
  }

  static Future<Directory> _resolveDirectory() async {
    try {
      final Directory support = await getApplicationSupportDirectory();
      final Directory dir = Directory('${support.path}/cover_cache');
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
      _dir = dir;
      return dir;
    } catch (error) {
      debugPrint('[covercache] dir unavailable: $error');
      return Directory.systemTemp;
    }
  }

  static String _fileNameFor(String url) {
    final String digest = md5.convert(utf8.encode(url)).toString();
    return '$digest.img';
  }

  /// 同步查询是否已有缓存文件；目录未解析完成时返回 null。
  static File? cachedFile(String url) {
    final Directory? dir = _dir;
    if (dir == null) return null;
    final File file = File('${dir.path}/${_fileNameFor(url)}');
    return file.existsSync() ? file : null;
  }

  /// 确保该 URL 的封面已落盘，返回本地文件；失败返回 null。
  static Future<File?> ensure(String url, {Map<String, String>? headers}) {
    final File? hit = cachedFile(url);
    if (hit != null) return Future<File?>.value(hit);
    if (_failed.contains(url)) return Future<File?>.value(null);
    if (!_inflight.add(url)) return Future<File?>.value(null);
    return _download(url, headers).whenComplete(() => _inflight.remove(url));
  }

  static Future<File?> _download(String url, Map<String, String>? headers) async {
    final Directory dir = await _directory();
    final File target = File('${dir.path}/${_fileNameFor(url)}');
    final File tmp = File('${target.path}.part');
    HttpClient? client;
    try {
      client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
      final HttpClientRequest request = await client.getUrl(Uri.parse(url));
      headers?.forEach(request.headers.set);
      final HttpClientResponse response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        _failed.add(url);
        return null;
      }
      final int length = response.contentLength;
      if (length > _kMaxBytes) {
        await response.drain<void>();
        _failed.add(url);
        return null;
      }
      final BytesBuilder builder = BytesBuilder(copy: false);
      await for (final List<int> chunk in response) {
        builder.add(chunk);
        if (builder.length > _kMaxBytes) {
          _failed.add(url);
          return null;
        }
      }
      final List<int> bytes = builder.takeBytes();
      if (bytes.isEmpty) {
        _failed.add(url);
        return null;
      }
      await tmp.writeAsBytes(bytes, flush: true);
      final File saved = await tmp.rename(target.path);
      unawaited(_trim(dir));
      return saved;
    } catch (error) {
      debugPrint('[covercache] download failed: $error');
      _failed.add(url);
      try {
        if (tmp.existsSync()) tmp.deleteSync();
      } catch (_) {}
      return null;
    } finally {
      client?.close(force: true);
    }
  }

  /// 预热一批封面：并发受控，失败忽略。用于首帧后补齐可见/整页封面。
  static Future<void> prewarm(
    Iterable<String> urls, {
    int concurrency = 4,
    Map<String, String>? headers,
  }) async {
    final List<String> pending = <String>[];
    for (final String url in urls) {
      if (url.isEmpty || !_isRemote(url)) continue;
      if (cachedFile(url) != null || _inflight.contains(url)) continue;
      if (_failed.contains(url)) continue;
      pending.add(url);
    }
    if (pending.isEmpty) return;
    final int lanes = concurrency.clamp(1, 8);
    int index = 0;
    Future<void> worker() async {
      while (index < pending.length) {
        final String url = pending[index++];
        await ensure(url, headers: headers);
      }
    }

    await Future.wait(List<Future<void>>.generate(lanes, (_) => worker()));
  }

  static bool _isRemote(String url) =>
      url.startsWith('http://') || url.startsWith('https://');

  static Future<void> _trim(Directory dir) async {
    try {
      final List<File> files = dir
          .listSync()
          .whereType<File>()
          .where((File f) => f.path.endsWith('.img'))
          .toList();
      if (files.length <= _kMaxFiles) return;
      files.sort(
        (File a, File b) =>
            a.statSync().modified.compareTo(b.statSync().modified),
      );
      for (final File file in files.take(files.length - _kMaxFiles)) {
        try {
          file.deleteSync();
        } catch (_) {}
      }
    } catch (_) {}
  }

  /// 暴露给测试/诊断：当前缓存条目数。
  @visibleForTesting
  static int cachedCount() {
    final Directory? dir = _dir;
    if (dir == null) return 0;
    return dir.listSync().whereType<File>().where(
          (File f) => f.path.endsWith('.img'),
        ).length;
  }

  /// 让 `Image.file` 使用同一份解码尺寸上限。
  static ImageProvider<Object> provider(File file, int decodeSize) {
    return ResizeImage(
      FileImage(file),
      width: decodeSize,
      height: decodeSize,
      policy: ResizeImagePolicy.fit,
    );
  }
}
