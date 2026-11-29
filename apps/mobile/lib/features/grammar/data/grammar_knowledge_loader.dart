import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../sync/data/acquire_api_client.dart';
import '../domain/grammar_knowledge.dart';

const String kGrammarKnowledgeAsset =
    'assets/data/grammar/grammar_knowledge.json';

Future<GrammarKnowledgeCatalog> loadGrammarKnowledgeCatalog(
  AcquireApiClient api,
) async {
  final Map<String, dynamic>? remote = await api.fetchGrammarKnowledge();
  if (remote != null) {
    return GrammarKnowledgeCatalog.fromJson(remote);
  }
  final String raw = await rootBundle.loadString(kGrammarKnowledgeAsset);
  final Object? decoded = jsonDecode(raw);
  if (decoded is! Map) {
    throw StateError('语法知识库损坏');
  }
  return GrammarKnowledgeCatalog.fromJson(Map<String, dynamic>.from(decoded));
}

final grammarKnowledgeProvider =
    FutureProvider<GrammarKnowledgeCatalog>((Ref ref) {
  return loadGrammarKnowledgeCatalog(ref.watch(acquireApiClientProvider));
});
