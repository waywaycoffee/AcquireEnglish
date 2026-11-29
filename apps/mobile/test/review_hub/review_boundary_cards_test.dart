import 'package:common_learn_english/features/review_hub/presentation/widgets/review_boundary_cards.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('ReviewBoundaryCard empty + saveFailed copy', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: <Widget>[
              ReviewBoundaryCard(
                kind: ReviewBoundaryKind.empty,
                onPrimary: () {},
              ),
              ReviewBoundaryCard(
                kind: ReviewBoundaryKind.saveFailed,
                onPrimary: () {},
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.text('从喜欢的内容开始'), findsOneWidget);
    expect(find.text('这条评分还没有保存'), findsOneWidget);
    expect(find.text('重试保存'), findsOneWidget);
  });
}
