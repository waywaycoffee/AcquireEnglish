import 'dart:convert';
import 'dart:typed_data';

import 'package:common_learn_english/features/ai_tutor/domain/fsrs_tutor_lesson.dart';
import 'package:common_learn_english/features/ai_tutor/presentation/fsrs_tutor_lesson.dart';
import 'package:common_learn_english/features/authentication/presentation/account_storage.dart';
import 'package:common_learn_english/features/daily_review/domain/daily_review.dart';
import 'package:common_learn_english/features/daily_review/presentation/daily_review_provider.dart';
import 'package:common_learn_english/features/digital_human/data/companion_voice.dart';
import 'package:common_learn_english/features/reading/presentation/reading_companion_screen.dart';
import 'package:common_learn_english/features/settings/presentation/settings_provider.dart';
import 'package:common_learn_english/features/shared/data/word_pronunciation_service.dart';
import 'package:common_learn_english/features/words/presentation/word_book_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fsrs/fsrs.dart' as fsrs;
import 'package:hive_ce/hive.dart';

class _Settings extends LearningSettingsNotifier {
  @override
  LearningSettingsState build() => LearningSettingsState.defaults();
}

class _Book extends WordBookNotifier {
  @override
  List<WordEntry> build() => const <WordEntry>[];
}

class _Voice extends CompanionVoice {
  final List<String> calls = <String>[];
  @override
  Future<String> resolve(
    LearningSettingsState settings,
    String text, {
    String? selected,
  }) async {
    calls.add(text);
    return 'https://example.org/lesson.mp3';
  }
}

ReviewSource source(
  String word, {
  String origin = 'favorite',
  String mode = 'speak',
  String label = '收藏',
  String note = '',
}) => ReviewSource(
  key: 'entry:$word:$mode',
  kind: ReviewKind.word,
  question: word,
  answer: '词义',
  english: 'I see a $word.',
  chinese: note,
  sourceLabel: label,
  cardType: mode,
  origin: origin,
);
final DateTime now = DateTime.utc(2026, 9, 17, 10);
final List<ReviewSource> cards = <ReviewSource>[
  for (final String word in <String>['boat', 'cat', 'lemon', 'fish', 'sun'])
    source(word),
];

