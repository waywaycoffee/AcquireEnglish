import 'package:common_learn_english/features/reading/domain/book_lesson.dart';
import 'package:common_learn_english/features/reading/domain/book_lesson_plan.dart';
import 'package:flutter_test/flutter_test.dart';

const BookPrompt _fox = BookPrompt(
  question: 'How did the fox feel?',
  hint: 'He wanted a drink.',
  model: 'He was thirsty.',
  sentence: 'The little fox was very thirsty.',
  word: 'thirsty',
  pageIndex: 1,
);
const BookPrompt _bag = BookPrompt(
  question: 'What did he find?',
  hint: 'It was hard to lift.',
  model: 'He found a heavy bag.',
  sentence: 'He found a heavy bag.',
  word: 'heavy',
  pageIndex: 4,
);
const BookCheck _weight = BookCheck(
  pageIndex: 4,
  question: 'How was the bag?',
  options: <String>['red', 'light', 'heavy', 'soft'],
  correctIndex: 2,
  evidence: 'He found a heavy bag.',
  word: 'heavy',
);
const BookCheck _feeling = BookCheck(
  pageIndex: 1,
  question: 'The fox was very ___.',
  options: <String>['thirsty', 'sleepy', 'angry'],
  correctIndex: 0,
  evidence: 'The little fox was very thirsty.',
  word: 'thirsty',
);
const BookLessonPlan _plan = BookLessonPlan(
  scenes: <BookPrompt>[_fox, _bag],
  checks: <BookCheck>[_weight, _feeling],
);

BookLesson _lesson({
  BookLessonPlan plan = _plan,
  Map<String, dynamic>? previous,
  bool resume = false,
  int round = 0,
}) => BookLesson(
  title: 'The Little Fox',
  level: 'D',
  plan: plan,
  previous: previous,
  resume: resume,
  round: round,
);

BookLesson _opinion() => _lesson()
  ..answer(_fox.sentence)
  ..answer(_bag.sentence);

BookLesson _quiz() => _opinion()
  ..answer('I like the fox because he is brave.')
  ..answer('I am thirsty.')
  ..answer('My bag is heavy.');

