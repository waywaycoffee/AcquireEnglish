import 'package:dio/dio.dart';

import '../../../constants/endpoints.dart';
import '../domain/guided_lesson.dart';

class GuidedLessonStartResult {
  const GuidedLessonStartResult({
    required this.session,
    required this.script,
    this.pregenVideoKey = '',
    this.playbackMode = 'degraded',
    this.videoUrl = '',
    this.audioUrl = '',
    this.degraded = true,
    this.quotaRemaining,
  });

  final DhSession session;
  final DhScript script;
  final String pregenVideoKey;
  final String playbackMode;
  final String videoUrl;
  final String audioUrl;
  final bool degraded;
  final int? quotaRemaining;
}

class GuidedLessonQuotaException implements Exception {
  GuidedLessonQuotaException([this.message = '评测服务暂未开通或今日次数已用完']);
  final String message;
  @override
  String toString() => message;
}

class GuidedLessonClient {
  GuidedLessonClient({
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

  Future<List<Map<String, dynamic>>> listScripts({String? materialType}) async {
    final Response<dynamic> response = await _dio.get<dynamic>(
      Uri.parse(_apiBaseUrl).resolve('api/digital-human/scripts').toString(),
      queryParameters: <String, Object?>{
        if (materialType != null && materialType.isNotEmpty)
          'material_type': materialType,
      },
      options: Options(headers: _headers),
    );
    final Map<String, dynamic> map = _asMap(response.data);
    final Object? items = map['items'];
    if (items is! List) return const <Map<String, dynamic>>[];
    return items
        .whereType<Map>()
        .map((Map row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  Future<GuidedLessonStartResult> startSession({
    required String materialType,
    required String materialId,
    String mode = 'simplex',
    String? scriptId,
  }) async {
    try {
      final Response<dynamic> response = await _dio.post<dynamic>(
        Uri.parse(_apiBaseUrl)
            .resolve('api/digital-human/sessions/start')
            .toString(),
        data: <String, Object?>{
          'material_type': materialType,
          'material_id': materialId,
          'mode': mode,
          if (scriptId != null && scriptId.isNotEmpty) 'script_id': scriptId,
        },
        options: Options(headers: _headers),
      );
      final Map<String, dynamic> map = _asMap(response.data);
      final Object? sessionRaw = map['session'];
      final Object? scriptRaw = map['script'];
      if (sessionRaw is! Map || scriptRaw is! Map) {
        throw StateError('讲解会话响应异常');
      }
      final Object? quotaRaw = map['quota'];
      int? remaining;
      if (quotaRaw is Map && quotaRaw['remaining'] is num) {
        remaining = (quotaRaw['remaining'] as num).toInt();
      }
      return GuidedLessonStartResult(
        session: DhSession.fromJson(Map<String, dynamic>.from(sessionRaw)),
        script: DhScript.fromJson(Map<String, dynamic>.from(scriptRaw)),
        pregenVideoKey: '${map['pregen_video_key'] ?? ''}',
        playbackMode: '${map['playback_mode'] ?? 'degraded'}',
        videoUrl: '${map['video_url'] ?? ''}',
        audioUrl: '${map['audio_url'] ?? ''}',
        degraded: map['degraded'] == true ||
            '${map['playback_mode'] ?? ''}' == 'degraded',
        quotaRemaining: remaining,
      );
    } on DioException catch (e) {
      if (e.response?.statusCode == 402) {
        throw GuidedLessonQuotaException();
      }
      rethrow;
    }
  }

  Future<DhSession> completeNode({
    required String sessionId,
    required String nodeId,
    double? score,
    bool? isPassed,
  }) async {
    final Response<dynamic> response = await _dio.post<dynamic>(
      Uri.parse(_apiBaseUrl)
          .resolve(
            'api/digital-human/sessions/${Uri.encodeComponent(sessionId)}/complete-node',
          )
          .toString(),
      data: <String, Object?>{
        'node_id': nodeId,
        if (score != null) 'score': score,
        if (isPassed != null) 'is_passed': isPassed,
      },
      options: Options(headers: _headers),
    );
    return DhSession.fromJson(_asMap(response.data));
  }

  Future<Map<String, String>> classifyDuplex({
    required String text,
    String materialTitle = '',
  }) async {
    try {
      final Response<dynamic> response = await _dio.post<dynamic>(
        Uri.parse(_apiBaseUrl)
            .resolve('api/digital-human/duplex/classify')
            .toString(),
        data: <String, Object?>{
          'text': text,
          'material_title': materialTitle,
        },
        options: Options(headers: _headers),
      );
      final Map<String, dynamic> map = _asMap(response.data);
      return <String, String>{
        'kind': '${map['kind'] ?? ''}',
        'action': '${map['action'] ?? ''}',
        'reply': '${map['reply'] ?? ''}',
      };
    } catch (_) {
      final DuplexAction action = classifyDuplexLocal(text);
      return <String, String>{
        'kind': action.name,
        'action': switch (action) {
          DuplexAction.pullback => 'pullback',
          DuplexAction.handoffTutor => 'handoff_tutor',
          DuplexAction.repeat => 'repeat',
          DuplexAction.answer => 'answer',
          DuplexAction.ignore => 'ignore',
        },
        'reply': '',
      };
    }
  }

  Map<String, dynamic> _asMap(Object? data) {
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return Map<String, dynamic>.from(data);
    throw StateError('unexpected response');
  }
}
