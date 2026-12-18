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
                examples: [(en: 'Birds fly.', zh: '鸟会飞。')],
                pitfall: '留意单复数。',
              ),
            ),
          ),
        ),
      );
      expect(find.text('先找动词。'), findsOneWidget);
      expect(find.text('Birds fly.'), findsNothing);
      await tester.tap(find.byTooltip('下一页'));
      await tester.pumpAndSettle();
      expect(find.text('再找主语。'), findsOneWidget);
      await tester.fling(
        find.byType(PageView),
        Offset(-size.width * 0.62, 0),
        1000,
      );
      await tester.pumpAndSettle();
      expect(find.text('Birds fly.'), findsOneWidget);
      expect(find.text('鸟会飞。'), findsNothing);
      await tester.tap(find.text('查看译文'));
      await tester.pumpAndSettle();
      expect(find.text('鸟会飞。'), findsOneWidget);
      await tester.tap(find.byTooltip('下一页'));
      await tester.pumpAndSettle();
      expect(find.text('留意单复数。'), findsOneWidget);
      await tester.tap(find.byTooltip('上一页'));
      await tester.pumpAndSettle();
      expect(find.text('3 / 4'), findsOneWidget);
    });
  }
}
