import 'dart:io';

import 'package:common_learn_english/features/reading/data/tap_page_image_cache.dart';
import 'package:flutter_test/flutter_test.dart';

/// 绘本页图缓存的核心行为：下载一次后走磁盘，重复调用不再发请求。
void main() {
  late HttpServer server;
  late Directory cacheDir;
  int hits = 0;
  // 下载侧按魔数校验图片（挡代理返回的 HTML 错误页），所以夹具必须是真 JPEG 头。
  final List<int> body = <int>[
    0xff,
    0xd8,
    0xff,
    ...List<int>.generate(2045, (int i) => i % 251),
  ];

  /// flutter_test 会把 HttpClient 换成"一律 400"的假实现（HttpOverrides.global），
  /// 这里在用例体内（binding 已初始化之后）摘掉它，才能打本地端口。
  Future<T> realHttp<T>(Future<T> Function() body) {
    HttpOverrides.global = null;
    return body();
  }

  setUp(() async {
    hits = 0;
    cacheDir = await Directory.systemTemp.createTemp('tapimg_test');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((HttpRequest req) {
      hits += 1;
      if (req.uri.path == '/missing') {
        req.response.statusCode = HttpStatus.notFound;
        req.response.close();
        return;
      }
      req.response
        ..headers.contentType = ContentType('image', 'jpeg')
        ..contentLength = body.length
        ..add(body)
        ..close();
    });
    TapPageImageCache.debugOverrideDirectory(cacheDir);
  });

  tearDown(() async {
    await server.close(force: true);
    TapPageImageCache.debugOverrideDirectory(null);
    if (cacheDir.existsSync()) {
      cacheDir.deleteSync(recursive: true);
    }
  });

  test('首次下载落盘，第二次直接命中磁盘且不再请求', () => realHttp(() async {
    final String url = 'http://127.0.0.1:${server.port}/page-001.jpg';

    final File? first = await TapPageImageCache.fileFor(url);
    expect(first, isNotNull);
    expect(first!.existsSync(), isTrue);
    expect(first.readAsBytesSync(), equals(body));
    expect(hits, 1);

    final File? second = await TapPageImageCache.fileFor(url);
    expect(second?.path, first.path);
    expect(hits, 1, reason: '第二次不应再发网络请求');

    final File? probe = await TapPageImageCache.cached(url);
    expect(probe?.path, first.path);
  }));

  test('不同 URL 落到不同文件', () => realHttp(() async {
    final String a = 'http://127.0.0.1:${server.port}/a.jpg';
    final String b = 'http://127.0.0.1:${server.port}/b.jpg';
    final File? fa = await TapPageImageCache.fileFor(a);
    final File? fb = await TapPageImageCache.fileFor(b);
    expect(fa?.path, isNot(equals(fb?.path)));
    expect(hits, 2);
  }));

  test('404 不写文件，返回 null，可重试', () => realHttp(() async {
    final String url = 'http://127.0.0.1:${server.port}/missing';
    expect(await TapPageImageCache.fileFor(url), isNull);
    expect(cacheDir.listSync(), isEmpty);
    expect(await TapPageImageCache.fileFor(url), isNull);
    expect(hits, 2, reason: '失败不应被记住，下次仍可重试');
  }));

  test('非 http 地址不进入缓存', () async {
    expect(await TapPageImageCache.fileFor('/local/page.jpg'), isNull);
    expect(await TapPageImageCache.cached('/local/page.jpg'), isNull);
    expect(hits, 0);
  });

  test('并发请求同一 URL 只下载一次', () => realHttp(() async {
    final String url = 'http://127.0.0.1:${server.port}/same.jpg';
    final List<File?> got = await Future.wait(<Future<File?>>[
      TapPageImageCache.fileFor(url),
      TapPageImageCache.fileFor(url),
      TapPageImageCache.fileFor(url),
    ]);
    expect(got.every((File? f) => f != null), isTrue);
    expect(hits, 1);
  }));
}
