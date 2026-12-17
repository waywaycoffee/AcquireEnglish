import 'dart:async';
import 'package:common_learn_english/features/grammar/data/grammar_knowledge_loader.dart';
import 'package:common_learn_english/features/grammar/domain/grammar_knowledge.dart';
import 'package:common_learn_english/features/grammar_level/data/grammar_level_api.dart';
import 'package:common_learn_english/features/grammar_level/data/grammar_level_models.dart';
import 'package:common_learn_english/features/grammar_level/presentation/grammar_level_screen.dart';
import 'package:common_learn_english/features/grammar_level/presentation/widgets/grammar_lesson_text.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class FakeGrammarApi extends GrammarLevelApi {
  FakeGrammarApi({this.passed = true, this.fillPair = false, this.locked = false}) : super(Dio());
  List<TeachCard> lessons = [];
  final bool passed;
  final bool fillPair;
  final bool locked;
  final Completer<String?> viewed = Completer<String?>();
  int viewCalls = 0;
  @override
  Future<String?> markViewed(String levelId) {
    viewCalls++;
    return viewed.future;
  }

  @override
  Future<GrammarPath> fetchPath() async => const GrammarPath(
    packTitle: 'path',
    nextLevelId: null,
    units: <GrammarUnit>[],
  );
  @override
  Future<GrammarLevelDetail> fetchLevel(String levelId) async =>
      GrammarLevelDetail(
        levelId: levelId,
        kind: levelId == 'teach' ? 'teach' : 'drill',
        title: levelId,
        pointId: 'G-TEST',
        pointTitle: 'Test grammar',
        summary: '',
        teachCards: lessons,
        bestStars: 0,
        state: locked ? 'locked' : 'available',
        nextLevelId: 'stale-next',
        items: <GrammarItem>[
          if (fillPair) ...<GrammarItem>[
            for (int i = 1; i <= 2; i++)
              GrammarItem(
                id: 'fill-$i',
                type: 'fill_blank',
                difficulty: 1,
                stem: 'fill-question-$i',
                explanation: '',
                payload: const <String, dynamic>{
                  'template': 'Answer {{b1}}',
                  'blanks': <Map<String, dynamic>>[
                    {'id': 'b1', 'cue': 'verb'},
                  ],
                },
              ),
          ] else
            GrammarItem(
              id: 'q-$levelId',
              type: 'choice',
              difficulty: 1,
              stem: 'question-$levelId',
              explanation: '',
              payload: const <String, dynamic>{
                'options': <Map<String, dynamic>>[
                  {'id': 'A', 'text': 'answer'},
                ],
              },
            ),
        ],
      );
  @override
  Future<SubmitResult> submit(
    String levelId,
    Map<String, dynamic> responses, {
    int hintsUsed = 0,
    int durationS = 0,
  }) async => SubmitResult(
    stars: passed ? 3 : 0,
    bestStars: passed ? 3 : 0,
    passed: passed,
    accuracy: passed ? 1 : 0,
    nextLevelId: 'server-next',
    pointState: 'in_progress',
    feedback: <SubmitFeedback>[
      SubmitFeedback(itemId: 'q-$levelId', correct: passed, answer: 'correct answer',
        explanation: 'Grammar explanation', reason: passed ? '' : 'Check verb form'),
    ],
  );
}

