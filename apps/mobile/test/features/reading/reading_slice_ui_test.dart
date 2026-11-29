import 'dart:io';

import 'package:common_learn_english/features/authentication/presentation/account_storage.dart';
import 'package:common_learn_english/features/daily_path/data/today_journey_store.dart';
import 'package:common_learn_english/features/daily_path/domain/course_plan.dart';
import 'package:common_learn_english/features/reading/data/reading_slice_store.dart';
import 'package:common_learn_english/features/reading/domain/reading_doc.dart';
import 'package:common_learn_english/features/reading/domain/reading_series_slice.dart';
import 'package:common_learn_english/features/reading/domain/reading_slice_splitter.dart';
import 'package:common_learn_english/features/reading/presentation/reading_daily_slice_card.dart';
import 'package:common_learn_english/features/reading/presentation/reading_slice_end_practice_screen.dart';
import 'package:common_learn_english/features/reading/presentation/widgets/reading_wood_shelf.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

String _paragraph(int words, String seed) => <String>[
  for (int i = 0; i < words; i++) i == words - 1 ? '$seed$i.' : '$seed$i',
].join(' ');

ReadingDoc _longDoc() => ReadingDoc(
  id: 'oz',
  title: 'The Wizard of Oz',
  titleZh: '绿野仙踪',
  sourceType: ReadingSourceType.import,
  plainText: <String>[
    for (int i = 0; i < 40; i++) _paragraph(90, 'p$i'),
  ].join('\n\n'),
);

