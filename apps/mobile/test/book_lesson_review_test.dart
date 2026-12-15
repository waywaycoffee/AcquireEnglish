import 'dart:io';

import 'package:common_learn_english/features/authentication/presentation/account_storage.dart';
import 'package:common_learn_english/features/authentication/presentation/auth_session.dart';
import 'package:common_learn_english/features/daily_review/data/memory_item_store.dart';
import 'package:common_learn_english/features/daily_review/domain/daily_review.dart';
import 'package:common_learn_english/features/daily_review/domain/memory_item.dart';
import 'package:common_learn_english/features/daily_review/presentation/daily_review_provider.dart';
import 'package:common_learn_english/features/exam/data/exam_error_book_store.dart';
import 'package:common_learn_english/features/reading/data/book_lesson_review.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  late Directory directory;
  late ProviderContainer container;
  late WidgetRef lesson;
  late String account;
  final DateTime now = DateTime.utc(2026, 12, 15, 8);

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('book-lesson-');
    Hive.init(directory.path);
    await Hive.openBox<String>('prefs');
    account = 'first@example.test';
    container = ProviderContainer(
      overrides: <Override>[
        studyAccountProvider.overrideWith((Ref ref) => account),
        reviewClockProvider.overrideWithValue(() => now),
        reviewSourcesProvider.overrideWith(
          (Ref ref) => ref
              .watch(memoryItemStoreProvider)
              .map((MemoryItem item) => item.toSource())
              .toList(),
        ),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    await Hive.close();
    await directory.delete(recursive: true);
  });

  Future<void> mount(WidgetTester tester) => tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: Consumer(
        builder: (BuildContext context, WidgetRef ref, Widget? child) {
          lesson = ref;
          return const SizedBox();
        },
      ),
    ),
  );

  Future<void> choose(String answer, {String bookId = 'raz/a'}) =>
      saveBookLessonMistake(
        lesson,
        bookId: bookId,
        title: 'A Snack',
        question: 'What did the puppy eat?',
        answer: answer,
        correct: 'An apple',
        evidence: 'The puppy ate an apple.',
        word: 'apple',
      );

  testWidgets(
    'same question is stored once, scoped to the book and retrievable today',
    (WidgetTester tester) async {
      await mount(tester);
      await tester.runAsync(() async {
        await Future.wait(<Future<void>>[choose('A banana'), choose('A pear')]);
        await choose('A melon');
        final ExamErrorItem mistake = container
            .read(examErrorBookProvider)
            .single;
        expect(mistake.skill, 'reading');
        expect(mistake.prompt, contains('A Snack'));
        expect(mistake.wrongAnswer, 'A banana');
        expect(mistake.addedToFsrs, isTrue);
        final MemoryItem card = container.read(memoryItemStoreProvider).single;
        expect(card.key, 'examerr:${mistake.id}');
        expect(card.answer, 'An apple');
        expect(card.english, 'The puppy ate an apple.');
        expect(card.chinese, contains('apple'));
        expect(card.toJson().values, isNot(contains(mistake.wrongAnswer)));
        final Map<String, String> query = bookLessonReviewQuery('raz/a');
        expect(query['sourceEpisode'], card.episodeId);
        expect(query['kind'], card.kind.name);
        expect(query['practice'], '1');
        final DailyReviewState review = container.read(dailyReviewProvider);
        expect(review.records[card.key]!.reviews, 0);
        expect(review.records[card.key]!.card.due.isAfter(now), isFalse);
        expect(
          review
              .plan(container.read(reviewSourcesProvider), now)
              .waiting
              .single
              .key,
          card.key,
        );
        await choose('A banana', bookId: 'raz/b');
        expect(container.read(examErrorBookProvider), hasLength(2));
        expect(container.read(memoryItemStoreProvider), hasLength(2));
      });
    },
  );

  testWidgets(
    'help, skip, uncertain transcripts and correct answers are not errors',
    (WidgetTester tester) async {
      await mount(tester);
      await tester.runAsync(() async {
        for (final String answer in <String>[
          '',
          '…',
          '  AN    APPLE! ',
          'I don’t know',
          'Help me!',
          'Hint please',
          '我不知道',
          '请再说一遍',
          '下一题',
          'Skip this one',
          'um',
          '[inaudible]',
          '一个台灯',
        ]) {
          await choose(answer);
        }
        expect(container.read(examErrorBookProvider), isEmpty);
        expect(container.read(memoryItemStoreProvider), isEmpty);
      });
    },
  );

  testWidgets(
    'changing accounts mid-write cannot leak the card and retry repairs it',
    (WidgetTester tester) async {
      await mount(tester);
      await tester.runAsync(() async {
        final Future<void> interrupted = choose('A pear');
        account = 'second@example.test';
        container.invalidate(studyAccountProvider);
        await interrupted;
        expect(container.read(examErrorBookProvider), isEmpty);
        expect(container.read(memoryItemStoreProvider), isEmpty);
        await choose('A banana');
        expect(
          container.read(examErrorBookProvider).single.wrongAnswer,
          'A banana',
        );

        account = 'first@example.test';
        container.invalidate(studyAccountProvider);
        expect(
          container.read(examErrorBookProvider).single.addedToFsrs,
          isFalse,
        );
        await choose('A pear');
        expect(
          container.read(examErrorBookProvider).single.wrongAnswer,
          'A pear',
        );
        expect(
          container.read(examErrorBookProvider).single.addedToFsrs,
          isTrue,
        );
        expect(container.read(memoryItemStoreProvider), hasLength(1));
        expect(container.read(dailyReviewProvider).records, hasLength(1));
      });
    },
  );

  testWidgets(
    'an incomplete authenticated session cannot write into guest storage',
    (WidgetTester tester) async {
      account = '';
      await mount(tester);
      await tester.runAsync(() async {
        await container
            .read(authSessionProvider.notifier)
            .signIn(accessToken: 'test', email: '');
        await expectLater(choose('A pear'), throwsStateError);
        expect(container.read(examErrorBookProvider), isEmpty);
        expect(container.read(memoryItemStoreProvider), isEmpty);
        await container.read(authSessionProvider.notifier).signOut();
        await choose('A pear');
        expect(container.read(examErrorBookProvider), hasLength(1));
        expect(container.read(memoryItemStoreProvider), hasLength(1));
      });
    },
  );
}
