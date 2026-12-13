import 'package:common_learn_english/features/exam/data/exam_error_book_store.dart';
import 'package:common_learn_english/features/reading/presentation/companion_review_sheet.dart';
import 'package:common_learn_english/features/words/presentation/word_book_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
