import 'package:common_learn_english/features/reading/domain/book_lesson_plan.dart';
import 'package:flutter_test/flutter_test.dart';

BookLessonPlan _plan(
  List<String> pages, {
  String level = 'C',
  int variation = 0,
}) => BookLessonPlan.build(
  title: 'All By Myself',
  level: level,
  pages: pages,
  variation: variation,
);

String _answer(BookCheck check) => check.options[check.correctIndex];

void main() {
  test('a repetitive early reader varies the teaching move and quiz clues', () {
    const List<String> pages = <String>[
      'I read all by myself. I think all by myself.',
      'I color all by myself. I dress all by myself.',
      'I ride all by myself. I listen all by myself.',
      'I play all by myself. I build all by myself.',
    ];
    final BookLessonPlan book = _plan(pages);
    expect(book.scenes[2].question, contains('What can you do'));
    expect(book.scenes[2].shortAnswer, isNull);
    expect(book.scenes.last.question, contains('say it too'));
    expect(book.checks.map(_answer), <String>[
      'think',
      'dress',
      'listen',
      'build',
    ]);
    expect(book.checks.first.question, contains('mind'));
    expect(book.checks[1].question, contains('shirt'));
    expect(book.checks[1].question, contains('I ___ all by myself.'));
    expect(book.checks[2].question, contains('ears'));
    expect(book.checks.last.question, contains('blocks'));
    for (final BookCheck check in book.checks) {
      expect(pages[check.pageIndex], contains(check.evidence));
      expect(check.evidence, contains(_answer(check)));
      expect(check.question, isNot(contains('What can I do without help?')));
    }
    final BookLessonPlan second = _plan(pages, variation: 1);
    expect(second.checks.map(_answer), <String>[
      'read',
      'color',
      'ride',
      'play',
    ]);
    expect(second.checks.first.question, contains('book'));
    expect(second.checks.last.question, contains('toys'));
  });

  test('skips covers, credits, contents, broken OCR and empty pages', () {
    final BookLessonPlan plan = _plan(<String>[
      '',
      'All By Myself',
      'Written by A. B.\nIllustrated by C. D.\nCopyright 2024',
      'Table of Contents\nThe First Day .... 3\nThe Last Day 7\nA New Day',
      'ISBN 123456\nwww.readinga-z.com',
      '我自己来。\n9',
      'F r o g .',
    ]);
    expect(plan.scenes, isEmpty);
    expect(plan.checks, isEmpty);
  });

  test('keeps the source page and meaning through OCR, wrapping and footers', () {
    final BookLessonPlan plan = _plan(<String>[
      'All By Myself',
      '',
      '3 I read all by myself. All By Myself • Level B 10 I think all by myself.\n我自己想。',
      'I can litt\nit.\n我能把它举起来。',
      'I can litt it.',
    ]);
    expect(plan.scenes.map((BookPrompt s) => s.pageIndex), <int>[2, 3]);
    expect(plan.scenes.last.sentence, 'I can lift it.');
    expect(plan.checks.map(_answer), <String>['read', 'think', 'Yes']);
    expect(plan.checks.first.question, contains('sentence 1'));
    expect(plan.checks[1].question, contains('sentence 2'));
  });

  test(
    'uses named objects in early readers, with both Chinese and English OCR',
    () {
      final BookLessonPlan plan = _plan(<String>[
        '英文：I see a bat. 一只蝙蝠。',
        'I see a dog.',
        'I see a cat.',
      ]);
      expect(plan.checks.map(_answer), <String>['bat', 'dog', 'cat']);
      for (final BookCheck check in plan.checks) {
        expect(check.question, contains('What do I see?'));
        expect(
          check.options,
          everyElement(isIn(<String>['bat', 'dog', 'cat'])),
        );
      }
    },
  );

  test(
    'extracts details, positions, numbers and explicit negative answers',
    () {
      final BookLessonPlan plan = _plan(<String>[
        'The crow was very thirsty.',
        'The kitten was under the bed.',
        'I see 10 ducks.',
        'I cannot lift it.',
        'The fox found a bag.',
      ], level: 'J');
      expect(plan.checks.map(_answer), <String>[
        'thirsty',
        'under the bed',
        '10',
        'No',
        'fox',
      ]);
      expect(plan.checks.first.question, 'How did the crow feel?');
      expect(plan.checks[1].question, 'Where was the kitten?');
      expect(plan.checks[2].question, 'How many ducks do I see?');
      expect(plan.checks[3].question, 'Can I lift it?');
      expect(plan.checks.last.question, 'Who or what found a bag?');
      expect(plan.scenes.first.hint, contains('was'));
      expect(plan.scenes.last.sentence, 'The fox found a bag.');
    },
  );

  test('ambiguous or negated clauses do not become affirmative facts', () {
    final BookLessonPlan plan = _plan(<String>[
      'The crow was not thirsty.',
      'I can not jump.',
      'The dog is light. The dog is heavy.',
    ]);
    expect(plan.checks.first.question, contains('___'));
    expect(plan.checks[1].question, contains('___'));
    expect(plan.checks.last.question, contains('sentence 2'));
    expect(_answer(plan.checks.last), 'heavy');
  });

  test(
    'short passages can use exact text recall with evidence, or abstain',
    () {
      final BookLessonPlan empty = _plan(<String>['Clouds drift.']);
      expect(empty.scenes.single.model, 'Clouds drift.');
      expect(empty.checks, isEmpty);
      final BookLessonPlan plan = _plan(<String>[
        'Clouds drift.\nStars shine.',
      ]);
      expect(plan.checks, hasLength(2));
      for (final BookCheck check in plan.checks) {
        expect(
          check.question.toLowerCase().replaceFirst('___', _answer(check)),
          contains(check.evidence.toLowerCase()),
        );
        expect(check.options, hasLength(2));
      }
    },
  );

  test(
    'samples the whole book and rotates interior pages and options on reread',
    () {
      final List<String> pages = <String>[
        for (int i = 2; i < 25; i++) 'I see $i ducks.',
      ];
      final BookLessonPlan first = _plan(pages);
      final BookLessonPlan again = _plan(pages, variation: 1);
      final BookLessonPlan same = _plan(pages, variation: 1);
      for (final BookLessonPlan plan in <BookLessonPlan>[first, again]) {
        expect(plan.scenes, hasLength(4));
        expect(plan.checks, hasLength(5));
        expect(plan.scenes.first.pageIndex, 0);
        expect(plan.scenes.last.pageIndex, pages.length - 1);
        expect(
          plan.checks.map((BookCheck c) => c.question).toSet(),
          hasLength(5),
        );
        for (final BookPrompt scene in plan.scenes) {
          expect(scene.sentence, pages[scene.pageIndex]);
          expect(scene.sentence, contains(scene.word));
          expect(scene.model, isNotEmpty);
          expect(scene.hint, isNotEmpty);
        }
        for (final BookCheck check in plan.checks) {
          expect(check.options.length, inInclusiveRange(2, 4));
          expect(check.options.toSet(), hasLength(check.options.length));
          expect(check.evidence, pages[check.pageIndex]);
          expect(_answer(check), '${check.pageIndex + 2}');
        }
      }
      expect(first.scenes[1].pageIndex, isNot(again.scenes[1].pageIndex));
      expect(first.scenes.first.question, isNot(again.scenes.first.question));
      expect(first.checks.first.options, isNot(again.checks.first.options));
      expect(
        same.checks.map((BookCheck c) => c.options),
        again.checks.map((BookCheck c) => c.options),
      );
    },
  );

  test(
    'handles one-word labels in beginning readers without grading a blank',
    () {
      final BookLessonPlan plan = _plan(<String>[
        'Colors',
        'Red.',
        'Yellow.',
        'Blue.',
        'Green.',
        'The End.',
      ], level: 'RAZ Level AA');
      expect(plan.checks.map(_answer), <String>[
        'red',
        'yellow',
        'blue',
        'green',
      ]);
      for (final BookCheck check in plan.checks) {
        expect(check.options, hasLength(2));
        expect(check.question, isNot(contains('___')));
      }
    },
  );

  test('distinguishes a real negative from a question in a dense passage', () {
    final BookLessonPlan plan = _plan(<String>[
      'I can jump. I cannot jump. Can I swim?',
    ]);
    expect(plan.checks.map(_answer).take(2), <String>['Yes', 'No']);
    expect(plan.checks.last.question, contains('___'));
    expect(plan.checks.map((BookCheck c) => c.question).toSet(), hasLength(3));
  });
}
