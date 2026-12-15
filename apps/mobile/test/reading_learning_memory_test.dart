import 'dart:async';
import 'dart:convert';

import 'package:common_learn_english/features/reading/data/reading_learning_memory.dart';
import 'package:common_learn_english/features/reading/domain/book_lesson.dart';
import 'package:common_learn_english/features/reading/domain/book_lesson_plan.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Prefs extends Fake implements SharedPreferencesAsync {
  final Map<String, String> contents = <String, String>{};
  final List<Future<void> Function()> delays = <Future<void> Function()>[];
  @override
  Future<String?> getString(String key) async => contents[key];

  @override
  Future<void> setString(String key, String value) async {
    if (delays.isNotEmpty) await delays.removeAt(0)();
    contents[key] = value;
  }

  @override
  Future<void> remove(String key) async {
    contents.remove(key);
  }
}

const BookLessonPlan _plan = BookLessonPlan(
  scenes: <BookPrompt>[
    BookPrompt(
      pageIndex: 0,
      question: 'How did the bird feel?',
      hint: 'It wanted a drink.',
      model: 'It was thirsty.',
      sentence: 'The bird was thirsty.',
      word: 'thirsty',
    ),
  ],
  checks: <BookCheck>[
    BookCheck(
      pageIndex: 1,
      question: 'Which word describes the bag?',
      options: <String>['light', 'heavy', 'hard', 'red'],
      correctIndex: 1,
      evidence: 'The bag was heavy.',
      word: 'heavy',
    ),
  ],
);
BookLesson _lesson() => BookLesson(title: 'The bird', level: 'D', plan: _plan);

