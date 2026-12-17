import 'dart:convert';
import 'dart:io';
import 'package:common_learn_english/features/grammar/data/grammar_knowledge_loader.dart';
import 'package:common_learn_english/features/grammar/domain/grammar_knowledge.dart';
import 'package:common_learn_english/features/grammar_level/data/grammar_level_api.dart';
import 'package:common_learn_english/features/grammar_level/data/grammar_level_models.dart';
import 'package:common_learn_english/features/grammar_level/domain/grammar_point_knowledge.dart';
import 'package:common_learn_english/features/grammar_level/grammar_level_routes.dart';
import 'package:common_learn_english/features/grammar_level/presentation/grammar_path_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  final Map<String, dynamic> pack =
      jsonDecode(
            File(
              'assets/data/grammar/grammar_level/pack.live.json',
            ).readAsStringSync(),
          )
          as Map<String, dynamic>;
  final GrammarKnowledgeCatalog catalog = GrammarKnowledgeCatalog.fromJson(
    jsonDecode(
          File('assets/data/grammar/grammar_knowledge.json').readAsStringSync(),
        )
        as Map<String, dynamic>,
  );
  test('all old chapters are included in the live path', () {
    final Set<String> covered = <String>{
      for (final dynamic point in pack['points'] as List<dynamic>)
        ...knowledgeIdsForGrammarPoint(
          (point as Map<String, dynamic>)['id'] as String,
        ),
    };
    expect(
      covered,
      catalog.items.map((GrammarKnowledgeItem item) => item.id).toSet(),
    );
    expect(knowledgeIdsForGrammarPoint('G-PRES-PERFECT'), <String>[
      'grammar-tense',
    ]);
    expect(
      knowledgeIdsForGrammarPoint('G-ADVERBIAL-CLAUSE-REDUCTION').length,
      2,
    );
  });
  testWidgets(
    'path link opens path; knowledge stays inside node and locked stages stay locked',
    (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(500, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      const GrammarPointNode point = GrammarPointNode(
        id: 'G-BASIC-SENTENCE-COMPLEMENT',
        title: '基本句型及补语',
        summary: '先学句子骨架',
        state: 'available',
        stars: 0,
        maxStars: 3,
        isExamKey: true,
        levels: <GrammarLevelNode>[
          GrammarLevelNode(
            id: 'teach-1',
            kind: 'teach',
            title: '认识句型',
            state: 'available',
            bestStars: 0,
          ),
          GrammarLevelNode(
            id: 'drill-1',
            kind: 'drill',
            title: '句型练习',
            state: 'locked',
            bestStars: 0,
          ),
        ],
      );
      final GoRouter router = GoRouter(
        initialLocation: '/grammar/path',
        routes: <RouteBase>[
          GoRoute(
            path: '/grammar',
            builder: (_, __) => const GrammarPathScreen(),
          ),
          grammarLevelRoutes.first,
          GoRoute(
            path: '/grammar/level/:id',
            builder: (_, GoRouterState state) =>
                Scaffold(body: Text('打开关卡 ${state.pathParameters['id']}')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            grammarPathProvider.overrideWith(
              (Ref ref) async => const GrammarPath(
                packTitle: '语法闯关',
                nextLevelId: 'teach-1',
                units: <GrammarUnit>[
                  GrammarUnit(
                    id: 'unit-1',
                    title: '句子起步',
                    points: <GrammarPointNode>[point],
                  ),
                ],
              ),
            ),
            grammarKnowledgeProvider.overrideWith((Ref ref) async => catalog),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('语法闯关'), findsOneWidget);
      expect(find.text('1 个知识点 · 2 关'), findsOneWidget);
      await tester.tap(find.text('继续闯关 · 基本句型及补语'));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('打开关卡 teach-1'), findsOneWidget);
      router.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(find.text('句子起步'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('知识讲解'), findsOneWidget);
      expect(find.text(catalog.items.first.brief), findsOneWidget);
      expect(find.text('记一次练习'), findsNothing);
      final Finder locked = find.byKey(
        const ValueKey<String>('grammar-stage-drill-1'),
      );
      expect(tester.widget<ListTile>(locked).onTap, isNull);
      final Finder teach = find.byKey(
        const ValueKey<String>('grammar-stage-teach-1'),
      );
      await tester.ensureVisible(teach);
      await tester.tap(teach);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('打开关卡 teach-1'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
