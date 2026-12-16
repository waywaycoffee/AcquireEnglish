import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../domain/oral_expression_diagnosis.dart';
import 'digital_human_catalog.dart';

/// Client for `tools/oral_coach` video-topic conversation sidecar.
class OralCoachPipelineClient {
  OralCoachPipelineClient({Dio? dio}) : _dio = dio ?? Dio();

  final Dio _dio;

  static String normalizeBaseUrl(String raw) {
    String value = raw.trim().replaceAll('caurlhairai', 'curlhairai');
    if (value.isEmpty) {
      throw StateError('请先在设置中填写视频陪练管线地址。');
    }
    if (!value.startsWith('http://') && !value.startsWith('https://')) {
      value = 'http://$value';
    }
    while (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    return value;
  }

  Future<Map<String, dynamic>> health(String rawBaseUrl) async {
    final String base = normalizeBaseUrl(rawBaseUrl);
    final Response<dynamic> response = await _dio.get<dynamic>(
      '$base/api/health',
      options: Options(
        sendTimeout: const Duration(seconds: 8),
        receiveTimeout: const Duration(seconds: 8),
      ),
    );
    return _asMap(response.data);
  }

  // A development ASR returns a fixed sample regardless of the recording.
  // Refuse it at session creation (before upload) and again at draft time.
  void _requireSpeechProvider(Map<String, dynamic> body) {
    final Object? providers = body['providers'];
    if (providers is Map &&
        providers['asr']?.toString().trim().toLowerCase() == 'mock') {
      throw StateError('语音识别服务尚未启用');
    }
  }

  Future<Map<String, dynamic>> _postTurn(
    String path,
    Object data,
    Duration budget,
  ) async {
    final CancelToken token = CancelToken();
    final Response<dynamic> response = await _dio.post<dynamic>(
      path,
      data: data,
      cancelToken: token,
      options: Options(
        contentType: data is FormData ? null : Headers.jsonContentType,
        sendTimeout: budget,
        receiveTimeout: budget,
      ),
    ).timeout(budget, onTimeout: () {
      token.cancel('Oral coach request timed out');
      throw TimeoutException('Oral coach request timed out', budget);
    });
    final Map<String, dynamic> body = _asMap(response.data);
    _requireSpeechProvider(body);
    return body;
  }

  Future<OralCoachSession> createSession({
    required String rawBaseUrl,
    required OralCoachVideoContext context,
    Duration latencyBudget = const Duration(seconds: 20),
  }) async {
    final String base = normalizeBaseUrl(rawBaseUrl);
    final Map<String, dynamic> body = await _postTurn(
      '$base/api/sessions',
      context.toJson(),
      latencyBudget,
    );
    final String id = '${body['id'] ?? ''}'.trim();
    if (id.isEmpty) {
      throw StateError('陪练会话创建失败。');
    }
    return OralCoachSession(
      id: id,
      baseUrl: base,
      difficulty: '${body['difficulty'] ?? 'B1'}',
    );
  }

  Future<void> updateContext({
    required OralCoachSession session,
    required OralCoachVideoContext context,
  }) async {
    await _dio.patch<dynamic>(
      '${session.baseUrl}/api/sessions/${session.id}/context',
      data: context.toJson(),
      options: Options(
        contentType: Headers.jsonContentType,
        sendTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 15),
      ),
    );
  }

  /// PATCH only the live scene. An explicit empty string clears the prior
  /// observation. Omitting it would leave that description on the server.
  Future<void> updateLiveScene({
    required OralCoachSession session,
    required String description,
  }) async {
    await _dio.patch<dynamic>(
      '${session.baseUrl}/api/sessions/${session.id}/context',
      data: <String, String>{'scene_description': description},
      options: Options(
        contentType: Headers.jsonContentType,
        sendTimeout: const Duration(seconds: 4),
        receiveTimeout: const Duration(seconds: 4),
      ),
    );
  }

