import 'package:common_learn_english/router/rail_branch_stack.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'rapid branch switches preserve elements and respect reduced motion',
    (WidgetTester tester) async {
      Widget view(int index, {bool reduce = false}) => MediaQuery(
        data: MediaQueryData(disableAnimations: reduce),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: RailBranchStack(
            index: index,
            children: const [Text('A'), Text('B')],
          ),
        ),
      );
      await tester.pumpWidget(view(0));
      final Element initial = tester.element(find.text('A'));
      await tester.pumpWidget(view(1));
      expect(tester.getTopLeft(find.text('B')).dy, greaterThan(0));
      await tester.pump(const Duration(milliseconds: 45));
      await tester.pumpWidget(view(0));
      expect(tester.element(find.text('A')), same(initial));
      await tester.pumpWidget(view(1, reduce: true));
      expect(tester.getTopLeft(find.text('B')).dy, 0);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}