void main() {
  late DateTime now;
  late _Prefs prefs;
  ReadingLearningMemory memory([String scope = 'private account']) =>
      ReadingLearningMemory(scope: scope, prefs: prefs, clock: () => now);
  Future<ReadingProfile> turn(BookLesson lesson, String input) {
    final Map<String, dynamic> before = lesson.snapshot();
    lesson.answer(input);
    return memory().recordTurn(
      lessonId: 'private lesson',
      before: before,
      lesson: lesson,
    );
  }

  setUp(() {
    now = DateTime.utc(2026);
    prefs = _Prefs();
  });

  test(
    'scopes remain separate and invalid identifiers or utterances never persist',
    () async {
      for (final String word in <String>[
        '',
        'I have a pet.',
        'student@mail.com',
        '12345',
        '带中文',
        'a' * 33,
      ]) {
        await memory().record(
          lessonId: 'private lesson',
          word: word,
          outcome: ReadingOutcome.incorrect,
        );
      }
      await memory('').record(
        lessonId: 'private lesson',
        word: 'heavy',
        outcome: ReadingOutcome.incorrect,
      );
      expect(prefs.contents, isEmpty);

      await memory().record(
        lessonId: 'private lesson',
        taskId: 'private task',
        word: ' HEAVY ',
        outcome: ReadingOutcome.incorrect,
      );
      expect(prefs.contents.toString(), isNot(contains('private')));
      expect((await memory().load()).weakWords, <String>['heavy']);
      expect((await memory('other').load()).weakWords, isEmpty);
      expect((await memory('').load()).weakWords, isEmpty);
      await memory(
        'other',
      ).record(lessonId: 'test', word: 'bird', outcome: ReadingOutcome.helped);
      await memory().clear();
      expect((await memory().load()).weakWords, isEmpty);
      expect((await memory('other').load()).weakWords, <String>['bird']);
    },
  );

  test(
    'a new book activates only its own whole words, ranked by evidence and due time',
    () async {
      await memory().record(
        lessonId: 'A',
        word: 'read',
        outcome: ReadingOutcome.independent,
      );
      await memory().record(
        lessonId: 'A',
        word: 'milk',
        outcome: ReadingOutcome.helped,
      );
      await memory().record(
        lessonId: 'A',
        word: 'cat',
        outcome: ReadingOutcome.incorrect,
      );
      await memory().record(
        lessonId: 'A',
        word: 'dog',
        outcome: ReadingOutcome.incorrect,
      );
      final ReadingProfile first = await memory().load();
      const List<String> pages = <String>[
        'The caterpillar loves milk.',
        'I read with my CAT.',
      ];
      expect(first.reviewWords(pages), <String>['cat', 'milk']);
      expect(first.reviewWords(<String>['Caterpillar, dogs, milky.']), isEmpty);
      expect(first.reviewWords(pages, limit: 1), <String>['cat']);
      expect(first.needsHints, isTrue);
      expect(first.tutorContext(pages), contains('cat'));
      expect(first.tutorContext(pages), isNot(contains('dog')));
      expect(first.tutorContext(pages), isNot(contains('private')));
      final BookLessonPlan newBook = BookLessonPlan.build(
        title: 'Together',
        level: 'D',
        pages: pages,
        reviewWords: first.reviewWords(pages),
      );
      expect(newBook.review?.word, 'cat');
      expect(newBook.review?.pageIndex, 1);
      now = now.add(const Duration(days: 1));
      expect((await memory().load()).reviewWords(pages), <String>[
        'cat',
        'milk',
        'read',
      ]);
    },
  );

  test('an assisted attempt or retry cannot earn a longer interval', () async {
    const List<String> page = <String>['I read.'];
    await memory().record(
      lessonId: 'A',
      taskId: 'story',
      word: 'read',
      outcome: ReadingOutcome.helped,
    );
    await memory().record(
      lessonId: 'A',
      taskId: 'story',
      word: 'read',
      outcome: ReadingOutcome.independent,
    );
    await memory().record(
      lessonId: 'A',
      taskId: 'quiz',
      word: 'read',
      outcome: ReadingOutcome.independent,
    );
    expect((await memory().load()).weakWords, <String>['read']);
    final ReadingProfile fresh = await memory().record(
      lessonId: 'B',
      word: 'read',
      outcome: ReadingOutcome.independent,
    );
    expect(fresh.weakWords, isEmpty);
    expect(fresh.hasSchedule('Read'), isTrue);
    expect(fresh.hasSchedule('unseen'), isFalse);
    expect(fresh.reviewWords(page), isEmpty);
    // Cramming on the same day does not increase the interval.
    await memory().record(
      lessonId: 'C',
      word: 'read',
      outcome: ReadingOutcome.independent,
    );
    now = now.add(const Duration(days: 1));
    expect((await memory().load()).reviewWords(page), <String>['read']);
    await memory().record(
      lessonId: 'D',
      word: 'read',
      outcome: ReadingOutcome.independent,
    );
    now = now.add(const Duration(days: 2));
    expect((await memory().load()).reviewWords(page), isEmpty);
    now = now.add(const Duration(days: 1));
    expect((await memory().load()).reviewWords(page), <String>['read']);
  });

  test('recent independent progress replaces the old need for hints', () async {
    await memory().record(
      lessonId: 'a',
      word: 'bird',
      outcome: ReadingOutcome.helped,
    );
    await memory().record(
      lessonId: 'a',
      word: 'bag',
      outcome: ReadingOutcome.incorrect,
    );
    expect((await memory().load()).needsHints, isTrue);
    for (final String word in <String>[
      'bird',
      'bag',
      'cat',
      'dog',
      'read',
      'sing',
    ]) {
      await memory().record(
        lessonId: 'b',
        word: word,
        outcome: ReadingOutcome.independent,
      );
    }
    final ReadingProfile current = await memory().load();
    expect(current.needsHints, isFalse);
    expect(current.weakWords, isEmpty);
    expect(current.tutorContext(<String>['My bird']), isNot(contains('bird')));
    expect(const ReadingProfile.empty().tutorContext(<String>[]), isEmpty);
  });

  test(
    'asides, repetition, skipping and uncertain transcripts create no word events',
    () async {
      final BookLesson lesson = _lesson();
      await turn(lesson, 'What does thirsty mean?');
      await turn(lesson, 'Repeat.');
      await turn(lesson, 'skip');
      await turn(lesson, 'skip');
      await turn(lesson, 'skip');
      expect(lesson.stage, LessonStage.quiz);
      await turn(lesson, 'see');
      await turn(lesson, 'B?');
      await turn(lesson, 'What does heavy mean?');
      await turn(lesson, 'skip');
      expect(lesson.stage, LessonStage.reflection);
      expect(prefs.contents, isEmpty);
      final Map<String, dynamic> before = lesson.snapshot();
      await turn(lesson, 'I remember the bird.');
      final ReadingProfile profile = await memory().recordTurn(
        lessonId: 'private lesson',
        before: before,
        lesson: lesson,
      );
      expect(profile.completedLessons, 1);
      expect(profile.weakWords, isEmpty);
      expect(prefs.contents.toString(), isNot(contains('bird')));
    },
  );

  test(
    'a real mistake survives a correct retry and a resumed lesson',
    () async {
      final BookLesson lesson = _lesson();
      await turn(lesson, 'Show me how.');
      expect(lesson.echoing, isTrue);
      await turn(lesson, lesson.echo);
      await turn(lesson, 'skip');
      await turn(lesson, 'skip');
      await turn(lesson, 'A');
      final BookLesson resumed = BookLesson(
        title: 'The bird',
        level: 'D',
        plan: _plan,
        resume: true,
        previous: lesson.snapshot(),
      );
      final ReadingProfile profile = await turn(resumed, 'B');
      expect(profile.weakWords, <String>['heavy', 'thirsty']);
      expect(profile.needsHints, isTrue);
      expect(resumed.stage, LessonStage.reflection);
      expect(prefs.contents.toString(), isNot(contains('Show me')));
    },
  );

  test(
    'picture asides preserve the task and direct modelling counts as help',
    () async {
      final BookLesson lesson = _lesson();
      for (final String line in <String>['她穿着什么', '这只猫是什么颜色？', '图里有几只猫']) {
        final Map<String, dynamic> before = lesson.snapshot();
        expect(lesson.tutorPrompt(line), isNotNull);
        await turn(lesson, line);
        expect(lesson.snapshot(), before);
      }
      lesson
        ..skip()
        ..skip()
        ..skip();
      expect(lesson.check, isNotNull);
      expect(lesson.tutorPrompt('她在做什么'), isNotNull);
      final ReadingProfile shown = await turn(lesson, 'Show me how.');
      expect(shown.weakWords, <String>['heavy']);
      expect(lesson.attempts, 0);
      expect(lesson.mistake, isNull);
    },
  );

  test(
    'only a first unassisted quiz success qualifies as independent',
    () async {
      final BookLesson supported = _lesson()
        ..skip()
        ..skip()
        ..skip();
      await turn(supported, 'Give me a hint');
      final ReadingProfile helped = await turn(supported, 'B');
      expect(helped.weakWords, <String>['heavy']);
      await memory().clear();
      final BookLesson direct = _lesson()
        ..skip()
        ..skip()
        ..skip();
      await turn(direct, 'B');
      expect((await memory().load()).reviewWords(<String>['heavy']), isEmpty);
      now = now.add(const Duration(days: 1));
      expect((await memory().load()).reviewWords(<String>['heavy']), <String>[
        'heavy',
      ]);
    },
  );

  test(
    'cross-route writes and clear stay serialized, with no duplicate lessons',
    () async {
      final Completer<void> barrier = Completer<void>();
      prefs.delays.add(() => barrier.future);
      final Future<ReadingProfile> a = memory().record(
        lessonId: 'a',
        word: 'cat',
        outcome: ReadingOutcome.incorrect,
      );
      final Future<ReadingProfile> b = memory().record(
        lessonId: 'b',
        word: 'dog',
        outcome: ReadingOutcome.incorrect,
      );
      final Future<ReadingProfile> c = memory().record(
        lessonId: 'a',
        outcome: ReadingOutcome.completed,
      );
      final Future<ReadingProfile> d = memory().record(
        lessonId: 'a',
        outcome: ReadingOutcome.completed,
      );
      final Future<ReadingProfile> after = memory().load();
      final Future<void> erased = memory().clear();
      await memory(
        'other',
      ).record(lessonId: 'A', word: 'blue', outcome: ReadingOutcome.incorrect);
      expect(prefs.contents, hasLength(1));
      barrier.complete();
      await Future.wait(<Future<ReadingProfile>>[a, b, c, d]);
      final ReadingProfile both = await after;
      expect(both.completedLessons, 1);
      expect(both.weakWords, containsAll(<String>['cat', 'dog']));
      await erased;
      expect((await memory().load()).weakWords, isEmpty);
    },
  );

  test(
    'a malformed value or a failed write cannot block later events',
    () async {
      await memory().record(
        lessonId: 'A',
        word: 'read',
        outcome: ReadingOutcome.incorrect,
      );
      final String key = prefs.contents.keys.single;
      for (final String broken in <String>[
        '{',
        'null',
        '{"words":{"read":[true]}}',
        '{"words":{"abc":[]}}',
      ]) {
        prefs.contents[key] = broken;
        expect((await memory().load()).weakWords, isEmpty);
      }
      prefs.delays.add(() async => throw Exception('write failed'));
      final Future<void> failure = expectLater(
        memory().record(
          lessonId: 'A',
          word: 'read',
          outcome: ReadingOutcome.incorrect,
        ),
        throwsException,
      );
      await memory().record(
        lessonId: 'A',
        word: 'red',
        outcome: ReadingOutcome.incorrect,
      );
      await failure;
      expect((await memory().load()).weakWords, <String>['red']);
    },
  );

  test(
    'an actual miss after a hint takes priority without counting two attempts',
    () async {
      final BookLesson supported = _lesson()
        ..skip()
        ..skip()
        ..skip();
      await turn(supported, 'Give me a hint');
      final int distractor = supported.visibleOptions.firstWhere(
        (int i) => i != 1,
      );
      final ReadingProfile after = await turn(
        supported,
        String.fromCharCode(65 + distractor),
      );
      expect(after.needsHints, isFalse);
      await memory().record(
        lessonId: 'B',
        word: 'apple',
        outcome: ReadingOutcome.helped,
      );
      expect((await memory().load()).weakWords, <String>['heavy', 'apple']);
    },
  );

  test('long histories stay bounded and retain recent progress', () async {
    for (int i = 0; i < 260; i++) {
      final String suffix = String.fromCharCodes(<int>[
        97 + i ~/ 26,
        97 + i % 26,
      ]);
      await memory().record(
        lessonId: 'lesson:$i',
        word: 'word$suffix',
        outcome: ReadingOutcome.helped,
      );
      await memory().record(
        lessonId: 'lesson:$i',
        outcome: ReadingOutcome.completed,
      );
    }
    final ReadingProfile loaded = await memory().load();
    expect(loaded.completedLessons, 260);
    expect(loaded.weakWords, hasLength(192));
    expect(loaded.weakWords, contains('wordjz'));
    expect(loaded.weakWords, isNot(contains('wordaa')));
    final Map<String, dynamic> json =
        jsonDecode(prefs.contents.values.single) as Map<String, dynamic>;
    expect(json['lessons'], hasLength(96));
    expect(json['events'], hasLength(256));
    expect(prefs.contents.values.single.length, lessThan(50000));
  });
}
