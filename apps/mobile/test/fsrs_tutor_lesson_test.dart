import 'package:dio/dio.dart';
import 'package:common_learn_english/features/learn_loop/data/learn_loop_client.dart';
import 'package:common_learn_english/features/ai_tutor/domain/daily_teaching.dart';
import 'dart:convert';
import 'dart:typed_data';

import 'package:common_learn_english/features/ai_tutor/domain/fsrs_tutor_lesson.dart';
import 'package:common_learn_english/features/ai_tutor/presentation/fsrs_tutor_lesson.dart';
import 'package:common_learn_english/features/ai_tutor/presentation/tutor_duration.dart';
import 'package:common_learn_english/features/ai_tutor/presentation/ai_tutor_liveclass_screen.dart';
import 'package:common_learn_english/features/ai_tutor/domain/liveclass_sample_lesson.dart';
import 'package:common_learn_english/features/authentication/presentation/account_storage.dart';
import 'package:common_learn_english/features/daily_review/domain/daily_review.dart';
import 'package:common_learn_english/features/daily_review/presentation/daily_review_provider.dart';
import 'package:common_learn_english/features/digital_human/data/companion_voice.dart';
import 'package:common_learn_english/features/reading/presentation/reading_companion_screen.dart';
import 'package:common_learn_english/features/settings/presentation/settings_provider.dart';
import 'package:common_learn_english/features/shared/data/word_pronunciation_service.dart';
import 'package:common_learn_english/features/shared/presentation/coach_overlay_gate.dart';
import 'package:common_learn_english/features/words/presentation/word_book_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fsrs/fsrs.dart' as fsrs;
import 'package:hive_ce/hive.dart';

