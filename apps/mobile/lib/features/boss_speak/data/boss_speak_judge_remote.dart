import 'package:dio/dio.dart';

import '../../../constants/endpoints.dart';
import '../domain/boss_speak_loop.dart';
import 'boss_speak_judge.dart';

/// 服务端判题：`POST /api/boss-speak/judge`。
///
/// 只上传题面与作答，判题密钥留在服务端；任何异常都退回 [LocalBossSpeakJudge]，
/// 保证战斗不被网络问题卡住。
class RemoteBossSpeakJudge implements BossSpeakJudge {
  RemoteBossSpeakJudge({
    Dio? dio,
    String apiBaseUrl = Endpoints.baseUrl,
    this.authToken = '',
    BossSpeakJudge fallback = const LocalBossSpeakJudge(),
  })  : _apiBaseUrl = Endpoints.normalizeBaseUrl(apiBaseUrl),
        _fallback = fallback,
        _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 12),
                receiveTimeout: const Duration(seconds: 45),
              ),
            );

  final Dio _dio;
  final String _apiBaseUrl;
  final String authToken;
  final BossSpeakJudge _fallback;

  bool get enabled => authToken.trim().isNotEmpty;

  @override
  Future<BossGrade> grade(BossSpeakTurn turn, String answer) async {
    final String spoken = answer.trim();
    if (spoken.isEmpty) {
      return const BossGrade(
        meaning: BossMeaning.wrong,
        form: BossForm.heavyError,
      );
    }
    if (!enabled) return await _fallback.grade(turn, spoken);
    try {
      final Response<dynamic> response = await _dio.post<dynamic>(
        Uri.parse(_apiBaseUrl)
            .resolve('api/boss-speak/judge')
            .toString(),
        data: <String, Object?>{
          'prompt_zh': turn.promptZh,
          'model_sentence': turn.modelSentence,
          'spoken_text': spoken,
          'target_word': turn.targetWord,
        },
        options: Options(
          headers: <String, String>{
            'Accept': 'application/json',
            'Authorization': 'Bearer ${authToken.trim()}',
          },
        ),
      );
      final Object? data = response.data;
      if (data is! Map) return await _fallback.grade(turn, spoken);
      return _fromPayload(Map<String, Object?>.from(data));
    } catch (_) {
      return await _fallback.grade(turn, spoken);
    }
  }

  static BossGrade _fromPayload(Map<String, Object?> raw) {
    final String meaning = '${raw['meaning'] ?? ''}'.trim();
    final String form = '${raw['form'] ?? ''}'.trim();
    final bool chinese = raw['is_chinese'] == true;
    final List<String> tags = (raw['error_tags'] is List)
        ? (raw['error_tags']! as List)
            .map((Object? t) => '${t ?? ''}'.trim())
            .where((String t) => t.isNotEmpty)
            .toList(growable: false)
        : const <String>[];
    final String? corrected = '${raw['corrected'] ?? ''}'.trim().isEmpty
        ? null
        : '${raw['corrected']}'.trim();

    final BossMeaning m = switch (meaning) {
      'correct' => BossMeaning.correct,
      'partial' => BossMeaning.partial,
      _ => BossMeaning.wrong,
    };
    final BossForm f = switch (form) {
      'ok' => BossForm.ok,
      'minor_error' => BossForm.minorError,
      _ => BossForm.heavyError,
    };
    return BossGrade(
      meaning: m,
      form: chinese ? BossForm.heavyError : f,
      kind: chinese ? BossAnswerKind.chinese : BossAnswerKind.english,
      errorTags: tags,
      corrected: corrected,
    );
  }
}
