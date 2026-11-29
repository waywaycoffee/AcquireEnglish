import 'dart:convert';
import 'dart:io';

import 'package:common_learn_english/features/grammar/domain/grammar_graph.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses ECS outline tree with expandable chapters', () {
    final File outline = File(
      '${Directory.current.path}/../../services/api/data/grammar_club/outline.json',
    );
    expect(outline.existsSync(), isTrue);
    final Map<String, dynamic> json =
        jsonDecode(outline.readAsStringSync()) as Map<String, dynamic>;
    final GrammarClubGraph graph = GrammarClubGraph.fromOutlineJson(json);
    expect(graph.chapters.length, 22);
    expect(graph.tree, isNotNull);
    expect(graph.tree!.children.length, 3);
    expect(graph.sourceRepo, contains('grammar-club'));
    final GrammarTreeNode mid = graph.tree!.children[1];
    expect(mid.titleZh, contains('中级'));
    expect(mid.children, isNotEmpty);
    expect(mid.children.first.expandable, isTrue);
  });

  test('parses ECS chapter expand payload with section leaves', () {
    final File chapter = File(
      '${Directory.current.path}/../../services/api/data/grammar_club/chapters/14.json',
    );
    expect(chapter.existsSync(), isTrue);
    final Map<String, dynamic> json =
        jsonDecode(chapter.readAsStringSync()) as Map<String, dynamic>;
    final GrammarChapterDetail detail = GrammarChapterDetail.fromJson(json);
    expect(detail.chapter, 14);
    expect(detail.children, isNotEmpty);
    expect(detail.children.first.kind, 'section');
  });
}