Future<GoRouter> mount(
  WidgetTester tester,
  FakeGrammarApi api,
  String initial,
) async {
  final GoRouter router = GoRouter(
    initialLocation: '/level/$initial',
    routes: <RouteBase>[
      GoRoute(
        path: '/level/:id',
        builder: (_, GoRouterState state) =>
            GrammarLevelScreen(levelId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/grammar/level/:id',
        builder: (_, GoRouterState state) =>
            GrammarLevelScreen(levelId: state.pathParameters['id']!),
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        grammarLevelApiProvider.overrideWithValue(api),
        grammarKnowledgeProvider.overrideWith(
          (Ref ref) async => const GrammarKnowledgeCatalog(
            version: '1',
            items: <GrammarKnowledgeItem>[],
          ),
        ),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

void main() {
  testWidgets('classroom reveals one step, allows retry and gates completion', (tester) async {
    final api = FakeGrammarApi()
      ..lessons = [
        for (final title in ['第一步', '第二步'])
          TeachCard(title: title, bodyMd: '先找动词', examples: const [
            (en: 'Birds fly.', zh: '鸟飞。'),
            (en: 'Dogs run.', zh: '狗跑。'),
          ], pitfall: '注意动词'),
      ];
    final router = await mount(tester, api, 'teach');
    addTearDown(router.dispose);
    expect(find.text('第二步'), findsNothing);
    expect(find.text('Mia · 语法课堂'), findsOneWidget);
    await tester.tap(find.text('前往下一站'));
    await tester.pumpAndSettle();
    expect(find.text('第二步'), findsOneWidget);
    await tester.tap(find.text('开始随堂挑战'));
    await tester.pumpAndSettle();
    for (final next in ['前往下一站', '学会了，去练习']) {
      await tester.tap(find.text('Birds fly.'));
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
      expect(api.viewCalls, 0);
      await tester.tap(find.text('Dogs run.'));
      await tester.pumpAndSettle();
      expect(find.textContaining('答对了'), findsOneWidget);
      await tester.tap(find.text(next));
      await tester.pumpAndSettle();
    }
    expect(api.viewCalls, 1);
  });

  testWidgets(
    'teaching completion is single-flight and opens server-confirmed practice',
    (WidgetTester tester) async {
      final FakeGrammarApi api = FakeGrammarApi();
      final GoRouter router = await mount(tester, api, 'teach');
      addTearDown(router.dispose);
      await tester.tap(find.text('学会了，去练习'));
      await tester.pump();
      expect(api.viewCalls, 1);
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      api.viewed.complete('server-next');
      await tester.pumpAndSettle();
      expect(find.text('question-server-next'), findsOneWidget);
      expect(find.text('question-stale-next'), findsNothing);
    },
  );
  for (final bool passed in <bool>[false, true]) {
    testWidgets('submission result controls next stage: passed=$passed', (
      WidgetTester tester,
    ) async {
      final FakeGrammarApi api = FakeGrammarApi(passed: passed);
      final GoRouter router = await mount(tester, api, 'drill');
      addTearDown(router.dispose);
      await tester.tap(find.text('answer'));
      await tester.pump();
      await tester.tap(find.text('交卷'));
      await tester.pumpAndSettle();
      if (!passed) {
        expect(find.text('下一关'), findsNothing);
        expect(find.text('返回路径'), findsOneWidget);
      } else {
        await tester.tap(find.text('下一关'));
        await tester.pumpAndSettle();
        expect(find.text('question-server-next'), findsOneWidget);
        expect(find.text('question-stale-next'), findsNothing);
        expect(find.text('交卷'), findsOneWidget);
      }
    });
  }
  testWidgets(
    'consecutive fill questions do not reuse the previous answer field',
    (WidgetTester tester) async {
      final FakeGrammarApi api = FakeGrammarApi(fillPair: true);
      final GoRouter router = await mount(tester, api, 'drill');
      addTearDown(router.dispose);
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.textCapitalization, TextCapitalization.none);
      expect(field.autocorrect, isFalse);
      expect(field.enableSuggestions, isFalse);
      expect(field.style!.fontSize, greaterThanOrEqualTo(20));
      await tester.enterText(find.byType(TextField), 'first answer');
      await tester.pump();
      await tester.tap(find.text('下一题'));
      await tester.pumpAndSettle();
      expect(find.text('fill-question-2'), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
    },
  );
  testWidgets('previous question restores saved answers without submitting', (tester) async {
    final api = FakeGrammarApi(fillPair: true);
    final router = await mount(tester, api, 'drill');
    addTearDown(router.dispose);
    await tester.enterText(find.byType(TextField), 'saved answer');
    await tester.pump();
    await tester.tap(find.text('下一题'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'second answer');
    await tester.pump();
    await tester.tap(find.text('上一题'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'saved answer');
    await tester.tap(find.text('下一题'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'second answer');
  });
  testWidgets('result includes original question, selected text and explanation', (tester) async {
    final router = await mount(tester, FakeGrammarApi(passed: false), 'drill');
    addTearDown(router.dispose);
    await tester.tap(find.text('answer'));
    await tester.pump();
    await tester.tap(find.text('交卷'));
    await tester.pumpAndSettle();
    expect(find.text('question-drill'), findsOneWidget);
    expect(find.text('你的答案：answer'), findsOneWidget);
    expect(find.text('正确答案：correct answer'), findsOneWidget);
    expect(find.text('Grammar explanation'), findsOneWidget);
  });
  testWidgets('locked deep link cannot start questions', (tester) async {
    final router = await mount(tester, FakeGrammarApi(locked: true), 'drill');
    addTearDown(router.dispose);
    expect(find.text('完成前面的关卡后，再来挑战这一关'), findsOneWidget);
    expect(find.text('question-drill'), findsNothing);
    expect(find.text('交卷'), findsNothing);
  });
  testWidgets(
    'teaching formatting displays emphasis and mistakes without literal markers',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: GrammarLessonText('**重点**，~~错误~~，`example`')),
        ),
      );
      final Text text = tester.widget<Text>(find.byType(Text));
      expect(text.textSpan!.toPlainText(), '重点，错误，example');
      expect(tester.takeException(), isNull);
    },
  );
}
