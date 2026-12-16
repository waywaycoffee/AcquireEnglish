import 'dart:async';
import 'package:common_learn_english/features/ai_tutor/presentation/timed_tutor_room.dart';
import 'package:common_learn_english/features/reading/domain/companion_dialogue.dart';

import 'package:common_learn_english/features/digital_human/data/companion_voice.dart';
import 'package:common_learn_english/features/learn_loop/data/learn_loop_client.dart';
import 'package:common_learn_english/features/reading/data/reading_picture.dart';
import 'package:common_learn_english/features/reading/domain/book_lesson.dart';
import 'package:common_learn_english/features/reading/domain/book_lesson_plan.dart';
import 'package:common_learn_english/features/reading/presentation/reading_companion_screen.dart';
import 'package:common_learn_english/features/settings/presentation/settings_provider.dart';
import 'package:common_learn_english/features/shared/data/word_pronunciation_service.dart';
import 'package:common_learn_english/features/words/presentation/word_book_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

class _Voice extends CompanionVoice {
  _Voice([this.waitForVoice]);
  final Completer<String>? waitForVoice;

  @override
  Future<String> resolve(
    LearningSettingsState settings,
    String text, {
    String? selected,
  }) async => waitForVoice == null
      ? 'https://example.org/teacher.mp3'
      : await waitForVoice!.future;
}

class _Settings extends LearningSettingsNotifier {
  @override
  LearningSettingsState build() => LearningSettingsState.defaults();
}

const String _id = 'raz-b-test';
const String _prepared = '/api/reading/tapbooks/$_id/prepared';
const String _ask = '/api/learn-loop/tutor/ask';
const String _text = 'The girl can draw.';
const String _question = 'What color is the pencil?';
const String _hint = 'Look at the tip.';
const String _followUp = 'Can you tell me in a sentence?';
const String _model = 'The pencil is yellow.';
const String _extension = 'Yellow is a color.';
const String _reply = 'What do you draw with your blue pencil?';
final Map<String, Object> _page = <String, Object>{
  'page_index': 1,
  'observations': <Map<String, Object>>[
    <String, Object>{
      'side': 'whole',
      'detail': 'She has a yellow pencil.',
      'question': _question,
      'hint': _hint,
      'word': 'pencil',
      'lessons': <String, Object>{
        for (final String band in const <String>[
          'starter',
          'builder',
          'explorer',
        ])
          band: <String, Object>{
            'version': 1,
            'band': band,
            'kind': 'color',
            'subject': 'pencil',
            'answer': 'yellow',
            'question': _question,
            'hint': _hint,
            'choice': 'Is it blue or yellow?',
            'model': _model,
            'follow_up': _followUp,
            'extension': _extension,
            'transfer': 'What else is yellow?',
          },
      },
    },
  ],
};

class _Room {
  _Room(this.tester);
  final WidgetTester tester;
  final List<String> heard = <String>[];
  final List<RequestOptions> calls = <RequestOptions>[];
  final BookLesson lesson = BookLesson(
    title: 'Art',
    level: 'B',
    plan: BookLessonPlan.build(
      title: 'Art',
      level: 'B',
      pages: const <String>['', _text],
    ),
  );

  Future<void> open({
    bool guided = true,
    bool lastPage = true,
    String reply = _reply,
    DateTime Function()? clock,
    bool slow = false,
    Completer<String>? voiceDelay,
    Completer<void>? tutorDelay,
  }) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final Dio dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest:
            (RequestOptions opts, RequestInterceptorHandler handler) async {
              calls.add(opts);
              if (opts.uri.path == _ask && tutorDelay != null) {
                await tutorDelay.future;
              }
              if (slow && opts.uri.path == _prepared) {
                await Future<void>.delayed(const Duration(seconds: 5));
              }
              handler.resolve(
                Response<Map<String, Object>>(
                  requestOptions: opts,
                  data: opts.uri.path == _ask
                      ? <String, String>{'reply': reply}
                      : _page,
                ),
              );
            },
      ),
    );
    final ReadingPictureClient pictures = ReadingPictureClient(
      baseUrl: 'https://api.example/',
      token: 'test',
      dio: dio,
    );
    addTearDown(pictures.dispose);
    final CompanionBook book = CompanionBook(
      index: 1,
      length: lastPage ? 2 : 3,
      pageAt: (int i) => CompanionPage(
        number: i + 1,
        total: lastPage ? 2 : 3,
        title: 'Art',
        imageUrl: 'https://example.org/page-$i.jpg',
      ),
      textAt: (int i) async => i == 1 ? _text : '',
      onPageChanged: (int _) {},
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          readingPictureProvider.overrideWithValue(pictures),
          readingTutorProvider.overrideWithValue(LearnLoopClient(dio: dio)),
          companionVoiceProvider.overrideWithValue(_Voice(voiceDelay)),
          learningSettingsProvider.overrideWith(_Settings.new),
          wordPronunciationServiceProvider.overrideWithValue(
            WordPronunciationService(
              speakOverride: (String text) async => heard.add(text),
            ),
          ),
        ],
        child: MaterialApp(
          home: TimedTutorRoom(
            now: clock ?? DateTime.now,
            child: ReadingCompanionScreen(
              lesson: guided ? lesson : null,
              conversation: true,
              pictureBookId: _id,
              page: book.pageAt(1),
              book: book,
              materialId: _id,
              materialType: 'tapbook',
              chunkText: _text,
              level: 'B',
            ),
          ),
        ),
      ),
    );
    await step();
  }

  Future<void> step() async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump();
  }

  Future<void> say(String text) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.pump();
    await tester.tap(find.byTooltip('发送作答'));
    await step();
  }
}