  /// Pre-read transcript on the coach server and generate oral Q&A topics.
  Future<List<String>> generateTalkTopics({
    required OralCoachSession session,
    String? articleExcerpt,
    String? topicSummary,
    int count = 8,
    bool force = true,
  }) async {
    final Response<dynamic> response = await _dio.post<dynamic>(
      '${session.baseUrl}/api/sessions/${session.id}/topics',
      data: <String, dynamic>{
        'count': count.clamp(4, 12),
        'force': force,
        if ((articleExcerpt ?? '').trim().isNotEmpty)
          'article_excerpt': articleExcerpt!.trim(),
        if ((topicSummary ?? '').trim().isNotEmpty)
          'topic_summary': topicSummary!.trim(),
      },
      options: Options(
        contentType: Headers.jsonContentType,
        sendTimeout: const Duration(seconds: 45),
        receiveTimeout: const Duration(seconds: 60),
      ),
    );
    final Map<String, dynamic> body = _asMap(response.data);
    final Object? raw = body['topics'];
    if (raw is! List) {
      return const <String>[];
    }
    return raw
        .map((Object? item) => '$item'.trim())
        .where((String item) => item.isNotEmpty)
        .toList(growable: false);
  }

  Future<OralCoachDraftResult> createDraft({
    required OralCoachSession session,
    required String audioPath,
    String? referenceText,
  }) async {
    final File file = File(audioPath);
    if (!file.existsSync()) {
      throw StateError('录音文件不存在。');
    }
    final String name = file.uri.pathSegments.isEmpty
        ? 'turn.wav'
        : file.uri.pathSegments.last;
    return _sendDraft(
      session: session,
      referenceText: referenceText,
      audio: await MultipartFile.fromFile(audioPath, filename: name),
      latencyBudget: const Duration(minutes: 3),
    );
  }

  /// Short microphone turns are already PCM in memory. No temporary file,
  /// fsync, reopen or cleanup is necessary to send the same WAV multipart.
  Future<OralCoachDraftResult> createAudioDraft({
    required OralCoachSession session,
    required List<int> wav,
    Duration latencyBudget = const Duration(seconds: 15),
  }) => _sendDraft(
    session: session,
    audio: MultipartFile.fromBytes(wav, filename: 'turn.wav'),
    latencyBudget: latencyBudget,
  );

  Future<OralCoachDraftResult> _sendDraft({
    required OralCoachSession session,
    required MultipartFile audio,
    required Duration latencyBudget,
    String? referenceText,
  }) async {
    final FormData form = FormData.fromMap(<String, dynamic>{
      if ((referenceText ?? '').trim().isNotEmpty)
        'reference_text': referenceText!.trim(),
      'file': audio,
    });
    final Map<String, dynamic> body = await _postTurn(
      '${session.baseUrl}/api/sessions/${session.id}/draft',
      form,
      latencyBudget,
    );
    final String draftId = '${body['draft_id'] ?? ''}'.trim();
    if (draftId.isEmpty) {
      throw StateError('转写草稿创建失败。');
    }
    final Map<String, dynamic> pron = body['pronunciation'] is Map
        ? Map<String, dynamic>.from(body['pronunciation'] as Map)
        : <String, dynamic>{};
    return OralCoachDraftResult(
      draftId: draftId,
      transcript: '${body['transcript'] ?? ''}',
      pronunciationOverall: (pron['overall'] is num)
          ? (pron['overall'] as num).toDouble()
          : double.tryParse('${pron['overall']}') ?? 0,
      pronunciationNotes: '${pron['notes'] ?? ''}',
    );
  }