Widget _withShortcut(BuildContext context, Widget? child) => Stack(
  fit: StackFit.expand,
  children: [
    child!,
    const CoachOverlayGate(child: IgnorePointer(child: Text('伴读悬浮球'))),
  ],
);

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
    'daily teacher waits, scaffolds, hears a question and finishes without another question',
    () {
      final item = fsrsTutorItems(
        sources: cards,
        state: const DailyReviewState().synchronize(cards, now),
        now: now,
      ).first;
      final t = DailyTeaching(item)..open = false;
      String? reply({
        bool help = false,
        bool question = false,
        bool pause = false,
        bool corrected = false,
      }) => t.respond(
        'I have one.',
        help: help,
        question: question,
        corrected: corrected,
        pause: pause,
        repeat: false,
        windingDown: false,
      );
      expect(reply(pause: true), contains('time'));
      expect(t.shown, isFalse);
      expect(reply(help: true), contains('clue'));
      expect(t.open, isTrue);
      expect(t.shown, isFalse);
      expect(reply(help: true), contains(item.text));
      expect(t.shown, isTrue);
      expect(reply(question: true), isNull);
      expect(t.attempts, 0);
      expect(reply(corrected: true), isNull);
      expect(t.move, TeachingMove.recast);
      expect(t.polish('Yes! Where? Why?'), 'Yes! Where?');
      reply();
      expect(t.finished, isTrue);
      expect(t.polish('Nice. What next?'), 'Nice.');
    },
  );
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

  testWidgets('a lesson clock ends exactly once, including across a resume', (
    WidgetTester tester,
  ) async {
    for (final int minutes in tutorMinuteChoices) {
      DateTime t = now;
      int ends = 0;
      final clock = TutorLessonClock(
        minutes: minutes,
        now: () => t,
        onEnd: () => ends++,
      );
      expect(clock.label, '${minutes}:00');
      t = now
          .add(Duration(minutes: minutes))
          .subtract(const Duration(seconds: 30));
      await tester.pump(const Duration(seconds: 1));
      expect(clock.windingDown, isTrue);
      expect(clock.label, '0:30');
      expect(ends, 0);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      t = now.add(Duration(minutes: minutes));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(seconds: 1));
      clock.refresh();
      expect(clock.value, 0);
      expect(ends, 1);
      clock.dispose();
    }
    expect(tutorMinuteChoices.map(fsrsTutorCardLimit), [3, 6, 9, 9]);
  });

  testWidgets('a generated lesson wraps up at its selected deadline', (
    WidgetTester tester,
  ) async {
    DateTime t = now;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          learningSettingsProvider.overrideWith(_Settings.new),
          companionVoiceProvider.overrideWithValue(_Voice()),
        ],
        child: MaterialApp(
          builder: _withShortcut,
          home: AiTutorLiveclassScreen(
            args: TutorLiveclassArgs(
              lesson: sampleFilmBorrowLesson,
              minutes: 10,
            ),
            now: () => t,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('剩余 10:00'), findsOneWidget);
    expect(find.text('伴读悬浮球'), findsNothing);
    t = now.add(const Duration(minutes: 9, seconds: 40));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('准备下课 0:20'), findsOneWidget);
    t = now.add(const Duration(minutes: 10));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('10 分钟到了'), findsOneWidget);
    expect(find.text('提前结束'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'daily class keeps chat, reopens board on help and writes only explicit ratings',
    (WidgetTester tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(844, 360);
      addTearDown(tester.view.reset);
      DateTime clock = now;
      final _Voice voice = _Voice();
      final List<String> heard = <String>[];
      final requests = <Map>[];
      final dio = Dio()..interceptors.add(InterceptorsWrapper(onRequest:(options,handler){
        requests.add(options.data as Map);
        handler.resolve(Response(requestOptions:options,statusCode:200,data:requests.length==1?
          {'source':'fallback','reply':''}:
          {'source':'deepseek','reply':'Where does he work?', 'subtitle_zh':'他在哪里工作？'}));
      }));
      final ProviderContainer container = ProviderContainer(
        overrides: [
          readingTutorProvider.overrideWithValue(LearnLoopClient(dio:dio)),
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
            builder: _withShortcut,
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

      await press('开课');
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.textContaining('每日精品私教课'), findsOneWidget);
      expect(find.text('记得'), findsNothing);
      expect(find.byTooltip('展开聊天记录'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel(RegExp('查看课堂对话')));
      await tester.pump();
      expect(find.text('课堂对话'),findsOneWidget);
      await tester.tap(find.byTooltip('返回视频'));
      await tester.pump();
      expect(find.byTooltip('展开聊天记录'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
      await tester.tap(find.byTooltip('展开聊天记录'));
      await tester.pump();
      await tester.tap(find.byTooltip('收起课件'));
      await tester.pump();
      expect(find.text('给我提示'), findsNothing);
      await tester.enterText(find.byType(TextField), "I don't know.");
      await tester.pump();
      await tester.tap(find.byTooltip('发送作答'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('带我说'), findsOneWidget);
      await press('看答案并练习');
      expect(find.text('记得'), findsOneWidget);
      expect(container.read(dailyReviewProvider).days, isEmpty);
      await tester.tap(find.byTooltip('收起聊天记录'));
      await tester.pump();
      await tester.enterText(find.byType(TextField),'My uncle drives a bus.');
      await tester.pump();
      await tester.tap(find.byTooltip('发送作答'));
      await tester.pump(const Duration(milliseconds:500));
      await press('重试');
      await tester.pump(const Duration(milliseconds:500));
      expect(requests.length,2);
      expect(requests.first['history'],requests.last['history']);
      expect(requests.last['message'],'My uncle drives a bus.');
      expect(find.text('他在哪里工作？'),findsOneWidget);
      expect(container.read(dailyReviewProvider).days,isEmpty);
      await press('记得');
      expect(
        container.read(dailyReviewProvider).days[reviewDayKey(clock)]?.reviews,
        1,
      );
      await press('跳过，不计分');
      clock = now.add(const Duration(minutes: 15));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.textContaining('已记录 1 项自评'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'only explicit grades count, skip, demo and timeout do not write FSRS',
    (WidgetTester tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(400, 800);
      addTearDown(tester.view.reset);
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
            builder: _withShortcut,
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
      container.read(tutorMinutesProvider.notifier).select(5);
      expect(find.text('伴读悬浮球'), findsOneWidget);
      await press('开课');
      expect(find.text('伴读悬浮球'), findsNothing);
      expect(find.text('第 1 / 3 项'), findsOneWidget);
      expect(find.textContaining('5:00'), findsOneWidget);
      await press('提前结束');
      expect(find.text('本次复习结束'), findsOneWidget);
      expect(container.read(dailyReviewProvider).days, isEmpty);
      await press('结束课堂');
      await tester.pumpAndSettle();
      expect(find.text('伴读悬浮球'), findsOneWidget);
      voice.calls.clear();
      heard.clear();
      container.read(tutorMinutesProvider.notifier).select(15);
      await press('开课');
      expect(find.textContaining('15:00'), findsOneWidget);
      container.read(tutorMinutesProvider.notifier).select(20);
      expect(voice.calls, <String>['How would you say that in English?']);
      expect(find.text('记得'), findsNothing);
      await press('给我提示');
      await press('跳过，不计分');
      await press('对照答案');
      expect(find.text('伴读悬浮球'), findsNothing);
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
      expect(find.text('伴读悬浮球'), findsNothing);
      final practice = tester.widget<ReadingCompanionScreen>(
        find.byType(ReadingCompanionScreen),
      );
      expect(
        practice.reviewPrompt,
        contains('using “${practice.chunkText.split('\n').first}”'),
      );
      clock = now.add(const Duration(minutes: 15));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.byType(ReadingCompanionScreen), findsNothing);
      expect(find.text('15 分钟到了'), findsOneWidget);
      expect(find.text('伴读悬浮球'), findsNothing);
      expect(find.textContaining('已记录 1 项自评'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
