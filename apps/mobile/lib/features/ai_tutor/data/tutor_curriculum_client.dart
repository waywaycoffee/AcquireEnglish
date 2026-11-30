import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';

import '../../../constants/endpoints.dart';

/// SSE + REST client for `/api/learn-loop/tutor/curriculum/*`.
class TutorCurriculumClient {
  TutorCurriculumClient({
    Dio? dio,
    String apiBaseUrl = Endpoints.baseUrl,
    this.authToken = '',
  })  : _apiBaseUrl = Endpoints.normalizeBaseUrl(apiBaseUrl),
        _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 20),
                receiveTimeout: const Duration(seconds: 90),
              ),
            );

  final Dio _dio;
  final String _apiBaseUrl;
  final String authToken;

  CancelToken? _streamCancel;

  Map<String, String> get _headers => <String, String>{
        'Accept': 'application/json',
        if (authToken.trim().isNotEmpty)
          'Authorization': 'Bearer ${authToken.trim()}',
      };

  String _url(String path) =>
      Uri.parse(_apiBaseUrl).resolve(path).toString();

  Future<Map<String, dynamic>> start({bool reset = false}) async {
    final Response<dynamic> response = await _dio.post<dynamic>(
      _url('api/learn-loop/tutor/curriculum/start'),
      queryParameters: <String, Object?>{'reset': reset},
      options: Options(headers: _headers),
    );
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> state() async {
    final Response<dynamic> response = await _dio.get<dynamic>(
      _url('api/learn-loop/tutor/curriculum/state'),
      options: Options(headers: _headers),
    );
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> chat({
    required String text,
    bool reset = false,
  }) async {
    final Response<dynamic> response = await _dio.post<dynamic>(
      _url('api/learn-loop/tutor/curriculum/chat'),
      data: <String, Object?>{'text': text, 'reset': reset},
      options: Options(
        headers: _headers,
        receiveTimeout: const Duration(seconds: 60),
      ),
    );
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> event(String name) async {
    final Response<dynamic> response = await _dio.post<dynamic>(
      _url('api/learn-loop/tutor/curriculum/event'),
      data: <String, Object?>{'event': name},
      options: Options(headers: _headers),
    );
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> abort() async {
    _streamCancel?.cancel('abort');
    _streamCancel = null;
    final Response<dynamic> response = await _dio.post<dynamic>(
      _url('api/learn-loop/tutor/curriculum/abort'),
      options: Options(headers: _headers),
    );
    return _asMap(response.data);
  }

  /// Stream curriculum chat as SSE events: meta / delta / sentence / end.
  Stream<Map<String, dynamic>> chatStream({
    required String text,
    bool reset = false,
  }) async* {
    await abort().catchError((_) => <String, dynamic>{});
    final CancelToken token = CancelToken();
    _streamCancel = token;
    final Response<ResponseBody> response = await _dio.post<ResponseBody>(
      _url('api/learn-loop/tutor/curriculum/chat/stream'),
      data: <String, Object?>{'text': text, 'reset': reset},
      options: Options(
        headers: <String, String>{
          ..._headers,
          'Accept': 'text/event-stream',
        },
        responseType: ResponseType.stream,
        receiveTimeout: const Duration(minutes: 3),
      ),
      cancelToken: token,
    );
    final Stream<List<int>>? byteStream = response.data?.stream;
    if (byteStream == null) return;

    String carry = '';
    await for (final List<int> chunk in byteStream) {
      carry += utf8.decode(chunk, allowMalformed: true);
      while (true) {
        final int sep = carry.indexOf('\n\n');
        if (sep < 0) break;
        final String frame = carry.substring(0, sep);
        carry = carry.substring(sep + 2);
        for (final String line in frame.split('\n')) {
          final String trimmed = line.trimRight();
          if (!trimmed.startsWith('data:')) continue;
          final String payload = trimmed.substring(5).trim();
          if (payload.isEmpty || payload == '[DONE]') continue;
          try {
            final Object? decoded = jsonDecode(payload);
            if (decoded is Map) {
              yield Map<String, dynamic>.from(decoded);
            }
          } catch (_) {}
        }
      }
    }
  }

  Map<String, dynamic> _asMap(Object? data) {
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return Map<String, dynamic>.from(data);
    throw StateError('unexpected response');
  }
}
