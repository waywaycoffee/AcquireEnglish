import 'package:common_learn_english/features/digital_human/domain/semantic_motion.dart';
import 'package:common_learn_english/features/grammar_level/presentation/widgets/grammar_teacher.dart';
import 'package:common_learn_english/features/shared/presentation/learning_motion.dart';
import 'package:common_learn_english/features/shared/presentation/prize_burst.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('teacher picks a gesture for each lesson cue', () {
    expect(grammarGesture('今天学句型', 0), StageAction.welcome);
    expect(grammarGesture('注意：动词的位置', 1), StageAction.point);
    expect(grammarGesture('比如，Birds fly.', 2), StageAction.read);
    expect(grammarGesture('哪个是主语？', 3), StageAction.think);
  });

  for (final quiet in [false, true]) {
    testWidgets('shared cover goes out and back, reduced=$quiet', (
      tester,
    ) async {
      Widget cover(double size) => MediaQuery(
        data: MediaQueryData(disableAnimations: quiet),
        child: LearningHero(
          tag: 'book',
          child: SizedBox.square(dimension: size),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => Center(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => Navigator.push(
                  ctx,
                  MaterialPageRoute<void>(
                    builder: (_) => Center(child: cover(40)),
                  ),
                ),
                child: cover(110),
              ),
            ),
          ),
        ),
      );
      expect(find.byType(Hero), quiet ? findsNothing : findsOneWidget);
      await tester.tap(find.byType(GestureDetector).last);
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(LearningHero)).width, 40);
      Navigator.of(tester.element(find.byType(LearningHero))).pop();
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(LearningHero)).width, 110);
    });
    for (final style in [PrizeStyle.ticket, PrizeStyle.medal]) {
      testWidgets('single $style reveal reduced=$quiet', (tester) async {
        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(disableAnimations: quiet),
            child: PrizeBurst(
              style: style,
              child: const SizedBox.square(dimension: 98),
            ),
          ),
        );
        expect(
          find.byType(TweenAnimationBuilder<double>),
          quiet ? findsNothing : findsOneWidget,
        );
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
        expect(tester.hasRunningAnimations, isFalse);
      });
    }
  }
}
