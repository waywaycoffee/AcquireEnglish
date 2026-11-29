import 'package:common_learn_english/features/grammar/data/grammar_club_graph_loader.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('loads grammar-club graph seed with 22 chapters', () async {
    final graph = await loadGrammarClubGraph();
    expect(graph.chapters.length, 22);
    expect(graph.nodes.length, greaterThan(100));
    expect(graph.edges.length, greaterThan(100));
    expect(graph.sourceRepo, contains('grammar-club'));
    expect(graph.byId('club.ch14'), isNotNull);
    expect(graph.sectionsOfChapter(14), isNotEmpty);
    expect(graph.scaffoldLeaves(), isNotEmpty);
  });
}
