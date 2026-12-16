import 'package:common_learn_english/features/exam/data/exam_error_book_store.dart';
import 'package:common_learn_english/features/reading/presentation/companion_review_sheet.dart';
import 'package:common_learn_english/features/words/presentation/word_book_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'a hint without a model cannot save a question as the correction',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: CompanionReviewSheet(
                text: '请结合原文再试一次',
                source: 'Book',
                materialId: 'book',
                mistake: ExamErrorItem(
                  id: 'hint',
                  familyId: '',
                  skill: 'reading',
                  prompt: 'Which boat?',
                  wrongAnswer: 'Red',
                  correctAnswer: '',
                  createdAtMs: 1,
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text('收藏纠错记录'), findsNothing);
      expect(find.text('加入错题本'), findsOneWidget);
      expect(find.text('boat'), findsOneWidget);
    },
  );

  testWidgets(
    'review a correction, save its model and a word, prevent duplicate errors',
    (WidgetTester tester) async {
      final ProviderContainer container = ProviderContainer();
      addTearDown(container.dispose);
      const ExamErrorItem item = ExamErrorItem(
        id: 'id',
        familyId: '',
        skill: 'reading',
        prompt: 'Why?',
        wrongAnswer: 'He thirsty',
        correctAnswer: 'He was thirsty.',
        createdAtMs: 1,
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (BuildContext context) => TextButton(
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    builder: (_) => const CompanionReviewSheet(
                      text: 'Why? He thirsty → He was thirsty.',
                      source: 'Book',
                      materialId: 'book',
                      mistake: item,
                    ),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      Future<void> tap(String label) async {
        await tester.ensureVisible(find.text(label));
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      await tap('open');
      await tap('加入错题本');
      expect(
        container.read(examErrorBookProvider).single.wrongAnswer,
        'He thirsty',
      );
      await tap('open');
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, '已加入错题本'),
            )
            .onPressed,
        isNull,
      );
      await tap('收藏纠错记录');
      final record = container
          .read(wordBookProvider)
          .singleWhere((e) => e.word == 'he was thirsty');
      expect(record.isSchedulable, isTrue);
      expect(record.occurrences.single.sentence, 'He was thirsty.');
      expect(record.occurrences.single.course, '外教纠错');
      expect(record.occurrences.single.chinese, contains('原句：He thirsty'));
      expect(container.read(examErrorBookProvider).single.addedToFsrs, isTrue);
      expect(
        container.read(wordBookProvider).any((e) => e.word == 'he thirsty'),
        isFalse,
      );
      expect(
        container
            .read(wordBookProvider)
            .any((e) => e.favorite && e.word == 'he was thirsty'),
        isTrue,
      );
      await tap('open');
      await tap('thirsty');
      expect(
        container
            .read(wordBookProvider)
            .any((e) => e.favorite && e.word == 'thirsty'),
        isTrue,
      );
      await tester.pump(const Duration(seconds: 10));
    },
  );
}
