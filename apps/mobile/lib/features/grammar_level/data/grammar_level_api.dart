import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repository/network_repository.dart';
import 'grammar_level_models.dart';

/// 语法关卡接口。baseUrl 与鉴权沿用全局 NetworkRepository（Endpoints.baseUrl），
/// 路径不带前导斜杠，符合仓库里 `api/xxx` 的既有约定。
class GrammarLevelApi {
  GrammarLevelApi(this._dio);

  final Dio _dio;

  Future<T> _get<T>(String path, {Map<String, dynamic>? query}) async {
    final Response<Map<String, dynamic>> res =
        await _dio.get<Map<String, dynamic>>(path, queryParameters: query);
    final Map<String, dynamic>? data = res.data;
    if (data == null) {
      throw DioException(requestOptions: res.requestOptions, message: '空响应');
    }
    return data as T;
  }

  Future<GrammarPath> fetchPath() async =>
      GrammarPath.fromJson(await _get<Map<String, dynamic>>('api/grammar/path'));

  Future<GrammarLevelDetail> fetchLevel(String levelId) async =>
      GrammarLevelDetail.fromJson(
        await _get<Map<String, dynamic>>('api/grammar/level/$levelId'),
      );

  Future<SubmitResult> submit(
    String levelId,
    Map<String, dynamic> responses, {
    int hintsUsed = 0,
    int durationS = 0,
  }) async {
    final Response<Map<String, dynamic>> res =
        await _dio.post<Map<String, dynamic>>(
      'api/grammar/level/$levelId/submit',
      data: <String, dynamic>{
        'responses': responses,
        'hints_used': hintsUsed,
        'duration_s': durationS,
      },
    );
    return SubmitResult.fromJson(res.data ?? const <String, dynamic>{});
  }

  Future<String?> markViewed(String levelId) async {
    final Response<Map<String, dynamic>> response =
        await _dio.post<Map<String, dynamic>>('api/grammar/level/$levelId/viewed');
    return response.data?['next_level_id'] as String?;
  }

  Future<List<Map<String, dynamic>>> fetchReview({int limit = 10}) async {
    final Map<String, dynamic> data =
        await _get<Map<String, dynamic>>('api/grammar/review', query: {'limit': limit});
    return ((data['items'] as List<dynamic>?) ?? const <dynamic>[])
        .cast<Map<String, dynamic>>();
  }
}

final Provider<GrammarLevelApi> grammarLevelApiProvider =
    Provider<GrammarLevelApi>((Ref ref) {
  return GrammarLevelApi(ref.watch(networkRepositoryProvider));
});

/// 路径整体刷新：交卷后 invalidate 一次，星星与解锁态由服务端算，前端不重算。
final grammarPathProvider = FutureProvider<GrammarPath>((Ref ref) {
  return ref.watch(grammarLevelApiProvider).fetchPath();
});

final grammarLevelProvider =
    FutureProvider.family<GrammarLevelDetail, String>((Ref ref, String levelId) {
  return ref.watch(grammarLevelApiProvider).fetchLevel(levelId);
});

/// Review is refreshed after a graded attempt, including retries of passed levels.
final FutureProvider<List<Map<String, dynamic>>> grammarReviewProvider = FutureProvider<List<Map<String, dynamic>>>((Ref ref) {
  return ref.watch(grammarLevelApiProvider).fetchReview(limit: 30);
});
