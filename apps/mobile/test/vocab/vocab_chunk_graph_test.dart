import 'dart:convert';

import 'package:common_learn_english/features/vocab/data/vocab_chunk_graph_loader.dart';
import 'package:common_learn_english/features/vocab/domain/vocab_goal.dart';
import 'package:common_learn_english/features/vocab/presentation/vocab_hub_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('exam goals cover KET PET 中考 高考 雅思 托福', () {
    expect(
      VocabGoal.values.map((VocabGoal g) => g.label).toList(),
      containsAll(<String>['KET', 'PET', '中考', '高考', '雅思', '托福']),
    );
  });

  test('chunk scene graph asset loads with scene groups', () async {
    final String raw = await rootBundle.loadString(kVocabChunkSceneAsset);
    final VocabChunkGraph graph = VocabChunkGraph.fromJson(
      jsonDecode(raw) as Map<String, dynamic>,
    );
    expect(graph.chunkCount, greaterThan(900));
    expect(graph.groups, isNotEmpty);
    expect(graph.groups.any((VocabChunkSceneGroup g) => g.sceneId == 'food'), isTrue);
  });

  test('guessSceneId maps common cues', () {
    expect(guessSceneId('airport ticket 机场'), 'travel');
    expect(guessSceneId('coffee restaurant 餐厅'), 'food');
    expect(guessSceneId('random lemma'), 'other');
  });
}
