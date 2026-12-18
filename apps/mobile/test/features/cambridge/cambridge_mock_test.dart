import 'package:common_learn_english/features/cambridge/domain/cambridge_catalog.dart';
import 'package:common_learn_english/features/cambridge/domain/cambridge_mock.dart';
import 'package:common_learn_english/features/cambridge/presentation/cambridge_training.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final level in kCambridgeLevels) {
    test('${level.code} has complete papers and scores omissions', () {
      final papers = mockPapers[level.id]!;
      expect(papers, hasLength(2));
      for (final (index, paper) in papers.indexed) {
        expect(level.writingTasks[index].editorPrompt, isNotEmpty);
        expect(level.speakingTasks[index].brief, isNotEmpty);
        expect(paper.items.where((item) => item.listening), hasLength(2));
        final answers = <int?>[];
        for (final item in paper.items) {
          expect(item.options[item.key], isNotEmpty);
          expect(item.options.toSet(), hasLength(item.options.length));
          expect(item.reason, isNotEmpty);
          answers.add(item.key);
        }
        expect(paper.missed(answers), isEmpty);
        answers[0] = null;
        answers[2] = (paper.items[2].key + 1) % paper.items[2].options.length;
        expect(paper.missed(answers), [0, 2]);
      }
    });
  }

  testWidgets('timeout saves a review and allows targeted retry', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CambridgeTraining(kCambridgeLevels.first),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('开始模考').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tuesday'));
    await tester.pump(const Duration(minutes: 12));
    await tester.pumpAndSettle();
    expect(find.text('客观题答对 1 / 5'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('重练 4 题'));
    await tester.pumpAndSettle();
    expect(find.text('Tuesday'), findsNothing);
    expect(find.text('available'), findsOneWidget);
  });
}