void main() {
  test(
    'same saved sentence keeps a later correction only for its owner',
    () async {
      final prefs = await Hive.openBox<String>('prefs', bytes: Uint8List(0));
      addTearDown(Hive.close);
      const note = '原句：He go home.\n语法：第三人称单数。\n地道说法：He goes home.';
      for (final learner in ['one', 'two']) {
        const teacher = WordContext(
          lineKey: '1',
          sentence: 'He goes home.',
          chinese: '',
          time: '',
          count: 1,
        );
        final entry = WordEntry(
          word: 'he goes home',
          favorite: true,
          kind: VocabCardKind.pattern,
          occurrences: [
            WordOccurrence(
              episodeId: 'companion:book',
              course: '外教伴读',
              episode: 'Book',
              time: '',
              sentence: teacher.sentence,
              chinese: '',
              count: 1,
              lineKeys: ['1', if (learner == 'one') '2'],
              contexts: [
                teacher,
                if (learner == 'one')
                  const WordContext(
                    lineKey: '2',
                    sentence: 'He goes home.',
                    chinese: note,
                    apiTranslationCn: '他回家。',
                    time: '',
                    count: 1,
                  ),
              ],
            ),
          ],
        );
        await prefs.put(
          studyStorageKey('word_book_v1', learner),
          jsonEncode([entry.toJson()]),
        );
      }
      final container = ProviderContainer(
        overrides: [studyAccountProvider.overrideWithValue('one')],
      );
      addTearDown(container.dispose);
      final first = container.read(fsrsTutorItemsProvider).single;
      expect(first.source.key, startsWith('entry:he goes home:'));
      expect(first.source.sourceLabel, contains('外教伴读'));
      expect(first.sourceLabel, contains('外教纠错'));
      expect(first.prompt, contains('He go home.'));
      expect(first.correctionNote, note);
      expect(first.passage, 'He goes home.');
      container.updateOverrides([
        studyAccountProvider.overrideWithValue('two'),
      ]);
      final second = container.read(fsrsTutorItemsProvider).single;
      expect(second.badge, '外教例句');
      expect(second.correctionNote, isEmpty);
      expect(second.prompt, isNot(contains('He go home.')));
    },
  );

  test(
    'skip only exam placeholders, not a saved question with matching sides',
    () {
      final entries = [
        for (final origin in ['exam_error', 'favorite'])
          ReviewSource(
            key: origin,
            kind: ReviewKind.sentence,
            question: 'Who is this?',
            answer: 'Who is this?',
            english: 'Who is this?',
            chinese: '',
            sourceLabel: '外教伴读',
            origin: origin,
          ),
      ];
      final item = fsrsTutorItems(
        sources: entries,
        state: const DailyReviewState().synchronize(entries, now),
        now: now,
      ).single;
      expect(item.source.origin, 'favorite');
      expect(item.passage, 'Who is this?');
    },
  );

  test(
    'one card per expression, respect daily quota and use latest favorites',
    () {
      final List<ReviewSource> sources = <ReviewSource>[
        ...cards,
        source('BOAT!', mode: 'recognize'),
        source('never seen', origin: 'syllabus'),
      ];
      final DailyReviewState state = const DailyReviewState(
        dailyNewLimit: 3,
      ).synchronize(sources, now);
      final List<FsrsTutorItem> results = fsrsTutorItems(
        sources: sources,
        state: state,
        now: now,
        collectedAt: const <String, int>{
          'boat': 5,
          'boat!': 5,
          'cat': 8,
          'lemon': 1,
          'fish': 2,
          'sun': 3,
        },
      );
      expect(results.map((FsrsTutorItem item) => item.text), <String>[
        'cat',
        'boat',
        'sun',
      ]);
      expect(state.days, isEmpty);
    },
  );

  test(
    'no future grades, due weak cards before fresh ones, teacher and correction priority',
    () {
      final List<ReviewSource> sources = <ReviewSource>[
        ...cards,
        const ReviewSource(
          key: 'entry:he goes home:speak',
          kind: ReviewKind.sentence,
          question: 'he goes home',
          english: 'He goes home.',
          answer: '他回家。',
          chinese: '原句：He go home.\n语法：第三人称单数。',
          sourceLabel: '外教纠错 · 伴读',
          origin: 'favorite',
          cardType: 'speak',
        ),
        source('I like lemons.', label: '外教伴读'),
      ];
      DailyReviewState state = const DailyReviewState().synchronize(
        sources,
        now,
      );
      state = state.grade(
        cards.first.key,
        fsrs.Rating.again,
        now,
        expectedReviews: 0,
      );
      final List<FsrsTutorItem> fresh = fsrsTutorItems(
        sources: sources,
        state: state,
        now: now,
      );
      expect(
        fresh.map((FsrsTutorItem item) => item.text),
        isNot(contains('boat')),
      );
      expect(fresh.first.badge, '纠错重练');
      expect(fresh.first.passage, 'He goes home.');
      expect(fresh.first.prompt, contains('He go home.'));
      expect(fresh.first.prompt, isNot(contains('语法')));
      expect(fresh.first.spokenCue, isNot(contains('He go home.')));
      expect(fresh[1].badge, '外教例句');
      final FsrsTutorItem next = fsrsTutorItems(
        sources: sources,
        state: state,
        now: now.add(const Duration(days: 1)),
      ).first;
      expect(next.text, 'boat');
      expect(next.badge, '薄弱回顾');
    },
  );

  test(
    'use the correct answer of an exam error, never an incorrect example',
    () {
      const ReviewSource correction = ReviewSource(
        key: 'exam:1',
        kind: ReviewKind.sentence,
        question: 'What color is the boat?',
        answer: 'It is yellow.',
        english: 'It are yellow.',
        chinese: '',
        sourceLabel: '绘本',
        origin: 'exam_error',
      );
      const List<ReviewSource> entries = <ReviewSource>[correction];
      final FsrsTutorItem item = fsrsTutorItems(
        sources: entries,
        state: const DailyReviewState().synchronize(entries, now),
        now: now,
      ).single;
      expect(item.passage, 'It is yellow.');
      expect(item.prompt, correction.question);
    },
  );

  testWidgets(
    'only explicit grades count, skip, demo and timeout do not write FSRS',
    (WidgetTester tester) async {
      DateTime clock = now;
      final _Voice voice = _Voice();
      final List<String> heard = <String>[];
      final ProviderContainer container = ProviderContainer(
        overrides: [
          reviewClockProvider.overrideWithValue(() => clock),
          reviewSourcesProvider.overrideWithValue(cards),
          wordBookProvider.overrideWith(_Book.new),
          learningSettingsProvider.overrideWith(_Settings.new),
          companionVoiceProvider.overrideWithValue(voice),
          wordPronunciationServiceProvider.overrideWithValue(
            WordPronunciationService(
              speakOverride: (String text) async {
                heard.add(text);
              },
              stopOverride: () async {},
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (BuildContext context) => TextButton(
                  onPressed: () => openFsrsTutorLesson(context),
                  child: const Text('开课'),
                ),
              ),
            ),
          ),
        ),
      );
      expect(container.read(fsrsTutorCountProvider), 5);
      Future<void> press(String label) async {
        await tester.ensureVisible(find.text(label));
        await tester.tap(find.text(label));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
      }

      expect(voice.calls, isEmpty);
      await press('开课');
      expect(voice.calls, <String>['How would you say that in English?']);
      expect(find.text('记得'), findsNothing);
      await press('给我提示');
      await press('跳过，不计分');
      await press('对照答案');
      expect(voice.calls.last, 'cat');
      await press('听老师示范');
      expect(heard, orderedEquals(voice.calls));
      expect(heard, hasLength(3));
      expect(container.read(dailyReviewProvider).days, isEmpty);
      await press('记得');
      expect(
        container.read(dailyReviewProvider).days[reviewDayKey(clock)]?.reviews,
        1,
      );
      await tester.tap(find.byTooltip('关闭自动示范'));
      await tester.pump();
      await press('对照答案');
      expect(voice.calls, hasLength(3));
      await press('和老师练习');
      expect(find.byType(ReadingCompanionScreen), findsOneWidget);
      clock = now.add(fsrsTutorLength);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.byType(ReadingCompanionScreen), findsNothing);
      expect(find.text('15 分钟到了'), findsOneWidget);
      expect(find.textContaining('已记录 1 项自评'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
