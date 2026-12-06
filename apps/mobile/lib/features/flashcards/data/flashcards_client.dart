import 'package:dio/dio.dart';

import '../../../constants/endpoints.dart';
import '../domain/flashcard_models.dart';

/// 单词闪卡 HTTP 客户端（`/api/flashcards/*`）。
class FlashcardsClient {
  FlashcardsClient({required String apiBaseUrl, required String accessToken})
    : _dio = Dio(
        BaseOptions(
          baseUrl: Endpoints.normalizeBaseUrl(apiBaseUrl),
          connectTimeout: const Duration(seconds: 20),
          receiveTimeout: const Duration(seconds: 60),
          headers: <String, dynamic>{
            if (accessToken.isNotEmpty)
              'Authorization': 'Bearer $accessToken',
            'Content-Type': 'application/json',
            if (Endpoints.apiKey.isNotEmpty) 'X-Api-Key': Endpoints.apiKey,
          },
        ),
      );

  final Dio _dio;

  void close() => _dio.close(force: true);

  /// 收藏一个词/短语进闪卡池（同一天同一词幂等）。
  Future<PoolWord?> collect({
    required String lemma,
    String pos = '',
    String ipa = '',
    String gloss = '',
    String module = 'vocab',
    String refId = '',
  }) async {
    final String word = lemma.trim();
    if (word.isEmpty) return null;
    final Response<Map<String, dynamic>> resp = await _dio.post<Map<String, dynamic>>(
      Endpoints.flashcardPool,
      data: <String, dynamic>{
        'lemma': word,
        'pos': pos.isEmpty ? null : pos,
        'ipa': ipa.isEmpty ? null : ipa,
        'gloss': gloss.isEmpty ? null : gloss,
        'module': module,
        'ref_id': refId.isEmpty ? null : refId,
      },
    );
    final Map<String, dynamic>? body = resp.data;
    if (body == null) return null;
    final int id = (body['id'] as num?)?.toInt() ?? 0;
    if (id <= 0) return null;
    return PoolWord(
      id: id,
      lemma: word,
      pos: pos,
      ipa: ipa,
      gloss: gloss,
      module: module,
      dayKey: _todayKey(),
    );
  }

  Future<List<PoolWord>> listPool({int limit = 120}) async {
    final Response<Map<String, dynamic>> resp = await _dio.get<Map<String, dynamic>>(
      Endpoints.flashcardPool,
      queryParameters: <String, dynamic>{'limit': limit},
    );
    final List<Object?> raw =
        (resp.data?['candidates'] as List<Object?>?) ?? const <Object?>[];
    return <PoolWord>[
      for (final Object? item in raw)
        if (item is Map<String, dynamic>) PoolWord.fromJson(item),
    ];
  }

  Future<void> removeFromPool(int id) async {
    await _dio.delete<Map<String, dynamic>>(Endpoints.flashcardPoolItem('$id'));
  }

  Future<FlashcardQuota> quota() async {
    final Response<Map<String, dynamic>> resp = await _dio.get<Map<String, dynamic>>(
      Endpoints.flashcardQuota,
    );
    return FlashcardQuota.fromJson(resp.data ?? const <String, dynamic>{});
  }

  /// 用 3–5 个池内词生成一张闪卡（含故事，耗时可达数十秒）。
  Future<({FlashcardCard card, FlashcardQuota quota})> createCard(
    List<int> poolIds,
  ) async {
    final Response<Map<String, dynamic>> resp = await _dio.post<Map<String, dynamic>>(
      Endpoints.flashcards,
      data: <String, dynamic>{'pool_ids': poolIds},
      options: Options(receiveTimeout: const Duration(seconds: 90)),
    );
    final Map<String, dynamic> body = resp.data ?? const <String, dynamic>{};
    return (
      card: FlashcardCard.fromJson(
        (body['card'] as Map<String, dynamic>?) ?? const <String, dynamic>{},
      ),
      quota: FlashcardQuota.fromJson(
        (body['quota'] as Map<String, dynamic>?) ?? const <String, dynamic>{},
      ),
    );
  }

  Future<List<FlashcardCard>> listCards({String before = '', int limit = 20}) async {
    final Response<Map<String, dynamic>> resp = await _dio.get<Map<String, dynamic>>(
      Endpoints.flashcards,
      queryParameters: <String, dynamic>{
        'limit': limit,
        if (before.isNotEmpty) 'before': before,
      },
    );
    final List<Object?> raw =
        (resp.data?['cards'] as List<Object?>?) ?? const <Object?>[];
    return <FlashcardCard>[
      for (final Object? item in raw)
        if (item is Map<String, dynamic>) FlashcardCard.fromJson(item),
    ];
  }

  Future<({FlashcardCard card, List<FlashcardGrade> attempts})> card(
    String id,
  ) async {
    final Response<Map<String, dynamic>> resp = await _dio.get<Map<String, dynamic>>(
      Endpoints.flashcardCard(id),
    );
    final Map<String, dynamic> body = resp.data ?? const <String, dynamic>{};
    final List<Object?> raw =
        (body['attempts'] as List<Object?>?) ?? const <Object?>[];
    return (
      card: FlashcardCard.fromJson(
        (body['card'] as Map<String, dynamic>?) ?? const <String, dynamic>{},
      ),
      attempts: <FlashcardGrade>[
        for (final Object? item in raw)
          if (item is Map<String, dynamic>) FlashcardGrade.fromJson(item),
      ],
    );
  }

  /// 重新生成插画（不额外扣额度）。
  Future<void> illustrate(String id) async {
    await _dio.post<Map<String, dynamic>>(
      Endpoints.flashcardIllustrate(id),
    );
  }

  Future<FlashcardGrade> attempt(String id, String answerEn) async {
    final Response<Map<String, dynamic>> resp = await _dio.post<Map<String, dynamic>>(
      Endpoints.flashcardAttempt(id),
      data: <String, dynamic>{'answer_en': answerEn},
      options: Options(receiveTimeout: const Duration(seconds: 60)),
    );
    return FlashcardGrade.fromJson(resp.data ?? const <String, dynamic>{});
  }

  static String _todayKey() {
    final DateTime now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${now.year}-${two(now.month)}-${two(now.day)}';
  }
}

/// HTTP status from a Dio failure, or 0.
int flashcardErrorStatus(Object error) {
  if (error is DioException) {
    return error.response?.statusCode ?? 0;
  }
  return 0;
}

bool isFlashcardQuotaExhausted(Object error) => flashcardErrorStatus(error) == 402;

/// 把 Dio 异常翻成人话，供 UI 直接展示。
String flashcardErrorMessage(Object error) {
  if (error is DioException) {
    final int status = error.response?.statusCode ?? 0;
    final Object? data = error.response?.data;
    String detail = '';
    if (data is Map<String, dynamic>) {
      detail = '${data['detail'] ?? ''}'.trim();
    }
    if (detail.isNotEmpty) return detail;
    if (status == 402) return '免费闪卡次数已用完';
    if (status == 429) return '今日闪卡已达上限，明天再来';
    if (status == 409) return '选中的词有一部分已经成卡，请刷新重选';
    if (status == 404) return '闪卡不存在或已删除';
    if (status == 502 || status == 503) return '故事生成服务正忙，稍后再试（不计次）';
    if (status == 401) return '登录已过期，请重新登录';
    if (error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.receiveTimeout) {
      return '网络超时，请重试（不计次）';
    }
    if (error.type == DioExceptionType.connectionError) return '连不上服务器，请检查网络';
    return status > 0 ? '请求失败（$status）' : '网络异常，请重试';
  }
  return '$error';
}
