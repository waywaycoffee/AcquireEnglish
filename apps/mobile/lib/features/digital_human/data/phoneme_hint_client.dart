import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../settings/presentation/settings_provider.dart';

/// 服务端音素提示客户端（`POST /api/phoneme/hints`）。
///
/// 只在本地静态表查不到时调用：语料随时会加新词，本地表不可能穷举。
/// 失败一律返回空 Map，调用方保留规则兜底的结果。
class PhonemeHintClient {
  PhonemeHintClient({required String baseUrl, Dio? dio})
      : _baseUrl = baseUrl.endsWith('/') ? baseUrl : '$baseUrl/',
        _dio = dio ?? Dio();

  static const int maxWordsPerRequest = 200;

  final String _baseUrl;
  final Dio _dio;

  Future<Map<String, List<String>>> fetchHints(List<String> words) async {
    if (words.isEmpty) {
      return const <String, List<String>>{};
    }
    try {
      final Response<dynamic> res = await _dio.post<dynamic>(
        '${_baseUrl}api/phoneme/hints',
        data: <String, dynamic>{'words': words.take(maxWordsPerRequest).toList()},
        options: Options(
          sendTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 8),
        ),
      );
      final dynamic raw = res.data;
      if (raw is! Map) {
        return const <String, List<String>>{};
      }
      final dynamic hintsRaw = raw['hints'];
      if (hintsRaw is! Map) {
        return const <String, List<String>>{};
      }
      return <String, List<String>>{
        for (final MapEntry<dynamic, dynamic> e in hintsRaw.entries)
          if (e.value is List)
            '${e.key}'.toLowerCase(): (e.value as List<dynamic>)
                .map((dynamic v) => '$v')
                .toList(growable: false),
      };
    } catch (_) {
      return const <String, List<String>>{};
    }
  }
}

/// 跟随设置里的云端 API 地址（用户在设置改地址后自动生效）。
final Provider<PhonemeHintClient> phonemeHintClientProvider =
    Provider<PhonemeHintClient>((Ref ref) {
  final String base = ref.watch(
    learningSettingsProvider.select(
      (LearningSettingsState s) => s.resolvedCloudApiBaseUrl,
    ),
  );
  return PhonemeHintClient(baseUrl: base);
});
