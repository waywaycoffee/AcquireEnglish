import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:common_learn_english/features/digital_human/data/phoneme_hint_client.dart';

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.body, {this.status = 200});

  final Map<String, dynamic> body;
  final int status;
  RequestOptions? lastRequest;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastRequest = options;
    return ResponseBody.fromString(
      json.encode(body),
      status,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _ThrowingAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    throw DioException.connectionError(
      requestOptions: options,
      reason: 'offline',
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('解析 hints 并按小写归键', () async {
    final _FakeAdapter adapter = _FakeAdapter(<String, dynamic>{
      'hints': <String, dynamic>{
        'father': <String>['/ð/', '/f/'],
        'school': <String>['/l/', '/uː/'],
      },
      'missing': <String>['zzz'],
      'version': 'cmudict-0.7b',
    });
    final PhonemeHintClient client = PhonemeHintClient(
      baseUrl: 'https://example.com',
      dio: Dio()..httpClientAdapter = adapter,
    );

    final Map<String, List<String>> hints =
        await client.fetchHints(<String>['father', 'school']);

    expect(hints['father'], <String>['/ð/', '/f/']);
    expect(hints['school'], <String>['/l/', '/uː/']);
    expect(adapter.lastRequest?.path, 'https://example.com/api/phoneme/hints');
  });

  test('超过 200 词只发前 200 个', () async {
    final _FakeAdapter adapter = _FakeAdapter(<String, dynamic>{
      'hints': <String, dynamic>{},
      'missing': <String>[],
      'version': 'cmudict-0.7b',
    });
    final PhonemeHintClient client = PhonemeHintClient(
      baseUrl: 'https://example.com/',
      dio: Dio()..httpClientAdapter = adapter,
    );

    await client.fetchHints(List<String>.generate(250, (int i) => 'w$i'));

    final Map<String, dynamic> data =
        adapter.lastRequest!.data as Map<String, dynamic>;
    expect((data['words'] as List<dynamic>).length, 200);
  });

  test('网络失败返回空 Map，不抛异常', () async {
    final PhonemeHintClient client = PhonemeHintClient(
      baseUrl: 'https://example.com',
      dio: Dio()..httpClientAdapter = _ThrowingAdapter(),
    );

    expect(await client.fetchHints(<String>['father']), isEmpty);
  });

  test('空词表不发请求', () async {
    final _FakeAdapter adapter = _FakeAdapter(<String, dynamic>{});
    final PhonemeHintClient client = PhonemeHintClient(
      baseUrl: 'https://example.com',
      dio: Dio()..httpClientAdapter = adapter,
    );

    expect(await client.fetchHints(<String>[]), isEmpty);
    expect(adapter.lastRequest, isNull);
  });
}
