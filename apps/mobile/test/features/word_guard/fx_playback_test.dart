import 'package:common_learn_english/features/word_guard/domain/word_guard_fx_atlas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const WordGuardFxAnim anim = WordGuardFxAnim(
    name: 'reward',
    fps: 5,
    frameSize: Size(10, 10),
    frames: <WordGuardFxFrame>[
      WordGuardFxFrame(0, Rect.fromLTWH(0, 0, 10, 10)),
      WordGuardFxFrame(0, Rect.fromLTWH(10, 0, 10, 10)),
    ],
  );
  testWidgets(
    'one-shot interpolates, clears last frame and replays on a new event',
    (WidgetTester tester) async {
      Widget event(int id) =>
          WordGuardFxSprite(key: ValueKey<int>(id), anim: anim, repeat: false);
      await tester.pumpWidget(event(1));
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        tester
            .widgetList<Opacity>(find.byType(Opacity))
            .map((Opacity o) => o.opacity),
        everyElement(closeTo(.5, .01)),
      );
      expect(find.byType(WordGuardFxFrameView), findsNWidgets(2));
      await tester.pump(const Duration(milliseconds: 310));
      expect(find.byType(WordGuardFxFrameView), findsNothing);
      await tester.pumpWidget(event(2));
      expect(find.byType(WordGuardFxFrameView), findsWidgets);
      await tester.pumpAndSettle();
      expect(find.byType(WordGuardFxFrameView), findsNothing);
    },
  );
  testWidgets('loop stays visible after a complete cycle', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const WordGuardFxSprite(anim: anim));
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.byType(WordGuardFxFrameView), findsWidgets);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
