import 'package:dio/dio.dart';

import '../../../constants/endpoints.dart';

class LearnLoopClient {
  LearnLoopClient({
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

  Future<Map<String, dynamic>> postEvent({
    required String module,
    required String eventType,
    Map<String, Object?>? payload,
    String? eventId,
  }) async {
    final Response<dynamic> response = await _dio.post<dynamic>(
      Uri.parse(_apiBaseUrl).resolve('api/learn-loop/events').toString(),
      data: <String, Object?>{
        'module': module,
        'event_type': eventType,
        if (payload != null) 'payload': payload,
        if (eventId != null && eventId.isNotEmpty) 'event_id': eventId,
      },
      options: Options(headers: _headers),
    );
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> levels() async {
    final Response<dynamic> response = await _dio.get<dynamic>(
      Uri.parse(_apiBaseUrl).resolve('api/learn-loop/levels').toString(),
      options: Options(headers: _headers),
    );
    return _asMap(response.data);
  }

  Future<List<Map<String, dynamic>>> goalCatalog() async {
    final Response<dynamic> response = await _dio.get<dynamic>(
      Uri.parse(_apiBaseUrl).resolve('api/learn-loop/goals/catalog').toString(),
      options: Options(headers: _headers),
    );
    final Map<String, dynamic> map = _asMap(response.data);
    final Object? items = map['items'];
    if (items is! List) return const <Map<String, dynamic>>[];
    return items
        .whereType<Map<dynamic, dynamic>>()
        .map(Map<String, dynamic>.from)
        .toList(growable: false);
  }

  Future<Map<String, dynamic>> myGoal() async {
    final Response<dynamic> response = await _dio.get<dynamic>(
      Uri.parse(_apiBaseUrl).resolve('api/learn-loop/goals/me').toString(),
      options: Options(headers: _headers),
    );
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> setGoal({
    required String goalCode,
    bool confirmed = true,
    String stage = '',
    String grade = '',
  }) async {
    final Response<dynamic> response = await _dio.put<dynamic>(
      Uri.parse(_apiBaseUrl).resolve('api/learn-loop/goals/me').toString(),
      data: <String, Object?>{
        'goal_code': goalCode,
        'confirmed': confirmed,
        if (stage.isNotEmpty) 'stage': stage,
        if (grade.isNotEmpty) 'grade': grade,
      },
      options: Options(headers: _headers),
    );
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> startTutorSession({
    String materialId = '',
    String intent = 'general',
  }) async {
    final Response<dynamic> response = await _dio.post<dynamic>(
      Uri.parse(_apiBaseUrl).resolve('api/learn-loop/tutor/sessions').toString(),
      data: <String, Object?>{
        'material_id': materialId,
        'intent': intent,
      },
      options: Options(headers: _headers),
    );
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> touchTutorSession({
    required String sessionId,
    int turnsDelta = 1,
  }) async {
    final Response<dynamic> response = await _dio.post<dynamic>(
      Uri.parse(_apiBaseUrl)
          .resolve(
            'api/learn-loop/tutor/sessions/${Uri.encodeComponent(sessionId)}/touch',
          )
          .toString(),
      data: <String, Object?>{'turns_delta': turnsDelta},
      options: Options(headers: _headers),
    );
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> askTutor({
    required String message,
    bool readingFeedback = false,
    String sessionId = '',
    String materialId = '',
    /// Bound 伴读 types: `episode` | `reading` | `tapbook` (API aliases `picture_book`).
    String materialType = '',
    List<Map<String, String>> history = const <Map<String, String>>[],
    String contextPassage = '',
    String contextExcerpt = '',
    String timedMediaId = '',
    double? timeSeconds,
    bool withTts = true,
    bool voiceFast = true,
    String tutorVoiceStyle = 'cn_teacher',
    /// `ask_anytime` | `daily_lesson` — 随时问伴读 vs 素材精讲.
    String companionMode = 'ask_anytime',
    CancelToken? cancelToken,
  }) async {
    final Response<dynamic> response = await _dio.post<dynamic>(
      Uri.parse(_apiBaseUrl).resolve('api/learn-loop/tutor/ask').toString(),
      cancelToken: cancelToken,
      data: <String, Object?>{
        'message': message,
        if (readingFeedback) 'reading_feedback': true,
        if (sessionId.isNotEmpty) 'session_id': sessionId,
        if (materialId.isNotEmpty) 'material_id': materialId,
        // episode | reading | tapbook (API aliases picture_book → tapbook).
        if (materialType.isNotEmpty) 'material_type': materialType,
        if (history.isNotEmpty) 'history': history,
        if (contextPassage.isNotEmpty) 'context_passage': contextPassage,
        if (contextExcerpt.isNotEmpty) 'context_excerpt': contextExcerpt,
        if (timedMediaId.isNotEmpty) 'timed_media_id': timedMediaId,
        if (timeSeconds != null) 'time_seconds': timeSeconds,
        'with_tts': withTts,
        'voice_fast': voiceFast,
        if (tutorVoiceStyle.isNotEmpty) 'tutor_voice_style': tutorVoiceStyle,
        if (companionMode.isNotEmpty) 'companion_mode': companionMode,
      },
      options: Options(
        headers: _headers,
        receiveTimeout: const Duration(seconds: 90),
      ),
    );
    return _asMap(response.data);
  }

  /// Hold-to-talk: learner audio → ECS DashScope ASR.
  Future<Map<String, dynamic>> transcribeTutorVoice({
    required List<int> bytes,
    String filename = 'tutor.m4a',
  }) async {
    final FormData form = FormData.fromMap(<String, dynamic>{
      'audio': MultipartFile.fromBytes(
        bytes,
        filename: filename,
      ),
    });
    final Response<dynamic> response = await _dio.post<dynamic>(
      Uri.parse(_apiBaseUrl).resolve('api/learn-loop/tutor/asr').toString(),
      data: form,
      options: Options(
        headers: _headers,
        receiveTimeout: const Duration(seconds: 120),
        sendTimeout: const Duration(seconds: 60),
      ),
    );
    return _asMap(response.data);
  }

  /// DeepTutor ask_questions → persisted quiz bank on ECS.
  Future<Map<String, dynamic>> generateTutorQuiz({
    String sessionId = '',
    String materialId = '',
    String materialType = '',
    String passage = '',
    List<String> words = const <String>[],
    int count = 3,
  }) async {
    final Response<dynamic> response = await _dio.post<dynamic>(
      Uri.parse(_apiBaseUrl)
          .resolve('api/learn-loop/tutor/quiz/generate')
          .toString(),
      data: <String, Object?>{
        if (passage.isNotEmpty) 'passage': passage,
        'count': count,
        if (sessionId.isNotEmpty) 'session_id': sessionId,
        if (materialId.isNotEmpty) 'material_id': materialId,
        if (materialType.isNotEmpty) 'material_type': materialType,
        if (words.isNotEmpty) 'words': words,
      },
      options: Options(
        headers: _headers,
        receiveTimeout: const Duration(seconds: 120),
      ),
    );
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> fetchTutorMasteryPath({
    String sessionId = '',
    String syllabusBookId = '',
    List<String> vocabSample = const <String>[],
    String level = '',
    String goal = '',
  }) async {
    final Response<dynamic> response = await _dio.post<dynamic>(
      Uri.parse(_apiBaseUrl)
          .resolve('api/learn-loop/tutor/mastery-path')
          .toString(),
      data: <String, Object?>{
        if (sessionId.isNotEmpty) 'session_id': sessionId,
        if (syllabusBookId.isNotEmpty) 'syllabus_book_id': syllabusBookId,
        if (vocabSample.isNotEmpty) 'vocab_sample': vocabSample,
        if (level.isNotEmpty) 'level': level,
        if (goal.isNotEmpty) 'goal': goal,
      },
      options: Options(
        headers: _headers,
        receiveTimeout: const Duration(seconds: 120),
      ),
    );
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> fetchTutorOralPractice({
    String sessionId = '',
    String materialId = '',
    List<String> words = const <String>[],
    String context = '',
    String theme = '',
  }) async {
    final Response<dynamic> response = await _dio.post<dynamic>(
      Uri.parse(_apiBaseUrl)
          .resolve('api/learn-loop/tutor/oral-practice')
          .toString(),
      data: <String, Object?>{
        if (sessionId.isNotEmpty) 'session_id': sessionId,
        if (materialId.isNotEmpty) 'material_id': materialId,
        if (words.isNotEmpty) 'words': words,
        if (context.isNotEmpty) 'context': context,
        if (theme.isNotEmpty) 'theme': theme,
      },
      options: Options(
        headers: _headers,
        receiveTimeout: const Duration(seconds: 90),
      ),
    );
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> fetchTutorAudioOverview({
    String sessionId = '',
    String materialId = '',
    required String passage,
    String title = '',
  }) async {
    final Response<dynamic> response = await _dio.post<dynamic>(
      Uri.parse(_apiBaseUrl)
          .resolve('api/learn-loop/tutor/audio-overview')
          .toString(),
      data: <String, Object?>{
        'passage': passage,
        if (sessionId.isNotEmpty) 'session_id': sessionId,
        if (materialId.isNotEmpty) 'material_id': materialId,
        if (title.isNotEmpty) 'title': title,
      },
      options: Options(
        headers: _headers,
        receiveTimeout: const Duration(seconds: 120),
      ),
    );
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> answerTutorQuiz({
    required String itemId,
    required bool correct,
    String materialId = '',
    String lemma = '',
  }) async {
    final Response<dynamic> response = await _dio.post<dynamic>(
      Uri.parse(_apiBaseUrl)
          .resolve('api/learn-loop/tutor/quiz/answer')
          .toString(),
      data: <String, Object?>{
        'item_id': itemId,
        'correct': correct,
        if (materialId.isNotEmpty) 'material_id': materialId,
        if (lemma.isNotEmpty) 'lemma': lemma,
      },
      options: Options(headers: _headers),
    );
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> markTutorHardWord({
    required String word,
    String sessionId = '',
    String materialId = '',
  }) async {
    final Response<dynamic> response = await _dio.post<dynamic>(
      Uri.parse(_apiBaseUrl).resolve('api/learn-loop/tutor/mark-hard').toString(),
      data: <String, Object?>{
        'word': word,
        'hard': true,
        if (sessionId.isNotEmpty) 'session_id': sessionId,
        if (materialId.isNotEmpty) 'material_id': materialId,
      },
      options: Options(headers: _headers),
    );
    return _asMap(response.data);
  }

  /// DeepTutor 六维水平探针（内测）— requires ECS DEEPTUTOR_WS_URL.
  Future<Map<String, dynamic>> startLevelAssessment({String goalCode = ''}) async {
    final Response<dynamic> response = await _dio.post<dynamic>(
      Uri.parse(_apiBaseUrl)
          .resolve('api/learn-loop/assessment/start')
          .toString(),
      data: <String, Object?>{
        if (goalCode.isNotEmpty) 'goal_code': goalCode,
      },
      options: Options(headers: _headers),
    );
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> levelAssessmentTurn({
    required String sessionId,
    String answer = '',
  }) async {
    final Response<dynamic> response = await _dio.post<dynamic>(
      Uri.parse(_apiBaseUrl)
          .resolve('api/learn-loop/assessment/turn')
          .toString(),
      data: <String, Object?>{
        'session_id': sessionId,
        'answer': answer,
      },
      options: Options(
        headers: _headers,
        receiveTimeout: const Duration(seconds: 120),
      ),
    );
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> finishLevelAssessment({
    required String sessionId,
    List<Map<String, Object?>> observedScores = const <Map<String, Object?>>[],
  }) async {
    final Response<dynamic> response = await _dio.post<dynamic>(
      Uri.parse(_apiBaseUrl)
          .resolve('api/learn-loop/assessment/finish')
          .toString(),
      data: <String, Object?>{
        'session_id': sessionId,
        if (observedScores.isNotEmpty) 'observed_scores': observedScores,
      },
      options: Options(headers: _headers),
    );
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> today() async {
    final Response<dynamic> response = await _dio.get<dynamic>(
      Uri.parse(_apiBaseUrl).resolve('api/learn-loop/today').toString(),
      options: Options(headers: _headers),
    );
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> saveQuizItem({
    required String sourceMaterialId,
    required String stem,
    String answer = '',
    String itemType = 'mcq',
    String level = '',
  }) async {
    final Response<dynamic> response = await _dio.post<dynamic>(
      Uri.parse(_apiBaseUrl).resolve('api/learn-loop/quiz-items').toString(),
      data: <String, Object?>{
        'source_material_id': sourceMaterialId,
        'stem': stem,
        'answer': answer,
        'item_type': itemType,
        if (level.isNotEmpty) 'level': level,
      },
      options: Options(headers: _headers),
    );
    return _asMap(response.data);
  }

  /// Generate (or reuse today's) AI-tutor basic lesson → DH script.
  Future<Map<String, dynamic>> createBasicLesson({
    String materialType = 'chunk',
    String materialId = '',
    List<String> words = const <String>[],
    String level = '',
    String extraContext = '',
    bool forceRegenerate = false,
    bool withTts = true,
    bool startSession = false,
    /// `zh_teacher` | `en_teacher` — drives bilingual vs English-only narration.
    String explainStyle = '',
    List<String> partLessonIds = const <String>[],
  }) async {
    final Response<dynamic> response = await _dio.post<dynamic>(
      Uri.parse(_apiBaseUrl).resolve('api/learn-loop/lessons/basic').toString(),
      data: <String, Object?>{
        'material_type': materialType,
        if (materialId.isNotEmpty) 'material_id': materialId,
        if (words.isNotEmpty) 'words': words,
        if (level.isNotEmpty) 'level': level,
        if (extraContext.isNotEmpty) 'extra_context': extraContext,
        if (explainStyle.trim().isNotEmpty) 'explain_style': explainStyle.trim(),
        if (partLessonIds.isNotEmpty) 'part_lesson_ids': partLessonIds,
        'force_regenerate': forceRegenerate,
        'with_tts': withTts,
        'start_session': startSession,
      },
      options: Options(
        headers: _headers,
        // DeepSeek + optional TTS can take a bit.
        receiveTimeout: const Duration(seconds: 90),
      ),
    );
    return _asMap(response.data);
  }

  /// Consume guided quota and return Papermorph WebBook JSON for [lessonId].
  Future<Map<String, dynamic>> playBasicLessonPapermorph({
    required String lessonId,
  }) async {
    final String id = lessonId.trim();
    if (id.isEmpty) throw StateError('missing lessonId');
    final Response<dynamic> response = await _dio.post<dynamic>(
      Uri.parse(_apiBaseUrl)
          .resolve(
            'api/learn-loop/lessons/basic/${Uri.encodeComponent(id)}/play',
          )
          .toString(),
      options: Options(headers: _headers),
    );
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> todayBasicLesson({
    String materialType = '',
    String materialId = '',
  }) async {
    final Response<dynamic> response = await _dio.get<dynamic>(
      Uri.parse(_apiBaseUrl)
          .resolve('api/learn-loop/lessons/basic/today')
          .toString(),
      queryParameters: <String, Object?>{
        if (materialType.isNotEmpty) 'material_type': materialType,
        if (materialId.isNotEmpty) 'material_id': materialId,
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
