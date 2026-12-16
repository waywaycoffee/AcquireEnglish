import 'package:common_learn_english/features/reading/domain/book_lesson.dart';
import 'package:common_learn_english/features/reading/domain/book_lesson_plan.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final BookLessonPlan plan = BookLessonPlan.build(
    title: 'Fox',
    level: 'B',
    pages: const <String>['The fox was thirsty.', 'The bag was heavy.'],
  );

  BookLesson lesson({bool zh = true, BookLesson? saved}) => BookLesson(
    title: 'Fox',
    level: 'B',
    plan: plan,
    chineseTeacher: zh,
    previous: saved?.snapshot(),
    resume: saved != null,
  );

  test(
    'one checkpoint can change teaching language without losing the task',
    () {
      final BookLesson zh = lesson();
      expect(zh.opening, contains('感受'));
      expect(zh.tutorPrompt('口渴'), isNull);
      expect(zh.tutorPrompt('他想喝水'), startsWith('你是陪孩子共读的中教。'));
      final BookLesson english = lesson(zh: false, saved: zh);
      expect(english.question, plan.scenes.first.question);
      expect(english.tutorPrompt('He wants water.'), startsWith('你是陪孩子共读的外教。'));
      final BookLesson again = lesson(saved: english);
      expect(again.question, zh.question);
      expect(again.answer('口渴'), contains('形容'));
      expect(again.pageIndex, 1);
      expect(again.attempts, 0);
    },
  );

  test(
    'Chinese explanations, repeated asides, English echo and bounded quiz share one cursor',
    () {
      final BookLesson zh = lesson();
      expect(zh.answer('thirsty 是什么意思'), contains('喝水'));
      expect(zh.answer('thirsty 是什么意思'), isNot(contains(zh.question)));
      expect(zh.scene, 0);
      expect(zh.answer('示范一下'), contains('跟我读'));
      expect(zh.echo, plan.scenes.first.sentence);
      zh.answer(zh.echo);
      zh.answer('重');
      expect(zh.stage, LessonStage.opinion);
      final String instruction = zh.answer('我喜欢狐狸，因为它很可爱');
      expect(zh.stage, LessonStage.words);
      expect(instruction, contains('口渴'));
      expect(instruction, contains(zh.target.sentence));
      zh.answer(zh.target.sentence);
      zh.answer(zh.target.sentence);
      expect(zh.stage, LessonStage.quiz);
      final BookCheck first = zh.check!;
      expect(zh.checkQuestion, contains('感受'));
      zh.answer(first.correctIndex == 0 ? '我选第一个' : '我选第二个');
      expect(zh.correct, 1);
      zh.answer('重');
      expect(zh.stage, LessonStage.reflection);
      expect(zh.answer('我记住了两个词'), contains('今天就读到这里'));
      expect(zh.finished, isTrue);
      expect(zh.answer('再问一次'), zh.summary);
    },
  );
}
