import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter_test/flutter_test.dart';

class _CaptureAdapter implements HttpClientAdapter {
  Uri? lastUri;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastUri = options.uri;
    return ResponseBody.fromString('ok', 200);
  }
}

void main() {
  test('dio.get full URL then legacy path rewrite', () async {
    final _CaptureAdapter adapter = _CaptureAdapter();
    final Dio dio = Dio();
    dio.httpClientAdapter = adapter;
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (RequestOptions options, RequestInterceptorHandler handler) {
          options.path = Uri.parse('https://acquire.example.com/')
              .resolve('api/reading/source')
              .replace(
                queryParameters: <String, String>{'url': options.uri.toString()},
              )
              .toString();
          options.queryParameters = <String, dynamic>{};
          handler.next(options);
        },
      ),
    );
    await dio.get<String>('https://api.github.com/repos/demo/contents');
    expect(adapter.lastUri?.host, 'acquire.example.com');
    dio.close();
  });
  test('Dio breaks when proxy sets path to another full URL', () {
    final Dio dio = Dio();
    final String github = 'https://api.github.com/repos/demo/contents';
    final RequestOptions options = RequestOptions(
      path: github,
      method: 'GET',
    );
    // Mimic old interceptor in reading_catalog.dart
    options.path = Uri.parse('https://acquire.example.com/')
        .resolve('api/reading/source')
        .replace(
          queryParameters: <String, String>{'url': options.uri.toString()},
        )
        .toString();
    options.queryParameters = <String, dynamic>{};
    expect(
      options.uri.toString(),
      contains('acquire.example.com/api/reading/source'),
    );
    expect(options.uri.host, isNot('api.github.com'));
    dio.close();
  });

  test('fixed proxy rewrite targets ECS only', () {
    final RequestOptions options = RequestOptions(
      path: 'https://api.github.com/repos/demo/contents',
      method: 'GET',
    );
    final Uri source = options.uri;
    const String apiBase = 'https://acquire.example.com/';
    options
      ..baseUrl = apiBase
      ..path = 'api/reading/source'
      ..queryParameters = <String, dynamic>{'url': source.toString()};
    expect(options.uri.host, 'acquire.example.com');
    expect(options.uri.path, '/api/reading/source');
    expect(
      options.uri.queryParameters['url'],
      'https://api.github.com/repos/demo/contents',
    );
  });
}