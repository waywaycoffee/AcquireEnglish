import 'package:dio/dio.dart';

import '../../../constants/endpoints.dart';

/// 受控伴读闭环客户端：块级问答 + 双维判定 + 规范句跟读。
///
/// 后端前缀 `/api/reading/companion`。与自由话题对练 `LearnLoopClient`
/// 并存：本客户端走结构化判定与跟读收口，不持有任何 vendor 密钥。
class ReadingCompanionClient {
  ReadingCompanionClient({
    Dio? dio,
    String apiBaseUrl = Endpoints.baseUrl,
    this.authToken = '',
  })  : _apiBaseUrl = Endpoints.normalizeBaseUrl(apiBaseUrl),
        _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 20),
                receiveTimeout: const Duration(seconds: 45),
              ),
            );

  final Dio _dio;
  final String _apiBaseUrl;
  final String authToken;

  Map<String, String> get _headers => <String, String>{
        'Accept': 'application/json',
        if (authToken.trim().isNotEmpty)
          'Authorization': 'Bearer ${authToken.trim()}',
      };

  String _resolve(String path) =>
      Uri.parse(_apiBaseUrl).resolve(path).toString();

  /// 开启 / 复用伴读会话（同一用户 + 素材复用既有会话）。
  Future<Map<String, dynamic>> startSession({
    required String materialId,
    String materialType = 'reading',
    String currentChunk = '',
    Map<String, Object?>? meta,
  }) async {
    final Response<dynamic> response = await _dio.post<dynamic>(
      _resolve('api/reading/companion/sessions'),
      data: <String, Object?>{
        'material_type': materialType,
        'material_id': materialId,
        if (currentChunk.isNotEmpty) 'current_chunk': currentChunk,
        if (meta != null) 'meta': meta,
      },
      options: Options(headers: _headers),
    );
    return _asMap(response.data);
  }

  /// 读取会话状态与历史轮次。
  Future<Map<String, dynamic>> getState({required String sessionId}) async {
    final Response<dynamic> response = await _dio.get<dynamic>(
      _resolve('api/reading/companion/state'),
      queryParameters: <String, Object?>{'session_id': sessionId},
      options: Options(headers: _headers),
    );
    return _asMap(response.data);
  }

  /// 语音作答转写：复用既有 DashScope ASR 链路，返回 `{text}`。
  /// 接受 16 kHz 单声道 WAV，兼容已有 M4A 录音。
  Future<Map<String, dynamic>> transcribe({
    required List<int> bytes,
    String filename = 'answer.m4a',
    CancelToken? cancelToken,
  }) async {
    final FormData form = FormData.fromMap(<String, dynamic>{
      'audio': MultipartFile.fromBytes(
        bytes,
        filename: filename,
      ),
    });
    final Response<dynamic> response = await _dio.post<dynamic>(
      _resolve('api/learn-loop/tutor/reading-asr'),
      cancelToken: cancelToken,
      data: form,
      options: Options(
        headers: _headers,
        receiveTimeout: const Duration(seconds: 25),
        sendTimeout: const Duration(seconds: 15),
      ),
    );
    return _asMap(response.data);
  }

  /// T1 出题：依据当前块生成一道理解题。通道全失败时返回 `ok: false`。
  Future<Map<String, dynamic>> prepareQuestion({
    required String sessionId,
    String chunkText = '',
    String chunkRef = '',
    List<String> referencePoints = const <String>[],
    String level = '',
    String questionLevel = 'L1',
  }) async {
    final Response<dynamic> response = await _dio.post<dynamic>(
      _resolve('api/reading/companion/turn/question'),
      data: <String, Object?>{
        'session_id': sessionId,
        if (chunkText.isNotEmpty) 'chunk_text': chunkText,
        if (chunkRef.isNotEmpty) 'chunk_ref': chunkRef,
        if (referencePoints.isNotEmpty) 'reference_points': referencePoints,
        if (level.isNotEmpty) 'level': level,
        'question_level': questionLevel,
      },
      options: Options(
        headers: _headers,
        receiveTimeout: const Duration(seconds: 60),
      ),
    );
    return _asMap(response.data);
  }

  /// 提交一轮作答：返回双维判定、反馈、是否需跟读 / 重答。
  Future<Map<String, dynamic>> submitTurn({
    required String sessionId,
    required String promptText,
    required String spokenText,
    String chunkRef = '',
    String chunkText = '',
    List<String> referencePoints = const <String>[],
    String level = '',
  }) async {
    final Response<dynamic> response = await _dio.post<dynamic>(
      _resolve('api/reading/companion/turn'),
      data: <String, Object?>{
        'session_id': sessionId,
        'prompt_text': promptText,
        'spoken_text': spokenText,
        if (chunkRef.isNotEmpty) 'chunk_ref': chunkRef,
        if (chunkText.isNotEmpty) 'chunk_text': chunkText,
        if (referencePoints.isNotEmpty) 'reference_points': referencePoints,
        if (level.isNotEmpty) 'level': level,
      },
      options: Options(
        headers: _headers,
        receiveTimeout: const Duration(seconds: 90),
      ),
    );
    return _asMap(response.data);
  }

  /// 提交规范句跟读得分（打分来自既有 ASR 链路，服务侧只判定达标与计数）。
  Future<Map<String, dynamic>> submitReadback({
    required String turnId,
    required int score,
  }) async {
    final Response<dynamic> response = await _dio.post<dynamic>(
      _resolve('api/reading/companion/turns/${Uri.encodeComponent(turnId)}/readback'),
      data: <String, Object?>{'score': score},
      options: Options(headers: _headers),
    );
    return _asMap(response.data);
  }

  /// 块收口：定 passed / reteach，可推进到下一块。
  Future<Map<String, dynamic>> finishBlock({
    required String sessionId,
    String nextChunk = '',
  }) async {
    final Response<dynamic> response = await _dio.post<dynamic>(
      _resolve('api/reading/companion/block/finish'),
      data: <String, Object?>{
        'session_id': sessionId,
        if (nextChunk.isNotEmpty) 'next_chunk': nextChunk,
      },
      options: Options(headers: _headers),
    );
    return _asMap(response.data);
  }

  Map<String, dynamic> _asMap(Object? data) {
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return Map<String, dynamic>.from(data);
    throw StateError('unexpected response');
  }
}
