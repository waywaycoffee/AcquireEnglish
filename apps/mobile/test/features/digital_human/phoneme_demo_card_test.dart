import 'package:common_learn_english/features/digital_human/presentation/widgets/phoneme_demo_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('mouth demo plays again after returning to neutral', (
    WidgetTester tester,
  ) async {
    const String dir = 'assets/img/digital_human/mia/phoneme';
    await tester.pumpWidget(
      const MaterialApp(home: Center(child: Text('Preload'))),
    );
    final BuildContext context = tester.element(find.text('Preload'));
    await tester.runAsync(() async {
      await precacheImage(const AssetImage('$dir/neutral_closeup.webp'), context);
      await precacheImage(const AssetImage('$dir/th_closeup.webp'), context);
    });

    await tester.pumpWidget(
      const MaterialApp(home: Center(child: PhonemeDemoCard(phoneme: '/θ/'))),
    );
    final Finder card = find.byType(PhonemeDemoCard);
    final Finder target = find.descendant(of: card, matching: find.byType(Opacity));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 650));
    expect(tester.widget<Opacity>(target).opacity, 1);
    await tester.pump(const Duration(seconds: 1));
    expect(tester.widget<Opacity>(target).opacity, 0);

    await tester.tap(card);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 650));
    expect(tester.widget<Opacity>(target).opacity, 1);
  });
}
