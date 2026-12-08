import 'package:dio/dio.dart';

import '../../../constants/endpoints.dart';

/// 统一语料检索客户端：阅读 / 视频 / 拍照识物共用同一出口。
///
/// 调用方只填 FocusContext（素材类型、锚点词、场景、上下文句等），
/// 后端编排梯度句 / 绑定动词 / 胶水模板 / 近义词；未命中时 `matched=false`，
/// 由各模块自行决定是否走 LLM 兜底。
class CorpusClient {
  CorpusClient({
    Dio? dio,
    String apiBaseUrl = Endpoints.baseUrl,
    this.authToken = '',
  })  : _apiBaseUrl = Endpoints.normalizeBaseUrl(apiBaseUrl),
        _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 20),
                receiveTimeout: const Duration(seconds: 30),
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

  String _url(String path) =>
      Uri.parse(_apiBaseUrl).resolve(path).toString();

  /// 按 FocusContext 检索语料包。
  ///
  /// [materialType]：photo | episode | reading | tapbook | vocab | exam。
  /// [atoms]：当前块内可作锚点的词；[bindObject] 优先级高于 [atoms]。
  /// [sourceRefKind] / [sourceRefPointer]：可溯源指针，回传给前端卡片展示。
  Future<Map<String, dynamic>> retrieve({
    String materialType = 'reading',
    String materialId = '',
    String excerpt = '',
    String passage = '',
    String bindObject = '',
    String scene = '',
    List<String> atoms = const <String>[],
    String level = '',
    String exam = '',
    String sourceRefKind = '',
    String sourceRefPointer = '',
  }) async {
    final Response<dynamic> response = await _dio.post<dynamic>(
      _url(Endpoints.corpusRetrieve),
      data: <String, Object?>{
        'material_type': materialType,
        'material_id': materialId,
        'excerpt': excerpt,
        'passage': passage,
        'bind_object': bindObject,
        'scene': scene,
        'atoms': atoms,
        'level': level,
        'exam': exam,
        'source_ref': <String, Object?>{
          'kind': sourceRefKind.isEmpty ? materialType : sourceRefKind,
          'pointer': sourceRefPointer,
        },
      },
      options: Options(headers: _headers),
    );
    return _asMap(response.data);
  }

  Map<String, dynamic> _asMap(Object? data) {
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return Map<String, dynamic>.from(data);
    throw StateError('unexpected corpus response');
  }
}