void main() {
  for (final bool last in [false, true]) {
    testWidgets('a missing view never turns into homework (last page $last)', (
      tester,
    ) async {
      final room = _Room(tester);
      await room.open(
        guided: false,
        lastPage: last,
        reply:
            "I don't have the page in front of me. What else do you see on it?",
      );
      await room.say('My pencil is blue.');
      expect(room.calls.where((call) => call.uri.path == _ask), hasLength(1));
      expect(room.heard.join(' '), isNot(contains("don't have the page")));
      expect(room.heard.last, isNot(contains('?')));
      if (last) {
        expect(find.text('结束并返回'), findsOneWidget);
      } else {
        expect(find.byType(TextField), findsOneWidget);
        expect(room.heard.last, contains('turn the page'));
      }
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets(
    'what comes next at the end closes locally without a tutor call',
    (tester) async {
      final room = _Room(tester);
      await room.open(guided: false);
      await room.say('A clown face. What comes next?');
      expect(room.calls.where((call) => call.uri.path == _ask), isEmpty);
      expect(room.heard.last, contains('end of the story'));
      expect(find.text('结束并返回'), findsOneWidget);
      await tester.pump(const Duration(seconds: 15));
      expect(room.heard.last, contains('end of the story'));
      expect(find.byType(TextField), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  test(
    'grounded lessons skip unreadable pages and do not treat title-page metadata as a prompt',
    () {
      expect(
        canTeachBookText(
          '~— > O.., oO = C —_ as DD ore yo ct 2) aO C - FI Light and Heavy ¢ Level B',
        ),
        isFalse,
      );
      expect(canTeachBookText('Illustrated by Tom'), isFalse);
      expect(canTeachBookText('This dog is light. I can lift it.'), isTrue);
      expect(
        companionBookText(
          'This rock is heavy. Light and Heavy ¢ Level B 5',
          title: 'Light and Heavy',
        ),
        'This rock is heavy.',
      );
      expect(wantsToFinishTutorLesson('Can we stop now?'), isTrue);
      expect(wantsToFinishTutorLesson('下课吧。'), isTrue);
      expect(wantsToFinishTutorLesson('Stop asking me that.'), isFalse);
      expect(wantsToFinishTutorLesson('I stopped at school.'), isFalse);
    },
  );

  testWidgets(
    'the wall clock removes an active book lesson with no late voice',
    (tester) async {
      final room = _Room(tester);
      DateTime now = DateTime(2026, 12, 16, 8);
      final pending = Completer<String>();
      await room.open(clock: () => now, voiceDelay: pending);
      expect(find.textContaining('剩余 15:00'), findsOneWidget);
      final before = room.lesson.snapshot();
      now = now.add(const Duration(minutes: 14, seconds: 32));
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('收尾时间'), findsOneWidget);
      now = now.add(const Duration(seconds: 28));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(ReadingCompanionScreen), findsNothing);
      expect(find.text('结束并返回'), findsOneWidget);
      pending.complete('https://example.org/late.mp3');
      await room.step();
      expect(room.heard, isEmpty);
      expect(room.lesson.snapshot(), before);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('a spoken request to finish exits without sending a new turn', (
    tester,
  ) async {
    final room = _Room(tester);
    await room.open();
    final before = room.lesson.snapshot();
    await room.say('Can we stop now?');
    expect(find.text('结束并返回'), findsOneWidget);
    expect(room.calls.where((call) => call.uri.path == _ask), isEmpty);
    expect(room.lesson.snapshot(), before);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a repeated question on the last story page closes the room', (
    tester,
  ) async {
    final room = _Room(tester);
    await room.open(guided: false);
    await room.say('My pencil is blue.');
    expect(room.heard.last, _reply);
    await room.say('I draw old trains.');
    expect(room.heard.where((s) => s == _reply), hasLength(1));
    expect(room.heard.last, contains('end of the story'));
    expect(find.text('结束并返回'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'a child can save a grammar correction and the teacher example to FSRS',
    (WidgetTester tester) async {
      final _Room room = _Room(tester);
      await room.open();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ReadingCompanionScreen)),
        listen: false,
      );
      Future<void> tap(Finder button) async {
        await tester.ensureVisible(button);
        await tester.pump();
        await tester.tap(button);
        await room.step();
      }

      await tap(find.text('收藏讲解 / 单词').first);
      await tap(find.text('收藏整段讲解'));
      final teacher = container.read(wordBookProvider).single;
      expect(teacher.isSchedulable, isTrue);
      expect(teacher.occurrences.single.sentence, contains(_question));
      expect(teacher.occurrences.single.course, '外教伴读');

      await room.say('The pencil yellow.');
      expect(find.textContaining('这里少了 is'), findsOneWidget);
      expect(find.text('地道说法'), findsOneWidget);
      expect(room.heard.last, contains(_model));
      expect(room.heard.last, isNot(contains('The pencil yellow.')));
      await tap(find.text('收藏纠错到 FSRS'));
      await tap(find.text('收藏纠错记录'));
      final correction = container
          .read(wordBookProvider)
          .singleWhere((e) => e.word == 'the pencil is yellow');
      expect(correction.isSchedulable, isTrue);
      final example = correction.occurrences.single;
      expect(example.sentence, _model);
      expect(example.chinese, contains('原句：The pencil yellow.'));
      expect(example.chinese, contains('地道说法：$_model'));
      expect(example.chinese, contains('语法：这里少了 is'));
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('a child can add to a pending turn without a late spoken reply', (
    WidgetTester tester,
  ) async {
    final _Room room = _Room(tester);
    final Completer<void> pending = Completer<void>();
    await room.open(tutorDelay: pending);
    final Map<String, dynamic> before = room.lesson.snapshot();
    await room.say('My pencil is blue.');
    expect(find.byTooltip('我还想说'), findsOneWidget);
    await tester.tap(find.byTooltip('补充文字'));
    await room.step();
    expect(find.byType(TextField), findsOneWidget);
    pending.complete();
    await room.step();
    expect(room.heard, isNot(contains(_reply)));
    expect(find.text('重试'), findsNothing);
    expect(room.lesson.snapshot(), before);
    await room.say('My dog is called Max.');
    expect(room.calls.where((r) => r.uri.path == _ask), hasLength(1));
    expect(room.heard.last, contains('Max'));
    expect(room.lesson.snapshot(), before);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('continuous listening requires an explicit start', (
    WidgetTester tester,
  ) async {
    final _Room room = _Room(tester);
    await room.open();
    await tester.tap(find.text('连续对话'));
    await room.step();
    expect(find.text('开始对话'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await room.step();
    expect(find.byTooltip('语音作答'), findsOneWidget);
    expect(find.text('结束对话'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a reply arriving in the background cannot start playback', (
    WidgetTester tester,
  ) async {
    final _Room room = _Room(tester);
    final audio = Completer<String>();
    await room.open(voiceDelay: audio);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    audio.complete('https://example.org/background.mp3');
    await room.step();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await room.step();
    expect(room.heard, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('turning a preview page discards a pending teacher clip', (
    WidgetTester tester,
  ) async {
    final _Room room = _Room(tester);
    final Completer<String> audio = Completer<String>();
    await room.open(voiceDelay: audio);
    expect(find.text('准备朗读'), findsOneWidget);
    expect(find.text('等你说'), findsNothing);
    await tester.tap(find.byTooltip('上一页'));
    await tester.pump();
    audio.complete('https://example.org/old-page.mp3');
    await room.step();
    expect(room.heard, isEmpty);
    expect(find.text('准备朗读'), findsNothing);
    await tester.pump(const Duration(seconds: 14));
    expect(room.heard, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'prepared warm-up gives a hint, builds a sentence and returns to the same story task',
    (WidgetTester tester) async {
      final _Room room = _Room(tester);
      final Map<String, dynamic> before = room.lesson.snapshot();
      await room.open();
      expect(room.heard.single, contains(_question));
      await room.say('Blue.');
      expect(room.heard.last, contains(_hint));
      expect(room.heard.last, isNot(contains('yellow')));
      await room.say('Yellow.');
      expect(room.heard.last, contains(_followUp));
      await room.say(_model);
      expect(room.heard.last, contains(_extension));
      expect(room.heard.last, endsWith(room.lesson.question));
      expect(room.lesson.snapshot(), before);
      final RequestOptions only = room.calls.single;
      expect(only.method, 'POST');
      expect(only.uri.path, _prepared);
      expect(only.data, <String, int>{'page_index': 1});
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('a personal aside in picture chat is not a wrong color answer', (
    WidgetTester tester,
  ) async {
    final _Room room = _Room(tester);
    await room.open(guided: false);
    await tester.tap(find.text('看图聊'));
    await room.step();
    expect(room.heard.last, contains(_question));
    await room.say('My pencil is blue.');
    final RequestOptions call = room.calls
        .where((RequestOptions c) => c.uri.path == _ask)
        .single;
    expect(
      (call.data as Map<String, Object?>)['message'],
      contains('My pencil is blue.'),
    );
    expect(room.heard.last, _reply);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a late lesson cannot replace an already spoken story opening', (
    WidgetTester tester,
  ) async {
    final _Room room = _Room(tester);
    await room.open(slow: true);
    await tester.pump(const Duration(seconds: 2));
    await room.step();
    expect(room.heard.single, endsWith(room.lesson.question));
    await tester.pump(const Duration(seconds: 4));
    await room.step();
    expect(room.heard.single, endsWith(room.lesson.question));
    expect(room.calls.single.uri.path, _prepared);
    await tester.pumpWidget(const SizedBox());
  });

  test('book level and the learner support signal select the band locally', () {
    expect(pictureLessonBand('A', 'raz-aa-fox', needsHints: false), 'starter');
    expect(pictureLessonBand('B1', 'raz-f-fox', needsHints: false), 'builder');
    expect(pictureLessonBand('F', 'raz-f-fox', needsHints: true), 'starter');
    expect(pictureLessonBand('K', 'raz-k-fox', needsHints: false), 'explorer');
    expect(pictureLessonBand('K', 'raz-k-fox', needsHints: true), 'builder');
    expect(pictureLessonBand('Level D', '', needsHints: false), 'starter');
    expect(pictureLessonBand('A2', 'other', needsHints: false), 'builder');
  });

  test('only plans grounded in this panel can start a closed exercise', () {
    final Map<String, Object> row =
        (_page['observations']! as List<Map<String, Object>>).first;
    final PictureObservation? stale = PictureObservation.parse(<String, Object>{
      ...row,
      'detail': 'She has a green ball.',
    });
    expect(stale?.lessons, isEmpty);
    expect(stale?.question, _question);
    expect(PictureObservation.parse(row)?.lessons.length, 3);
    expect(ReadingPicture.fromResponse(_page, 3).items, isEmpty);
  });

  testWidgets('a child may leave the warm-up without affecting the book', (
    WidgetTester tester,
  ) async {
    final _Room room = _Room(tester);
    final Map<String, dynamic> before = room.lesson.snapshot();
    await room.open();
    expect(find.text('看图热身'), findsOneWidget);
    await room.say('继续读');
    expect(find.text('看图热身'), findsNothing);
    expect(room.heard.last, room.lesson.question);
    expect(room.lesson.snapshot(), before);
    expect(room.calls.single.uri.path, _prepared);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'warm-up can pause for an aside then return to the unanswered prompt',
    (WidgetTester tester) async {
      final _Room room = _Room(tester);
      final Map<String, dynamic> before = room.lesson.snapshot();
      await room.open();
      await room.say('My pencil is blue.');
      expect(room.calls.last.uri.path, _ask);
      expect(room.heard.last, _reply);
      expect(find.text('回课堂'), findsOneWidget);
      await tester.tap(find.text('回课堂'));
      await room.step();
      expect(room.heard.last, endsWith(room.lesson.question));
      expect(room.lesson.snapshot(), before);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'two requests for help lead to a choice and a spoken model without asking the tutor',
    (WidgetTester tester) async {
      final _Room room = _Room(tester);
      await room.open();
      await room.say('给我提示');
      expect(room.heard.last, contains(_hint));
      await room.say('I don’t know.');
      expect(room.heard.last, contains('blue or yellow'));
      await room.say('示范一下');
      expect(room.heard.last, contains(_model));
      await room.say(_model);
      expect(room.heard.last, endsWith(room.lesson.question));
      expect(room.calls.single.uri.path, _prepared);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
