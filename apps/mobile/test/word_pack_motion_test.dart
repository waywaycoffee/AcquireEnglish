import 'package:common_learn_english/features/flashcards/presentation/flashcard_open_pack_overlay.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('word pack animates and dismisses without a network request', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final Future<void> opened = playFlashcardOpenPack(
      context: tester.element(find.byType(Scaffold)),
      lemmas: const <String>['apple', 'pear', 'banana'],
      rarity: 'SR',
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('今日词袋'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('apple'), findsOneWidget);
    await tester.pumpAndSettle();
    await opened;
    expect(find.text('今日词袋'), findsNothing);
    expect(find.byType(Scaffold), findsOneWidget);
  });
}
