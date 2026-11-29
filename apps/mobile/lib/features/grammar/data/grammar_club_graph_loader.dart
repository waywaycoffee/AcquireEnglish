import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../sync/data/acquire_api_client.dart';
import '../domain/grammar_graph.dart';

/// Load trunk outline from ECS (not bundled in APK).
Future<GrammarClubGraph> loadGrammarClubOutline(AcquireApiClient api) async {
  final Map<String, dynamic>? json = await api.fetchGrammarGraphOutline();
  if (json == null) {
    throw StateError('评测服务暂未开通，请稍后重试');
  }
  return GrammarClubGraph.fromOutlineJson(json);
}

/// Expand one chapter's leaves from ECS when user taps expand.
Future<GrammarChapterDetail> loadGrammarClubChapter(
  AcquireApiClient api,
  int chapter,
) async {
  final Map<String, dynamic>? json =
      await api.fetchGrammarGraphChapter(chapter);
  if (json == null) {
    throw StateError('评测服务暂未开通，请稍后重试');
  }
  return GrammarChapterDetail.fromJson(json);
}

final grammarClubOutlineProvider =
    FutureProvider<GrammarClubGraph>((Ref ref) async {
  return loadGrammarClubOutline(ref.watch(acquireApiClientProvider));
});

final grammarClubChapterProvider =
    FutureProvider.family<GrammarChapterDetail, int>((Ref ref, int chapter) {
  return loadGrammarClubChapter(ref.watch(acquireApiClientProvider), chapter);
});
