import 'package:common_learn_english/features/phrases/presentation/private_reference_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('separated verb self-check $brightness', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: const ReferencePractice(
            row: {
              'prompt': 'Please ____ the toys ____.',
              'answers': '["pick","up"]',
              'hint': '请把玩具捡起来。',
            },
          ),
        ),
      );
      expect(find.text('Please pick the toys up.'), findsNothing);
      await tester.enterText(find.byType(TextField).first, ' PICK ');
      await tester.tap(find.text('核对答案'));
      await tester.pumpAndSettle();
      expect(find.textContaining('和参考答案不同'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, 'up');
      await tester.tap(find.text('核对答案'));
      await tester.pumpAndSettle();
      expect(find.text('全部答对了！'), findsOneWidget);
      expect(find.text('Please pick the toys up.'), findsOneWidget);
    });
  }
}