  Future<OralCoachTurnResult> confirmDraft({
    required OralCoachSession session,
    required String draftId,
    String? confirmedText,
    String? digitalHumanId,
    String? ttsVoice,
    String? replyLanguage,
    bool textOnly = false,
    Duration latencyBudget = const Duration(minutes: 3),
  }) async {
    final Map<String, dynamic> body = await _postTurn(
      '${session.baseUrl}/api/sessions/${session.id}/confirm',
      <String, dynamic>{
        'draft_id': draftId,
        if (textOnly) 'text_only': true,
        if ((confirmedText ?? '').trim().isNotEmpty)
          'confirmed_text': confirmedText!.trim(),
        if ((digitalHumanId ?? '').trim().isNotEmpty)
          'digital_human_id': digitalHumanId!.trim(),
        if ((ttsVoice ?? '').trim().isNotEmpty) 'tts_voice': ttsVoice!.trim(),
        if ((replyLanguage ?? '').trim().isNotEmpty)
          'reply_language': replyLanguage!.trim(),
      },
      latencyBudget,
    );
    return OralCoachTurnResult.fromJson(body, session.baseUrl);
  }

  /// One-shot persona TTS (greeting / local fallback). Returns absolute URL.
  Future<String?> synthesizeSpeech({
    required String rawBaseUrl,
    required String text,
    required String digitalHumanId,
    String? ttsVoice,
    String language = 'en',
  }) async => (await synthesizeSpeechWithProvider(
    rawBaseUrl: rawBaseUrl,
    text: text,
    digitalHumanId: digitalHumanId,
    ttsVoice: ttsVoice,
    language: language,
  ))?.url;

  Future<({String url, String provider})?> synthesizeSpeechWithProvider({
    required String rawBaseUrl,
    required String text,
    required String digitalHumanId,
    String? ttsVoice,
    String language = 'en',
    Duration latencyBudget = const Duration(seconds: 45),
    void Function(String url, Uint8List rms)? onEnvelope,
  }) async {
    final String spoken = text.trim();
    if (spoken.isEmpty) {
      return null;
    }
    final String base = normalizeBaseUrl(rawBaseUrl);
    // Always use the selected-speaker cache namespace. Legacy implicit
    // persona-only entries can contain recordings of a substitute speaker.
    final String teacher = digitalHumanId.trim().toLowerCase();
    final DigitalHumanPersona persona = digitalHumanById(teacher);
    final String requested = (ttsVoice ?? '').trim();
    final String speaker = requested.isNotEmpty
        ? requested
        : persona.id == teacher
            ? persona.recommendedVoiceId ?? ''
            : '';
    final token = CancelToken();
    final Response<dynamic> response = await _dio.post<dynamic>(
      '$base/api/tts/speak',
      cancelToken: token,
      data: <String, dynamic>{
        'text': spoken,
        if (onEnvelope != null) 'include_envelope': true,
        // Never invent Mia here — empty id means "caller forgot selection".
        // Server maps known persona ids; keep the selected avatar authoritative.
        if (teacher.isNotEmpty) 'digital_human_id': teacher,
        if (speaker.isNotEmpty) 'tts_voice': speaker,
        'language': language.trim().isEmpty ? 'en' : language.trim(),
      },
      options: Options(
        contentType: Headers.jsonContentType,
        sendTimeout: latencyBudget,
        receiveTimeout: latencyBudget,
      ),
    ).timeout(latencyBudget, onTimeout: () {
      token.cancel('Voice latency budget exceeded');
      throw TimeoutException('Voice latency budget exceeded', latencyBudget);
    });
    final Map<String, dynamic> body = _asMap(response.data);
    final String actualTeacher =
        '${body['digital_human_id'] ?? ''}'.trim().toLowerCase();
    final String actualSpeaker = '${body['tts_voice'] ?? ''}'.trim();
    if ((teacher.isNotEmpty && actualTeacher.isNotEmpty && actualTeacher != teacher) ||
        (speaker.isNotEmpty && actualSpeaker.isNotEmpty && actualSpeaker != speaker)) {
      return null;
    }
    // Only dual-host podcasts explicitly request an Edge Neural speaker.
    final String expectedProvider =
        speaker.toLowerCase().endsWith('neural') ? 'edge' : 'qwen-audio';
    if (body['provider'] != expectedProvider && body['provider'] != 'cache') {
      return null;
    }
    final String relative = '${body['tts_url'] ?? ''}'.trim();
    if (relative.isEmpty) {
      return null;
    }
    final String url;
    if (relative.startsWith('http://') || relative.startsWith('https://')) {
      url = relative;
    } else if (relative.startsWith('//')) {
      url = 'https:$relative';
    } else {
      url = relative.startsWith('/') ? '$base$relative' : '$base/$relative';
    }
    // Lip timing is optional, including when speaking to an older service.
    // Never attach metadata from an unverified speaker or a different URL.
    final Object? encoded = body['rms_20ms'];
    if (onEnvelope != null &&
        encoded is String &&
        encoded.isNotEmpty &&
        encoded.length <= 4000) {
      try {
        final Uint8List rms = base64Decode(encoded);
        if (rms.isNotEmpty && rms.length <= 3000) onEnvelope(url, rms);
      } on FormatException {
        // Fall back to the phoneme timeline without delaying playback.
      }
    }
    return (url: url, provider: '${body['provider'] ?? ''}');
  }

