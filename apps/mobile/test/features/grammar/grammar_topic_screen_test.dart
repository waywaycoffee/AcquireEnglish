import 'package:common_learn_english/features/grammar/data/grammar_knowledge_loader.dart';
import 'package:common_learn_english/features/grammar/domain/grammar_knowledge.dart';
import 'package:common_learn_english/features/grammar/presentation/grammar_topic_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  testWidgets('GrammarTopicScreen renders knowledge item', (tester) async {
    final catalog = GrammarKnowledgeCatalog(
      version: '1',
      items: const [
        GrammarKnowledgeItem(
          id: 'grammar-basic-sentence-complement',
          name: '基本句型及补语',
          level: 'junior',
          parentId: null,
          dependsOn: <String>[],
          tags: <String>['句法'],
          brief: 'brief',
          sourceRef: 'chapter-01',
          isExamKey: true,
        ),
      ],
    );

    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, __) => const SizedBox.shrink(),
        ),
        GoRoute(
          path: '/grammar/topic/:id',
          builder: (BuildContext context, GoRouterState state) {
            final String raw = state.pathParameters['id'] ?? '';
            return GrammarTopicScreen(
              topicId: raw.contains('%') ? Uri.decodeComponent(raw) : raw,
            );
          },
        ),
      ],
      initialLocation: '/grammar/topic/grammar-basic-sentence-complement',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          grammarKnowledgeProvider.overrideWith((ref) async => catalog),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('基本句型'), findsWidgets);
  });
}