void main() {
  group('ReadingDailySliceCardBody', () {
    testWidgets('shows 今日 badge, N/M, minutes, words and 继续读', (
      WidgetTester tester,
    ) async {
      final ReadingDoc doc = _longDoc();
      final List<ReadingSeriesSlice> slices = readingSeriesSlicesFor(doc);
      ReadingSeriesProgress progress = ReadingSeriesProgress(
        seriesId: doc.id,
        total: slices.length,
        completed: 1,
      );
      progress = progress.copyWith(lastDoneDay: 'long-ago');
      bool tapped = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ReadingDailySliceCardBody(
                active: ReadingActiveSlice(
                  doc: doc,
                  slice: slices[1],
                  progress: progress,
                  previous: slices[0],
                ),
                onPrimary: () => tapped = true,
              ),
            ),
          ),
        ),
      );
      expect(find.text('今日'), findsOneWidget);
      expect(find.text('绿野仙踪'), findsOneWidget);
      expect(find.textContaining('第 2/${slices.length} 片'), findsOneWidget);
      expect(find.textContaining('${slices[1].wordCount} 词'), findsOneWidget);
      expect(find.text('继续读'), findsOneWidget);
      await tester.tap(find.byKey(const Key('reading-daily-slice-cta')));
      expect(tapped, isTrue);
    });

    testWidgets('done today swaps to 再读一片', (WidgetTester tester) async {
      final ReadingDoc doc = _longDoc();
      final List<ReadingSeriesSlice> slices = readingSeriesSlicesFor(doc);
      final ReadingSeriesProgress progress = ReadingSeriesProgress(
        seriesId: doc.id,
        total: slices.length,
      ).completeSlice(
        0,
        today: ReadingSeriesProgress.dayKey(DateTime.now()),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ReadingDailySliceCardBody(
                active: ReadingActiveSlice(
                  doc: doc,
                  slice: slices[1],
                  progress: progress,
                  previous: slices[0],
                ),
                onPrimary: () {},
              ),
            ),
          ),
        ),
      );
      expect(find.text('今日已完成'), findsOneWidget);
      expect(find.text('再读一片'), findsOneWidget);
    });
  });

  testWidgets('wood shelf paints N/M badge on a covered book', (
    WidgetTester tester,
  ) async {
    final ReadingDoc doc = _longDoc();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ReadingWoodShelf(
            books: <ReadingDoc>[doc],
            onOpenBook: (_) {},
            onLongPressBook: (_) {},
            onImport: () {},
            sliceBadges: const <String, String>{'oz': '12/48'},
          ),
        ),
      ),
    );
    expect(find.text('12/48'), findsOneWidget);
    expect(find.byKey(const Key('reading-shelf-slice-badge')), findsOneWidget);
  });

  group('end practice helpers', () {
    test('pickSliceQuizItems prefers main idea → detail → vocabulary', () {
      CourseQuizItem q(String type, String stem) => CourseQuizItem(
        type: type,
        stem: stem,
        options: const <String>['a', 'b', 'c', 'd'],
        answer: 0,
      );
      final List<CourseQuizItem> picked = pickSliceQuizItems(<CourseQuizItem>[
        q('detail', 'd1'),
        q('detail', 'd2'),
        q('vocabulary', 'v1'),
        q('main_idea', 'm1'),
      ]);
      expect(picked.map((CourseQuizItem e) => e.stem), <String>[
        'm1',
        'd1',
        'v1',
      ]);
    });

    test('sampleSliceSentences spreads across the whole slice', () {
      final String text = List<String>.generate(
        100,
        (int i) => 'Sentence $i ends here.',
      ).join(' ');
      final List<String> s = sampleSliceSentences(text, limit: 10);
      expect(s.length, 10);
      expect(s.first, contains('Sentence 0'));
      expect(s.last, contains('Sentence 9'));
    });
  });

  group('ReadingSliceNotifier', () {
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('slice_store_test');
      Hive.init(dir.path);
      await Hive.openBox<String>('prefs');
    });

    tearDown(() async {
      await Hive.close();
      await dir.delete(recursive: true);
    });

    test('finishSlice advances, credits reading quota once, persists', () async {
      const String account = 'tester@example.com';
      final ProviderContainer container = ProviderContainer(
        overrides: [studyAccountProvider.overrideWithValue(account)],
      );
      addTearDown(container.dispose);
      final ReadingDoc doc = _longDoc();
      final List<ReadingSeriesSlice> slices = readingSeriesSlicesFor(doc);
      final ReadingSliceNotifier notifier = container.read(
        readingSliceProvider.notifier,
      );

      final ReadingSliceFinishResult r1 = await notifier.finishSlice(
        doc: doc,
        slice: slices[0],
        correct: 3,
        questions: 3,
      );
      expect(r1.passed, isTrue);
      expect(r1.creditedWords, slices[0].wordCount);
      expect(r1.progress.completed, 1);

      final TodayJourneyStore journey = TodayJourneyStore(
        account,
        DateTime.now(),
      );
      expect(journey.studyPlan.readingWordsDone, slices[0].wordCount);
      expect(journey.studyPlan.lastTrack, TodayStudyTrack.reading);

      // Same slice again (redo practice): no second credit, no advance.
      final ReadingSliceFinishResult r2 = await notifier.finishSlice(
        doc: doc,
        slice: slices[0],
        correct: 1,
        questions: 3,
      );
      expect(r2.creditedWords, 0);
      expect(r2.progress.completed, 1);
      expect(r2.progress.scores[0], <int>[3, 3]); // best score kept
      expect(
        TodayJourneyStore(account, DateTime.now()).studyPlan.readingWordsDone,
        slices[0].wordCount,
      );

      // Persisted to Hive and visible to the home quota probe.
      expect(ReadingSliceStore.hasSeries(account, doc.id), isTrue);
      expect(
        ReadingSliceStore(account).load()[doc.id]!.completed,
        1,
      );

      // Free 再读一片 once, then the VIP soft CTA path (returns false).
      expect(await notifier.grantFreeExtra(doc.id), isTrue);
      expect(await notifier.grantFreeExtra(doc.id), isFalse);
    });

    test('skipped practice still credits quota and unlocks next', () async {
      const String account = 'skip@example.com';
      final ProviderContainer container = ProviderContainer(
        overrides: [studyAccountProvider.overrideWithValue(account)],
      );
      addTearDown(container.dispose);
      final ReadingDoc doc = _longDoc();
      final List<ReadingSeriesSlice> slices = readingSeriesSlicesFor(doc);
      final ReadingSliceFinishResult r = await container
          .read(readingSliceProvider.notifier)
          .finishSlice(doc: doc, slice: slices[0]);
      expect(r.passed, isFalse);
      expect(r.creditedWords, slices[0].wordCount);
      expect(r.progress.completed, 1);
      expect(r.progress.canOpen(1), isTrue);
    });
  });
}
