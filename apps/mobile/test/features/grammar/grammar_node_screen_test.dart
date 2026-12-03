import 'package:common_learn_english/features/grammar/data/grammar_club_graph_loader.dart';
import 'package:common_learn_english/features/grammar/domain/grammar_graph.dart';
import 'package:common_learn_english/features/grammar/presentation/grammar_node_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:riverpod/src/framework.dart' show Override;

void main() {
  testWidgets('GrammarNodeScreen renders chinese section id', (
    WidgetTester tester,
  ) async {
    const String id = 'club.ch01.五种单句的基本句型';
    final GrammarChapterDetail detail = GrammarChapterDetail(
      chapter: 1,
      id: 'club.ch01',
      titleZh: '第一章',
      children: const <GrammarGraphNode>[
        GrammarGraphNode(
          id: id,
          titleZh: '五种单句的基本句型',
          kind: 'section',
          definitionZh: '定义',
          examples: <GrammarExample>[
            GrammarExample(sentenceEn: 'John Smith died in World War Two.'),
          ],
        ),
      ],
    );

    // Mimic production: encode on push; GoRouter yields decoded path params.
    // Do NOT Uri.decodeComponent again on Unicode ids.
    final GoRouter router = GoRouter(
      routes: <RouteBase>[
        GoRoute(
          path: '/grammar/node/:id',
          builder: (BuildContext context, GoRouterState state) {
            final String raw = state.pathParameters['id'] ?? '';
            final String nodeId = raw.contains('%')
                ? Uri.decodeComponent(raw)
                : raw;
            return GrammarNodeScreen(nodeId: nodeId);
          },
        ),
      ],
      initialLocation: '/grammar/node/${Uri.encodeComponent(id)}',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          grammarClubChapterProvider(1).overrideWith(
            (Ref ref) async => detail,
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('五种单句'), findsWidgets);
    expect(find.textContaining('John Smith'), findsOneWidget);
  });

  test('Uri.decodeComponent throws on already-decoded Chinese ids', () {
    const String id = 'club.ch01.五种单句的基本句型';
    final String once = Uri.decodeComponent(Uri.encodeComponent(id));
    expect(once, id);
    expect(
      () => Uri.decodeComponent(once),
      throwsA(isA<ArgumentError>()),
    );
  });
}
