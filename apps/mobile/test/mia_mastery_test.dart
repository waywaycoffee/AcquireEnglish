import 'package:common_learn_english/features/grammar_level/presentation/grammar_level_screen.dart';
import 'package:common_learn_english/features/grammar_level/data/grammar_level_models.dart';
import 'package:common_learn_english/features/exam/data/exam_error_book_store.dart';
import 'package:common_learn_english/features/reading/presentation/mia_correction_dialog.dart';
import 'package:common_learn_english/features/shared/presentation/mastery_fx.dart';
import 'package:common_learn_english/features/shared/audio/success_sfx.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

void main() {
  const item = ExamErrorItem(
    id: 'err',
    familyId: '',
    skill: 'reading',
    prompt: 'Look',
    wrongAnswer: 'I likes milk.',
    correctAnswer: 'I like milk.',
    createdAtMs: 1,
    note: '主语 I 后用动词原形',
  );
  test(
    'repeated corrections preserve FSRS membership, restore and re-open',
    () async {
      final box = ProviderContainer();
      addTearDown(box.dispose);
      final store = box.read(examErrorBookProvider.notifier);
      await store.add(item);
      await store.markFsrs(item.id);
      await store.add(item);
      await store.setMastered(item.id, true);
      final entry = box.read(examErrorBookProvider).single;
      expect(ExamErrorItem.fromJson(entry.toJson()).mastered, isTrue);
      await store.add(item);
      expect(box.read(examErrorBookProvider).single.mastered, isFalse);
      expect(box.read(examErrorBookProvider).single.addedToFsrs, isTrue);
    },
  );
  testWidgets(
    'Mia dialog compares answer, explains it, slash animation exits',
    (tester) async {
      SuccessSfx.instance.enabled = false;
      addTearDown(() => SuccessSfx.instance.enabled = true);
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: Text('root'))),
      );
      final ctx = tester.element(find.text('root'));
      showMiaCorrection(ctx, item, saved: true);
      await tester.pumpAndSettle();
      expect(find.text(item.correctAnswer, findRichText: true), findsOneWidget);
      expect(find.text(item.wrongAnswer, findRichText: true), findsOneWidget);
      expect(find.text(item.note), findsOneWidget);
      await tester.tap(find.text('明白了，继续'));
      await tester.pumpAndSettle();
      showMasteryFx(ctx, mistake: true);
      await tester.pump();
      expect(find.textContaining('斩掉错题'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.textContaining('斩掉错题'), findsNothing);
    },
  );
  testWidgets(
    'IT-BSC-12 removing is submits the surviving verb and supports undo',
    (tester) async {
      dynamic answer;
      final question = GrammarItem.fromJson({
        'id': 'IT-BSC-12',
        'type': 'error_fix',
        'payload': <String, dynamic>{
          'sentence': 'My father is works in a hospital.',
          'error_span': [10, 18],
        },
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GrammarErrorFixBody(
              item: question,
              answer: null,
              onChanged: (value) => answer = value,
            ),
          ),
        ),
      );
      await tester.tap(find.text('is'));
      await tester.pump();
      await tester.tap(find.text('去掉 is'));
      await tester.pump();
      expect(answer['span'], [10, 18]);
      expect(answer['replacement'], 'works');
      expect(find.text('修改后：My father works in a hospital.'), findsOneWidget);
      await tester.tap(find.text('撤销去掉'));
      await tester.pump();
      expect(answer['deleteSpan'], isNull);
    },
  );
}
