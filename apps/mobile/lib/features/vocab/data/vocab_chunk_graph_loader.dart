import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/vocab_scene.dart';

const String kVocabChunkSceneAsset =
    'assets/data/vocab/chunk_scene_graph.json';

class VocabChunkItem {
  const VocabChunkItem({required this.text, required this.gloss});

  final String text;
  final String gloss;
}

class VocabChunkSceneGroup {
  const VocabChunkSceneGroup({
    required this.sceneId,
    required this.chunks,
  });

  final String sceneId;
  final List<VocabChunkItem> chunks;

  String get titleZh =>
      VocabScene.byId(sceneId)?.titleZh ?? sceneId;
}

class VocabChunkGraph {
  const VocabChunkGraph({
    required this.version,
    required this.groups,
  });

  final String version;
  final List<VocabChunkSceneGroup> groups;

  int get chunkCount =>
      groups.fold<int>(0, (int s, VocabChunkSceneGroup g) => s + g.chunks.length);

  factory VocabChunkGraph.fromJson(Map<String, dynamic> json) {
    final Object? meta = json['meta'];
    final String version = meta is Map
        ? (meta['version']?.toString() ?? '1.0.0')
        : '1.0.0';
    final List<VocabChunkSceneGroup> groups = <VocabChunkSceneGroup>[];
    final Object? raw = json['groups'];
    if (raw is List) {
      for (final Object? row in raw) {
        if (row is! Map) continue;
        final Map<String, dynamic> m = Map<String, dynamic>.from(row);
        final String sceneId = m['sceneId']?.toString() ?? 'other';
        final List<VocabChunkItem> chunks = <VocabChunkItem>[];
        final Object? list = m['chunks'];
        if (list is List) {
          for (final Object? c in list) {
            if (c is! Map) continue;
            final Map<String, dynamic> cm = Map<String, dynamic>.from(c);
            final String text = (cm['text'] ?? cm['word'] ?? '').toString().trim();
            if (text.isEmpty) continue;
            chunks.add(
              VocabChunkItem(
                text: text,
                gloss: (cm['gloss'] ?? '').toString(),
              ),
            );
          }
        }
        if (chunks.isEmpty) continue;
        groups.add(VocabChunkSceneGroup(sceneId: sceneId, chunks: chunks));
      }
    }
    return VocabChunkGraph(version: version, groups: groups);
  }
}

Future<VocabChunkGraph> loadVocabChunkGraph() async {
  final String raw = await rootBundle.loadString(kVocabChunkSceneAsset);
  return compute(_decodeVocabChunkGraph, raw);
}

VocabChunkGraph _decodeVocabChunkGraph(String raw) {
  final Object? decoded = jsonDecode(raw);
  if (decoded is! Map) {
    throw StateError('语块图谱损坏');
  }
  return VocabChunkGraph.fromJson(Map<String, dynamic>.from(decoded));
}

final vocabChunkGraphProvider = FutureProvider<VocabChunkGraph>((Ref ref) {
  return loadVocabChunkGraph();
});
