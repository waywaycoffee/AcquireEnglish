import 'package:common_learn_english/features/shared/presentation/learning_motion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'rapid switches ignore stale content and settle immediately with reduced motion',
    (tester) async {
      int? tapped;
      Widget view(int step, {bool reduce = false}) => MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduce),
          child: Center(
            child: LessonSwap(
              child: GestureDetector(
                key: ValueKey(step),
                onTap: () => tapped = step,
                child: Text('step $step'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpWidget(view(1));
      await tester.pumpWidget(view(2));
      await tester.pump(const Duration(milliseconds: 30));
      await tester.pumpWidget(view(3));
      await tester.pump(const Duration(milliseconds: 20));
      expect(find.text('step 1').hitTestable(), findsNothing);
      await tester.tap(find.text('step 3'));
      expect(tapped, 3);
      await tester.pumpWidget(view(4, reduce: true));
      expect(find.byType(AnimatedSwitcher), findsNothing);
      expect(find.text('step 3'), findsNothing);
      expect(find.text('step 4'), findsOneWidget);
    },
  );
}
