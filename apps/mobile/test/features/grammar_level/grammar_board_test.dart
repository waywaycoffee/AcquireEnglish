import 'package:common_learn_english/features/grammar_level/data/grammar_level_models.dart';
import 'package:common_learn_english/features/grammar_level/presentation/widgets/grammar_board.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final Size size in const <Size>[Size(320, 400), Size(1024, 700)]) {
    testWidgets('Board pages, translation and recall at $size', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: GrammarBoard(
              busy: false,
              card: TeachCard(
                title: '主谓结构',
                bodyMd: '先找**动词**。\n再找主语。',
                examples: <({String en, String zh})>[
                  (en: 'Birds fly.', zh: '鸟会飞。'),
                ],
                pitfall: '留意单复数。',
              ),
            ),
          ),
        ),
      );
      expect(find.text('先找动词。\n再找主语。'), findsOneWidget);
      expect(find.text('1 / 1'), findsOneWidget);
      expect(find.textContaining('留意单复数。'), findsOneWidget);
      expect(find.text('Birds fly.'), findsOneWidget);
      expect(find.text('鸟会飞。'), findsNothing);
      await tester.tap(find.text('查看译文'));
      await tester.pumpAndSettle();
      expect(find.text('鸟会飞。'), findsOneWidget);
      await tester.tap(find.text('收起译文'));
      await tester.pumpAndSettle();
      expect(find.text('鸟会飞。'), findsNothing);
    });
  }
  testWidgets('Keep comparisons and examples together, separate new topics', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: GrammarBoard(
            busy: false,
            card: TeachCard(
              title: '时间表达',
              bodyMd:
                  '**for + 一段时间，since + 时间点**\n- for three years\n- since 2015\n\n**already 和 yet**\n- I have already finished it.\n- Have you finished it yet?',
              examples: <({String en, String zh})>[],
              pitfall: null,
            ),
          ),
        ),
      ),
    );
    expect(find.textContaining('since 2015'), findsOneWidget);
    expect(find.text('1 / 2'), findsOneWidget);
    await tester.tap(find.byTooltip('下一页'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Have you finished it yet?'), findsOneWidget);
    await tester.fling(find.byType(PageView), const Offset(460, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);
  });
}
