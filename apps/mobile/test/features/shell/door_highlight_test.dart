import 'package:common_learn_english/features/shell/presentation/door_highlight.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'Each highlight has one action including its image and fits large type',
    (WidgetTester tester) async {
      int taps = 0;
      for (final DoorTheme theme in DoorTheme.values) {
        for (final double scale in <double>[1, 2]) {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: MediaQuery(
                  data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                  child: SizedBox(
                    width: 320,
                    child: DoorHighlight(
                      theme: theme,
                      title: '学习成长',
                      subtitle: '查看六维能力和学习投入',
                      action: '查看成长',
                      onTap: () => taps++,
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(
            find.byType(Image),
            scale == 1 ? findsOneWidget : findsNothing,
          );
          final int before = taps;
          await tester.tap(scale == 1 ? find.byType(Image) : find.text('查看成长'));
          expect(taps, before + 1);
        }
      }
    },
  );
}
