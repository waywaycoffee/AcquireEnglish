import 'package:common_learn_english/features/ai_tutor/presentation/page_companion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Only the current page supplies editable English study text', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              Text('We can learn together.'),
              Offstage(child: Text('Hidden course')),
              Text('private@example.org'),
              TextField(obscureText: true),
            ],
          ),
        ),
      ),
    );
    final page = tester.element(find.byType(Scaffold));
    final material = await currentCompanionPassage(page);
    expect(material.text, 'We can learn together.');
  });
}
