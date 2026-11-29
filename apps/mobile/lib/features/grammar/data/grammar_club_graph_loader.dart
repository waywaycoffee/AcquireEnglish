import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/grammar_graph.dart';

const String kGrammarClubGraphAsset =
    'assets/grammar/grammar_club_graph.json';

Future<GrammarClubGraph> loadGrammarClubGraph({
  AssetBundle? bundle,
}) async {
  final String raw =
      await (bundle ?? rootBundle).loadString(kGrammarClubGraphAsset);
  final Map<String, dynamic> json =
      jsonDecode(raw) as Map<String, dynamic>;
  final Map<String, dynamic> source =
      (json['source'] as Map?)?.cast<String, dynamic>() ??
          const <String, dynamic>{};
  final List<GrammarGraphNode> nodes =
      (json['nodes'] as List<dynamic>? ?? const <dynamic>[])
          .whereType<Map>()
          .map(
            (Map e) => GrammarGraphNode.fromJson(
              Map<String, dynamic>.from(e),
            ),
          )
          .where((GrammarGraphNode n) => n.id.isNotEmpty)
          .toList();
  final List<GrammarGraphEdge> edges =
      (json['edges'] as List<dynamic>? ?? const <dynamic>[])
          .whereType<Map>()
          .map(
            (Map e) => GrammarGraphEdge.fromJson(
              Map<String, dynamic>.from(e),
            ),
          )
          .toList();
  final List<Map<String, dynamic>> chapters =
      (json['chapters'] as List<dynamic>? ?? const <dynamic>[])
          .whereType<Map>()
          .map((Map e) => Map<String, dynamic>.from(e))
          .toList();
  return GrammarClubGraph(
    nodes: nodes,
    edges: edges,
    chapters: chapters,
    sourceRepo: '${source['repo'] ?? ''}',
    sourceBook: '${source['book'] ?? ''}',
  );
}

final grammarClubGraphProvider =
    FutureProvider<GrammarClubGraph>((Ref ref) => loadGrammarClubGraph());