  Future<OralCoachTurnResult> requestHint({
    required OralCoachSession session,
    String? digitalHumanId,
    String? ttsVoice,
    String replyLanguage = 'en',
    bool textOnly = true,
  }) async {
    final Response<dynamic> response = await _dio.post<dynamic>(
      '${session.baseUrl}/api/sessions/${session.id}/hint',
      data: <String, dynamic>{
        if ((digitalHumanId ?? '').trim().isNotEmpty)
          'digital_human_id': digitalHumanId!.trim(),
        if ((ttsVoice ?? '').trim().isNotEmpty) 'tts_voice': ttsVoice!.trim(),
        'reply_language': replyLanguage,
        'text_only': textOnly,
      },
      options: Options(
        sendTimeout: const Duration(seconds: 60),
        receiveTimeout: const Duration(seconds: 90),
      ),
    );
    return OralCoachTurnResult.fromJson(_asMap(response.data), session.baseUrl);
  }

  /// One-shot ASR + LLM (optional TTS). Prefer over [createDraft]+[confirmDraft]
  /// for hold-to-talk free chat — saves one phone↔ECS round trip.
  Future<OralCoachTurnResult> turn({
    required OralCoachSession session,
    required String audioPath,
    String? referenceText,
    String? confirmedText,
    String? digitalHumanId,
    String? ttsVoice,
    String? replyLanguage,
    bool textOnly = true,
  }) async {
    final File file = File(audioPath);
    if (!file.existsSync()) {
      throw StateError('录音文件不存在。');
    }
    final String name = file.uri.pathSegments.isEmpty
        ? 'turn.wav'
        : file.uri.pathSegments.last;
    final FormData form = FormData.fromMap(<String, dynamic>{
      if ((referenceText ?? '').trim().isNotEmpty)
        'reference_text': referenceText!.trim(),
      if ((confirmedText ?? '').trim().isNotEmpty)
        'confirmed_text': confirmedText!.trim(),
      if ((digitalHumanId ?? '').trim().isNotEmpty)
        'digital_human_id': digitalHumanId!.trim(),
      if ((ttsVoice ?? '').trim().isNotEmpty) 'tts_voice': ttsVoice!.trim(),
      if ((replyLanguage ?? '').trim().isNotEmpty)
        'reply_language': replyLanguage!.trim(),
      'text_only': textOnly ? 'true' : 'false',
      'file': await MultipartFile.fromFile(audioPath, filename: name),
    });
    final Response<dynamic> response = await _dio.post<dynamic>(
      '${session.baseUrl}/api/sessions/${session.id}/turn',
      data: form,
      options: Options(
        sendTimeout: const Duration(minutes: 2),
        receiveTimeout: const Duration(minutes: 3),
      ),
    );
    return OralCoachTurnResult.fromJson(_asMap(response.data), session.baseUrl);
  }

  Map<String, dynamic> _asMap(Object? data) {
    if (data is Map<String, dynamic>) {
      return data;
    }
    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }
    return <String, dynamic>{};
  }
}