void main() {
  test('counts are not mistaken for the number of an option', () {
    const BookCheck count = BookCheck(
      question: 'How many?',
      options: <String>['3', '4', '2'],
      correctIndex: 2,
      pageIndex: 0,
      evidence: 'I see 2 birds.',
      word: 'birds',
    );
    expect(BookLesson.choice('2', count), 2);
    expect(BookLesson.choice('1', count), isNull);
    expect(BookLesson.choice('option 1', count), 0);
  });
  test(
    'short fact answers get a local prompt and model without quiz scoring',
    () {
      final BookLessonPlan plan = BookLessonPlan.build(
        title: 'Fox',
        level: 'B',
        pages: const <String>['The fox was thirsty.', 'The bird was sad.'],
      );
      final BookLesson lesson = _lesson(plan: plan);
      expect(lesson.tutorPrompt('happy'), isNull);
      expect(lesson.answer('happy'), contains(plan.scenes.first.hint));
      expect(lesson.scene, 0);
      expect(lesson.tutorPrompt('The fox feel happy.'), isNotNull);
      expect(lesson.tutorPrompt('thirsty.'), isNull);
      expect(lesson.answer('thirsty.'), contains('The fox was thirsty.'));
      expect(lesson.scene, 1);
      lesson
        ..answer('happy')
        ..answer('happy');
      expect(lesson.echo, 'The bird was sad.');
      expect(lesson.attempts, 0);
      expect(lesson.mistake, isNull);
    },
  );

  test(
    'a word missed outside this round’s selection still has its own page',
    () {
      final BookLessonPlan plan = BookLessonPlan.build(
        title: 'Story',
        level: 'D',
        variation: 1,
        pages: const <String>[
          'The fox was thirsty.',
          'The crow was sad.',
          'The boy was angry.',
          'The car was red.',
          'The bag was heavy.',
          'The light was green.',
          'The ball was blue.',
        ],
        reviewWords: const <String>['nonexistent', 'heavy'],
      );
      final BookLesson lesson = _lesson(plan: plan, round: 1);
      expect(lesson.opening, contains('heavy'));
      expect(lesson.words.first.sentence, 'The bag was heavy.');
      expect(lesson.words.first.pageIndex, 4);
      expect(lesson.words.map((BookPrompt p) => p.word).toSet(), hasLength(2));
    },
  );

  test(
    'a vocabulary aside or a cloud explanation returns to the exact task',
    () {
      final BookLesson lesson = _lesson();
      final Map<String, dynamic> saved = lesson.snapshot();
      expect(lesson.tutorPrompt('What does thirsty mean?'), isNull);
      expect(lesson.vocabularyRequest('thirsty 是什么意思？'), 'thirsty');
      final String local = lesson.answer('What does thirsty mean?');
      expect(local, contains('drink'));
      expect(local, endsWith(_fox.question));
      expect(lesson.tutorPrompt('Why does he need water?'), isNotNull);
      final String reply = lesson.answer(
        'Why does he need water?',
        feedback: 'He is thirsty. What happens next?',
      );
      expect(reply, contains('He is thirsty.'));
      expect(reply, isNot(contains('What happens next?')));
      expect(reply, endsWith(_fox.question));
      expect(
        lesson.answer('What does forest mean?', translation: '森林'),
        contains('森林'),
      );
      expect(lesson.answer('Could you repeat that?'), _fox.question);
      expect(lesson.snapshot(), saved);
    },
  );

  test('hints lead to a model and a shorter echo before moving on', () {
    final BookLesson lesson = _lesson();
    expect(lesson.answer("I don't know."), _fox.hint);
    expect(lesson.echoing, isFalse);
    expect(lesson.answer('示范一下'), contains(_fox.sentence));
    expect(lesson.echo, _fox.sentence);
    final BookLesson resumed = _lesson(
      previous: lesson.snapshot(),
      resume: true,
    );
    expect(resumed.question, lesson.question);
    resumed.answer('the rabbit');
    expect(resumed.scene, 0);
    resumed.answer('the bear');
    expect(resumed.echo, isNotEmpty);
    expect(resumed.echo.length, lessThan(_fox.sentence.length));
    expect(_fox.sentence, startsWith(resumed.echo));
    resumed.answer(resumed.echo);
    expect(resumed.question, _bag.question);
    expect(resumed.echoing, isFalse);
    expect(resumed.pageIndex, _bag.pageIndex);
  });

  test('an unrecognized short echo ends even after resuming the lesson', () {
    final BookLesson lesson = _lesson()
      ..answer('示范一下')
      ..answer("I don't know")
      ..answer('The little dog.');
    expect(lesson.echo, 'The little fox was');
    expect(lesson.misses, 1);
    final BookLesson restored = _lesson(
      previous: lesson.snapshot(),
      resume: true,
    );
    expect(restored.answer('Can you repeat the question?'), restored.question);
    expect(restored.misses, 1);
    final String next = restored.answer("I don't know");
    expect(next, contains(_fox.sentence));
    expect(next, endsWith(_bag.question));
    expect(next, isNot(contains('Say it with me')));
    expect(restored.echoing, isFalse);
    expect(restored.scene, 1);
    expect(restored.attempts, 0);
    expect(restored.correct, 0);
    expect(restored.mistake, isNull);
    expect(restored.weak, isEmpty);
  });

  test('a complete response still counts after the cue was shortened', () {
    final BookLesson lesson = _lesson()
      ..answer('示范一下')
      ..answer('Help me');
    expect(lesson.echo, 'The little fox was');
    expect(lesson.tutorPrompt(_fox.sentence), isNull);
    expect(lesson.answer(_fox.sentence), contains('matches the example'));
    expect(lesson.question, _bag.question);
  });

  test(
    'requests for help can carry a child all the way to a natural ending',
    () {
      final BookLesson lesson = _lesson();
      for (int i = 0; i < 45 && !lesson.finished; i++) {
        lesson.answer('I don’t know.');
      }
      expect(lesson.finished, isTrue);
      expect(lesson.attempts, 0);
      expect(lesson.skipped, _plan.checks.length);
      expect(lesson.weak, isEmpty);
      expect(lesson.mistake, isNull);
    },
  );

  test('the first attempt to use a target is independent of echo retries', () {
    final BookLesson lesson = _opinion()
      ..skip()
      ..answer('I like my bag.')
      ..answer('thirsty');
    expect(lesson.echo, 'I am thirsty.');
    expect(lesson.misses, 0);
    lesson.answer('a bag');
    expect(lesson.target.word, 'thirsty');
    expect(lesson.answer('too hard'), contains('I am thirsty.'));
    expect(lesson.target.word, 'heavy');
    expect(lesson.attempts, 0);
  });

  test(
    'a repeated vocabulary aside is answered without pushing the task again',
    () {
      final BookLesson lesson = _lesson();
      final Map<String, dynamic> before = lesson.snapshot();
      expect(lesson.answer('What does thirsty mean?'), endsWith(_fox.question));
      final String reply = lesson.answer('thirsty 是什么意思？');
      expect(reply, contains('drink'));
      expect(reply, isNot(contains(_fox.question)));
      expect(lesson.snapshot(), before);
      expect(lesson.answer('再问一次'), _fox.question);
    },
  );

  test('two unclear quiz replies pause hands-free prompts without grading', () {
    final BookLesson lesson = _quiz();
    final Map<String, dynamic> before = lesson.snapshot();
    expect(lesson.answer('bee'), contains('Which option'));
    expect(lesson.awaitingChoiceTap, isFalse);
    final String reply = lesson.answer('see');
    expect(reply, isNot(contains('?')));
    expect(reply, contains('skip'));
    expect(lesson.awaitingChoiceTap, isTrue);
    expect(lesson.snapshot(), before);
    lesson.answer('C');
    expect(lesson.awaitingChoiceTap, isFalse);
    expect(lesson.correct, 1);
    expect(lesson.check, _feeling);
  });

  test('reading a question from the book is not a student interruption', () {
    const BookPrompt line = BookPrompt(
      question: 'Read the next line.',
      hint: 'Start with What.',
      model: 'What do you see?',
      sentence: 'What do you see?',
      word: 'see',
      pageIndex: 2,
    );
    const BookLessonPlan plan = BookLessonPlan(
      scenes: <BookPrompt>[line, _bag],
      checks: <BookCheck>[],
    );
    for (final bool model in <bool>[false, true]) {
      final BookLesson lesson = _lesson(plan: plan);
      if (model) lesson.answer('Show me how.');
      expect(lesson.tutorPrompt(line.sentence), isNull);
      lesson.answer(line.sentence);
      expect(lesson.question, _bag.question);
    }
  });

  test('requests to switch skip the current task and clear the model', () {
    final BookLesson lesson = _lesson()..answer('Show me how');
    expect(lesson.tutorPrompt('你已经问过了，换个问题'), isNull);
    lesson.answer('你已经问过了，换个问题');
    expect(lesson.question, _bag.question);
    expect(lesson.echoing, isFalse);
    lesson.answer('Next question');
    expect(lesson.stage, LessonStage.opinion);
    lesson.answer('Skip');
    expect(lesson.stage, LessonStage.words);
    expect(lesson.skipped, 0);
  });

  test('asks for the reason only when the child has not already given it', () {
    final BookLesson lesson = _opinion();
    expect(lesson.stage, LessonStage.opinion);
    final String reply = lesson.answer('I like the bag.');
    expect(reply, contains('the bag'));
    expect(lesson.stage, LessonStage.reason);
    expect(lesson.question, contains('because'));
    lesson.answer('Because it looks big.');
    expect(lesson.stage, LessonStage.words);
    final BookLesson direct = _opinion()
      ..answer('I like the bag because it looks big.');
    expect(direct.question, lesson.question);
  });

  test('free sentence practice is not graded against facts in the story', () {
    final lesson = _opinion()..skip();
    expect(lesson.tutorPrompt('My green frog is thirsty.'), contains('自由造句'));
    final line = lesson.answer('My green frog is thirsty.',
        feedback: 'Good try, but the book says the frog is not green.');
    expect(line, isNot(contains('not green')));
    expect(line, contains('thirsty'));
  });

  test('a missing target word prompts practice, then an echo, not a score', () {
    final BookLesson lesson = _opinion()..skip();
    expect(lesson.target.word, 'thirsty');
    lesson.answer('I like my bag.');
    expect(lesson.echoing, isFalse);
    lesson.answer('thirsty');
    expect(lesson.echoing, isTrue);
    expect(lesson.echo, contains('thirsty'));
    lesson.answer(lesson.echo);
    expect(lesson.target.word, 'heavy');
    lesson.answer('太难了，我不会造句');
    expect(lesson.echoing, isTrue);
    lesson.answer(lesson.echo);
    expect(lesson.check, _weight);
    expect(lesson.attempts, 0);
  });

  test(
    'ambiguous audio and asides never select an option or affect scores',
    () {
      final BookLesson lesson = _quiz();
      expect(lesson.check, _weight);
      final Map<String, dynamic> saved = lesson.snapshot();
      for (final String text in <String>[
        'see',
        'sea',
        'bee',
        'C?',
        'B or C',
        '',
      ]) {
        expect(BookLesson.choice(text, _weight), isNull);
        lesson.answer(text);
        expect(lesson.snapshot(), saved);
      }
      expect(lesson.answer('What does lift mean?'), endsWith(lesson.question));
      expect(lesson.snapshot(), saved);
      for (final String text in <String>[
        'C',
        'I choose C',
        '我选C',
        '3',
        'heavy',
        'C. heavy',
      ]) {
        expect(BookLesson.choice(text, _weight), _weight.correctIndex);
      }
    },
  );

  test(
    'a hint narrows choices, hidden answers are ignored, further help skips',
    () {
      final BookLesson lesson = _quiz()..answer('Give me a hint');
      expect(lesson.visibleOptions, hasLength(2));
      expect(lesson.visibleOptions, contains(_weight.correctIndex));
      final int hidden = <int>[
        0,
        1,
        2,
        3,
      ].firstWhere((int i) => !lesson.visibleOptions.contains(i));
      lesson.answer(lesson.option(hidden));
      expect(lesson.attempts, 0);
      expect(lesson.mistake, isNull);
      expect(lesson.answer('Help me'), contains(_weight.evidence));
      expect(lesson.skipped, 1);
      expect(lesson.attempts, 0);
      expect(lesson.check, _feeling);
      expect(lesson.visibleOptions, hasLength(3));
      lesson.skip();
      expect(lesson.stage, LessonStage.reflection);
      expect(lesson.skipped, 2);
      expect(lesson.summary, isNot(contains('0 of 0')));
    },
  );

  test(
    'a second miss explains the answer without recording a second mistake',
    () {
      final BookLesson lesson = _quiz()..answer('B');
      final int distractor = lesson.visibleOptions.singleWhere(
        (int i) => i != _weight.correctIndex,
      );
      final String reply = lesson.answer(lesson.option(distractor));
      expect(reply, contains(_weight.evidence));
      expect(lesson.mistake, isNull);
      expect(lesson.weak, <String>['heavy']);
      expect(lesson.check, _feeling);
      expect(lesson.attempts, 1);
      expect(lesson.correct, 0);
      expect(lesson.skipped, 0);
    },
  );

  test(
    'restoring a failed check preserves first-try scoring and weak words',
    () {
      final BookLesson lesson = _quiz();
      expect(lesson.answer('A'), contains(_weight.evidence));
      expect(lesson.mistake?.answer, _weight.options.first);
      expect(lesson.mistake?.check, _weight);
      expect(lesson.weak, <String>['heavy']);
      expect(lesson.attempts, 1);
      final BookLesson resumed = _lesson(
        previous: lesson.snapshot(),
        resume: true,
      );
      expect(resumed.opening, endsWith(lesson.question));
      expect(resumed.visibleOptions, lesson.visibleOptions);
      expect(resumed.pageIndex, _weight.pageIndex);
      expect(resumed.mistake, isNull);
      resumed.answer('C');
      expect(resumed.attempts, 1);
      expect(resumed.correct, 0);
      expect(resumed.mistake, isNull);
      expect(resumed.pageIndex, _feeling.pageIndex);
      resumed.answer('A');
      expect(resumed.stage, LessonStage.reflection);
      expect(resumed.attempts, 2);
      expect(resumed.correct, 1);
      expect(resumed.weak, <String>['heavy']);
      resumed.answer('I remember the bag.');
      expect(resumed.finished, isTrue);
      expect(resumed.summary, contains('1 of 2'));
      final Map<String, dynamic> done = resumed.snapshot();
      expect(resumed.answer('A'), resumed.summary);
      expect(resumed.snapshot(), done);
    },
  );

  test('resuming with no checks cannot present a phantom quiz question', () {
    final BookLesson resumed = _lesson(
      plan: const BookLessonPlan(
        scenes: <BookPrompt>[_fox, _bag],
        checks: <BookCheck>[],
      ),
      previous: _quiz().snapshot(),
      resume: true,
    );
    expect(resumed.stage, LessonStage.reflection);
    expect(resumed.question, isNotEmpty);
    expect(resumed.check, isNull);
    expect(resumed.pageIndex, _bag.pageIndex);
    resumed.answer('I remember the fox.');
    expect(resumed.finished, isTrue);
  });

  test(
    'a new round recalls the weak word, varies the opening and resets scores',
    () {
      final BookLesson prior = _quiz()
        ..answer('A')
        ..skip()
        ..skip()
        ..skip();
      expect(prior.finished, isTrue);
      expect(prior.skipped, 1);
      final BookLesson next = _lesson(previous: prior.snapshot(), round: 1);
      expect(next.opening, contains('heavy'));
      expect(next.question, isNot(_fox.question));
      expect(next.words.first.word, 'heavy');
      expect(next.attempts, 0);
      expect(next.weak, isEmpty);
      expect(next.seenBefore, contains(_fox.question));
      final BookLesson resumed = _lesson(
        previous: next.snapshot(),
        round: 1,
        resume: true,
      );
      expect(resumed.question, next.question);
      expect(resumed.reviewWord, next.reviewWord);
      resumed.answer(_fox.sentence);
      expect(resumed.question, isNot(_bag.question));
    },
  );

  test('a book with no checks goes straight from practice to reflection', () {
    const BookLessonPlan plan = BookLessonPlan(
      scenes: <BookPrompt>[_fox],
      checks: <BookCheck>[],
    );
    final BookLesson lesson = _lesson(plan: plan)
      ..answer(_fox.sentence)
      ..skip()
      ..answer('I am thirsty.');
    expect(lesson.stage, LessonStage.reflection);
    expect(lesson.check, isNull);
    expect(lesson.visibleOptions, isEmpty);
    lesson.answer('I remember the fox.');
    expect(lesson.finished, isTrue);
    expect(lesson.attempts, 0);
    expect(
      () => _lesson(
        plan: const BookLessonPlan(
          scenes: <BookPrompt>[],
          checks: <BookCheck>[],
        ),
      ),
      throwsArgumentError,
    );
  });
}