class OralCoachVideoContext {
  const OralCoachVideoContext({
    this.courseTitle = '',
    this.episodeTitle = '',
    this.currentEnglish = '',
    this.currentChinese = '',
    this.previousEnglish = '',
    this.nextEnglish = '',
    this.topicSummary = '',
    this.articleExcerpt = '',
    this.talkTopics = const <String>[],
    this.difficulty = 'B1',
    this.digitalHumanId = 'mia',
    this.ttsVoice = '',
    this.replyLanguage = 'en',
    this.explainStyle = '',
    this.scenarioTaskId = '',
    this.scenarioTitle = '',
    this.scenarioGoal = '',
    this.scenarioPrompt = '',
    this.sceneDescription = '',
    this.hintEnable = true,
  });

  final String courseTitle;
  final String episodeTitle;
  final String currentEnglish;
  final String currentChinese;
  final String previousEnglish;
  final String nextEnglish;

  /// Short theme label for the whole video / article.
  final String topicSummary;

  /// Condensed English excerpt from the full transcript (not one drill line).
  final String articleExcerpt;

  /// Pre-generated oral Q&A prompts grounded in the transcript.
  final List<String> talkTopics;
  final String difficulty;
  final String digitalHumanId;
  final String ttsVoice;
  final String replyLanguage;

  /// `zh_teacher` (Chinese explanations) or `en_teacher` (English only).
  final String explainStyle;

  /// Optional scenario-dialogue task (restaurant / hotel / weekend / …).
  final String scenarioTaskId;
  final String scenarioTitle;
  final String scenarioGoal;
  final String scenarioPrompt;

  /// Live camera/photo scene description for real-world conversation.
  final String sceneDescription;

  /// When true, stuck / 卡壳 may return scaffold hints + reference answer.
  final bool hintEnable;

  Map<String, Object?> toJson() => <String, Object?>{
    'course_title': courseTitle,
    'episode_title': episodeTitle,
    'current_english': currentEnglish,
    'current_chinese': currentChinese,
    'previous_english': previousEnglish,
    'next_english': nextEnglish,
    'topic_summary': topicSummary,
    'article_excerpt': articleExcerpt,
    if (talkTopics.isNotEmpty) 'talk_topics': talkTopics,
    'difficulty': difficulty,
    'digital_human_id': digitalHumanId,
    if (ttsVoice.trim().isNotEmpty) 'tts_voice': ttsVoice.trim(),
    'reply_language': replyLanguage,
    if (explainStyle.trim().isNotEmpty) 'explain_style': explainStyle.trim(),
    if (scenarioTaskId.trim().isNotEmpty)
      'scenario_task_id': scenarioTaskId.trim(),
    if (scenarioTitle.trim().isNotEmpty) 'scenario_title': scenarioTitle.trim(),
    if (scenarioGoal.trim().isNotEmpty) 'scenario_goal': scenarioGoal.trim(),
    if (scenarioPrompt.trim().isNotEmpty)
      'scenario_prompt': scenarioPrompt.trim(),
    if (sceneDescription.trim().isNotEmpty)
      'scene_description': sceneDescription.trim(),
    'hint_enable': hintEnable,
  };
}

class OralCoachSession {
  const OralCoachSession({
    required this.id,
    required this.baseUrl,
    this.difficulty = 'B1',
  });

  final String id;
  final String baseUrl;
  final String difficulty;
}

class OralCoachDraftResult {
  const OralCoachDraftResult({
    required this.draftId,
    required this.transcript,
    required this.pronunciationOverall,
    required this.pronunciationNotes,
  });

  final String draftId;
  final String transcript;
  final double pronunciationOverall;
  final String pronunciationNotes;
}

class OralCoachTurnResult {
  const OralCoachTurnResult({
    required this.transcript,
    required this.coachText,
    required this.difficulty,
    required this.pronunciationOverall,
    required this.pronunciationNotes,
    required this.corrections,
    required this.ttsUrl,
    required this.avatarAction,
    required this.avatarText,
    required this.providers,
    this.diagnosis,
    this.scaffoldHints = const <String>[],
    this.referenceAnswer = '',
  });

  factory OralCoachTurnResult.fromJson(
    Map<String, dynamic> raw,
    String baseUrl,
  ) {
    final Map<String, dynamic> pron = raw['pronunciation'] is Map
        ? Map<String, dynamic>.from(raw['pronunciation'] as Map)
        : <String, dynamic>{};
    final Map<String, dynamic> avatar = raw['avatar'] is Map
        ? Map<String, dynamic>.from(raw['avatar'] as Map)
        : <String, dynamic>{};
    final Object? tts = raw['tts_url'];
    String? ttsUrl;
    if (tts is String && tts.trim().isNotEmpty) {
      final String trimmed = tts.trim();
      // http(s) absolute, or scheme-relative //cdn… — never glue onto baseUrl.
      if (trimmed.startsWith('http://') ||
          trimmed.startsWith('https://') ||
          trimmed.startsWith('//')) {
        ttsUrl = trimmed.startsWith('//') ? 'https:$trimmed' : trimmed;
      } else if (trimmed.startsWith('/')) {
        ttsUrl = '$baseUrl$trimmed';
      } else {
        ttsUrl = '$baseUrl/$trimmed';
      }
    }
    final List<String> corrections = <String>[];
    final Object? rawCorrections = raw['corrections'];
    if (rawCorrections is List) {
      for (final Object? item in rawCorrections) {
        final String text = '$item'.trim();
        if (text.isNotEmpty) {
          corrections.add(text);
        }
      }
    }
    final Map<String, String> providers = <String, String>{};
    final Object? rawProviders = raw['providers'];
    if (rawProviders is Map) {
      rawProviders.forEach((Object? key, Object? value) {
        providers['$key'] = '$value';
      });
    }
    OralExpressionDiagnosis? diagnosis;
    final Object? rawDiagnosis = raw['diagnosis'];
    if (rawDiagnosis is Map) {
      final OralExpressionDiagnosis parsed = OralExpressionDiagnosis.fromJson(
        Map<String, dynamic>.from(rawDiagnosis),
      );
      if (parsed.isUseful) {
        diagnosis = parsed;
      }
    }
    final String transcript = '${raw['transcript'] ?? ''}';
    if (diagnosis == null && transcriptLooksChineseHeavy(transcript)) {
      diagnosis = OralExpressionDiagnosis.fallback(source: transcript);
    }
    final List<String> scaffoldHints = <String>[];
    final Object? rawHints = raw['scaffold_hints'];
    if (rawHints is List) {
      for (final Object? item in rawHints) {
        final String text = '$item'.trim();
        if (text.isNotEmpty) {
          scaffoldHints.add(text);
        }
      }
    }
    final String referenceAnswer =
        '${raw['reference_answer'] ?? raw['reference'] ?? ''}'.trim();
    final Object? overall = pron['overall'];
    return OralCoachTurnResult(
      transcript: transcript,
      coachText: '${raw['coach_text'] ?? ''}',
      difficulty: '${raw['difficulty'] ?? 'B1'}',
      pronunciationOverall: overall is num
          ? overall.toDouble()
          : double.tryParse('$overall') ?? 0,
      pronunciationNotes: '${pron['notes'] ?? ''}',
      corrections: corrections,
      ttsUrl: ttsUrl,
      avatarAction: '${avatar['action'] ?? 'none'}',
      avatarText: '${avatar['text'] ?? raw['coach_text'] ?? ''}',
      providers: providers,
      diagnosis: diagnosis,
      scaffoldHints: scaffoldHints,
      referenceAnswer: referenceAnswer,
    );
  }

  final String transcript;
  final String coachText;
  final String difficulty;
  final double pronunciationOverall;
  final String pronunciationNotes;
  final List<String> corrections;
  final String? ttsUrl;
  final String avatarAction;
  final String avatarText;
  final Map<String, String> providers;
  final OralExpressionDiagnosis? diagnosis;
  final List<String> scaffoldHints;
  final String referenceAnswer;

  String get scoreLabel {
    final int pct = (pronunciationOverall * 100).round().clamp(0, 100);
    return '$pct%';
  }
}
