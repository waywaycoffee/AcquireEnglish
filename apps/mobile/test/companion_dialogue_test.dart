import 'dart:async';
import 'package:common_learn_english/features/reading/data/reading_companion_client.dart';
import 'package:common_learn_english/features/digital_human/data/companion_voice.dart';
import 'package:common_learn_english/features/reading/presentation/reading_companion_screen.dart';
import 'package:common_learn_english/features/learn_loop/data/learn_loop_client.dart';
import 'package:common_learn_english/features/shared/data/word_pronunciation_service.dart';
import 'package:common_learn_english/features/settings/presentation/settings_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:common_learn_english/features/reading/domain/companion_dialogue.dart';
import 'package:common_learn_english/features/digital_human/presentation/guided_lesson_layer.dart';

class _RecordedTeacher extends CompanionVoice {
  @override
  Future<String> resolve(
    LearningSettingsState settings,
    String text, {
    String? selected,
  }) async => 'https://example.org/recording.mp3';
}

class _Settings extends LearningSettingsNotifier {
  @override
  LearningSettingsState build() => LearningSettingsState.defaults();
}

void main() {
  testWidgets(
    'title, mixed photo text, final story page and imprint remain separate',
    (tester) async {
      final heard = <String>[];
      final visited = <int>[];
      const title = 'Our Neighbors';
      const pages = [
        'Our Neighbors Written by Jill Blue Illustrated by Al Red',
        'VAAAP XTRX QWAAE Ann giving a speech QWQQSA CXCC BBA, Ann made a big speech in 2010.',
        'All the neighbors walked back home together that night.',
        'Our Neighbors Illustrated by Al Red Fountas & Pinnell DRA Reading Recovery9-10',
      ];
      final book = CompanionBook(
        index: 0,
        length: pages.length,
        pageAt: (i) =>
            CompanionPage(title: title, number: i + 1, total: pages.length),
        isCreditsPage: (i) => i == 3,
        textAt: (i) async {
          expect(
            i,
            isNot(3),
            reason: 'do not even request OCR for a known imprint',
          );
          return pages[i];
        },
        onPageChanged: visited.add,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            learningSettingsProvider.overrideWith(_Settings.new),
            companionVoiceProvider.overrideWithValue(_RecordedTeacher()),
            wordPronunciationServiceProvider.overrideWithValue(
              WordPronunciationService(
                speakOverride: (line) async {
                  heard.add(line);
                },
              ),
            ),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => openCompanionPractice(
                    context,
                    'book',
                    title,
                    pages.first,
                    page: book.pageAt(0),
                    book: book,
                    type: 'tapbook',
                    conversation: true,
                  ),
                  child: const Text('Read'),
                ),
              ),
            ),
          ),
        ),
      );
      Future<void> tap(Finder target) async {
        await tester.tap(target);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        await tester.pump();
      }

      await tap(find.text('Read'));
      expect(heard, isEmpty);
      await tap(find.text('进入正文'));
      expect(heard.single, contains('Ann made a big speech'));
      expect(heard.single, isNot(contains('XTRX')));
      await tap(find.byTooltip('下一页'));
      expect(heard.last, contains('neighbors'));
      expect(heard.last, isNot(contains('next?')));
      final count = heard.length;
      await tap(find.byTooltip('下一页'));
      expect(find.text('结束并返回'), findsOneWidget);
      expect(find.textContaining('Illustrated'), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(heard, hasLength(count));
      await tap(find.text('回看上一页正文'));
      expect(visited, [1, 2, 3, 2]);
      await tester.enterText(find.byType(TextField), 'What comes next?');
      await tester.pump();
      await tap(find.byTooltip('发送作答'));
      expect(find.text('结束并返回'), findsOneWidget);
      expect(heard.last, contains('end of the story'));
      await tap(find.text('结束并返回'));
      expect(find.text('Read'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  test('the ASR upload can be cancelled when switching to typing', () async {
    final dio = Dio();
    final token = CancelToken();
    final request = Completer<RequestOptions>();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          request.complete(options);
          handler.reject(
            DioException.requestCancelled(
              requestOptions: options,
              reason: 'Use text',
            ),
          );
        },
      ),
    );
    final waiting = ReadingCompanionClient(
      dio: dio,
    ).transcribe(bytes: [1, 2, 3], cancelToken: token);
    final outcome = expectLater(
      waiting,
      throwsA(
        isA<DioException>().having(CancelToken.isCancel, 'cancelled', true),
      ),
    );
    final options = await request.future;
    expect(options.cancelToken, same(token));
    expect(options.receiveTimeout, const Duration(seconds: 25));
    token.cancel();
    await outcome;
    dio.close();
  });

  Future<void> showGuide(
    WidgetTester tester,
    List<String> heard, {
    Dio? dio,
    Future<void>? waitForAudio,
  }) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          companionVoiceProvider.overrideWithValue(_RecordedTeacher()),
          learningSettingsProvider.overrideWith(_Settings.new),
          if (dio != null)
            readingTutorProvider.overrideWithValue(LearnLoopClient(dio: dio)),
          wordPronunciationServiceProvider.overrideWithValue(
            WordPronunciationService(
              speakOverride: (text) async {
                heard.add(text);
                if (waitForAudio != null) await waitForAudio;
              },
            ),
          ),
        ],
        child: const MaterialApp(
          home: ReadingCompanionScreen(
            materialId: 'timed',
            materialType: 'tapbook',
            conversation: true,
            chunkText: 'I read all by myself. I think all by myself.',
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('a single cue follows actual playback, not text arrival', (
    tester,
  ) async {
    final audio = <String>[];
    final finish = Completer<void>();
    await showGuide(tester, audio, waitForAudio: finish.future);
    await tester.pump(const Duration(seconds: 15));
    expect(audio, hasLength(1));
    finish.complete();
    await tester.pump();
    await tester.pump(const Duration(seconds: 11));
    expect(audio, hasLength(1));
    await tester.pump(const Duration(seconds: 2));
    expect(audio, hasLength(2));
    expect(audio.last, contains('action'));
    await tester.pump(const Duration(seconds: 30));
    expect(audio, hasLength(2));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'silence never interrupts a draft and a help tap keeps the draft',
    (tester) async {
      final audio = <String>[];
      await showGuide(tester, audio);
      await tester.enterText(find.byType(TextField), 'I rea');
      await tester.pump(const Duration(seconds: 13));
      expect(audio, hasLength(1));
      await tester.tap(find.text('给我提示'));
      await tester.pump();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'I rea',
      );
      expect(audio.last, contains('action'));
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'switching cancels the network call and no stale speech follows',
    (tester) async {
      final audio = <String>[];
      final dio = Dio();
      late RequestOptions request;
      late RequestInterceptorHandler pending;
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            request = options;
            pending = handler;
          },
        ),
      );
      await showGuide(tester, audio, dio: dio);
      await tester.enterText(
        find.byType(TextField),
        'Do you ever read with a friend?',
      );
      await tester.pump();
      await tester.tap(find.byTooltip('发送作答'));
      await tester.pump();
      await tester.pump();
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(request.data['tutor_voice_style'], 'native_teacher');
      expect(request.data['with_tts'], isFalse);
      expect(request.data['message'], contains('What can I do without help?'));
      await tester.tap(find.text('换个问题'));
      await tester.pump();
      expect(request.cancelToken!.isCancelled, isTrue);
      pending.resolve(
        Response(
          requestOptions: request,
          data: {'reply': 'Outdated question?'},
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 20));
      expect(audio, hasLength(2));
      expect(audio.last, contains('What comes next?'));
      expect(find.text('Outdated question?'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'book sheet and preview change teacher context and reader position',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final heard = <String>[];
      final visited = <int>[];
      const lines = [
        'This dog is light.',
        'The cat is hungry.',
        'The apple is red.',
      ];
      final lateCaption = Completer<String>();
      var delaySecond = true;
      final book = CompanionBook(
        index: 0,
        length: lines.length,
        pageAt: (i) =>
            CompanionPage(title: 'My book', number: i + 1, total: lines.length),
        textAt: (i) async =>
            i == 1 && delaySecond ? lateCaption.future : lines[i],
        onPageChanged: visited.add,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            learningSettingsProvider.overrideWith(_Settings.new),
            companionVoiceProvider.overrideWithValue(_RecordedTeacher()),
            wordPronunciationServiceProvider.overrideWithValue(
              WordPronunciationService(
                speakOverride: (line) async {
                  heard.add(line);
                },
              ),
            ),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => openCompanionPractice(
                    context,
                    'book',
                    'My book',
                    lines.first,
                    type: 'tapbook',
                    conversation: true,
                    page: book.pageAt(0),
                    book: book,
                  ),
                  child: const Text('Read'),
                ),
              ),
            ),
          ),
        ),
      );
      Future<void> settle() async {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        await tester.pump();
      }

      await tester.tap(find.text('Read'));
      await settle();
      expect(heard.single, contains('dog'));
      await tester.tap(find.byTooltip('嘈杂环境，逐句确认'));
      await settle();
      await tester.tap(find.byTooltip('下一页'));
      await settle();
      expect(find.textContaining('2 / 3 页'), findsOneWidget);
      await tester.tap(find.byTooltip('下一页'));
      await settle();
      lateCaption.complete(lines[1]);
      delaySecond = false;
      await settle();
      expect(find.textContaining('3 / 3 页'), findsOneWidget);
      expect(heard, hasLength(2));
      expect(heard.last, contains('apple'));
      expect(find.byTooltip('逐句确认已开，点此恢复自动判断'), findsOneWidget);
      await tester.tap(find.byTooltip('看原文'));
      await settle();
      await tester.tap(find.byTooltip('上一页').last);
      await settle();
      expect(heard, hasLength(2));
      await tester.tap(find.byTooltip('关闭原文'));
      await settle();
      await settle();
      expect(visited, [1, 2, 1]);
      expect(heard.last, contains('cat'));
      expect(find.textContaining('apple'), findsNothing);
      expect(find.textContaining('2 / 3 页'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'a narrow page still exposes the story, word audio and answer controls',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final audio = <String>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            companionVoiceProvider.overrideWithValue(_RecordedTeacher()),
            learningSettingsProvider.overrideWith(_Settings.new),
            wordPronunciationServiceProvider.overrideWithValue(
              WordPronunciationService(
                speakOverride: (line) async {
                  audio.add(line);
                },
              ),
            ),
          ],
          child: MaterialApp(
            theme: ThemeData.dark(),
            home: const ReadingCompanionScreen(
              materialId: 'page',
              materialType: 'tapbook',
              conversation: true,
              page: CompanionPage(
                title: 'Light and Heavy',
                number: 4,
                total: 11,
                imageUrl: 'not-a-url',
              ),
              source: 'Light and Heavy · 第 4 页',
              chunkText: 'This dog is light. I can lift it.',
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
      expect(find.textContaining('4 / 11 页'), findsOneWidget);
      expect(
        find.text('Which word describes the dog, heavy or light?'),
        findsOneWidget,
      );
      await tester.ensureVisible(find.text('lift'));
      await tester.tap(find.text('lift'));
      await tester.pump();
      expect(audio.last, 'lift');
      await tester.tap(find.byTooltip('看原文'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(SelectableText), findsOneWidget);
      await tester.tap(find.byTooltip('关闭原文'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      await tester.enterText(find.byType(TextField), 'Light');
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byTooltip('发送作答').hitTestable(), findsOneWidget);
      await tester.tap(find.byTooltip('发送作答'));
      await tester.pump();
      expect(find.textContaining('What can you lift?'), findsOneWidget);
      tester.view.viewInsets = FakeViewPadding.zero;
      tester.view.physicalSize = const Size(680, 320);
      await tester.pump();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'continue a page conversation, retry a missing reply without duplicating the child',
    (tester) async {
      final requests = <Map<String, dynamic>>[];
      final audio = <String>[];
      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            requests.add(Map<String, dynamic>.from(options.data as Map));
            handler.resolve(
              Response(
                requestOptions: options,
                data: {
                  'source': requests.length == 2 ? 'fallback' : 'deepseek',
                  'session_id': 'session1',
                  'reply': requests.length == 1
                      ? 'Who is thirsty?'
                      : 'Thirsty means you need a drink.',
                },
              ),
            );
          },
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            companionVoiceProvider.overrideWithValue(_RecordedTeacher()),
            learningSettingsProvider.overrideWith(_Settings.new),
            readingTutorProvider.overrideWithValue(LearnLoopClient(dio: dio)),
            wordPronunciationServiceProvider.overrideWithValue(
              WordPronunciationService(
                speakOverride: (text) async {
                  audio.add(text);
                },
              ),
            ),
          ],
          child: const MaterialApp(
            home: ReadingCompanionScreen(
              materialId: 'book1',
              materialType: 'tapbook',
              chunkText: 'Crow.',
              conversation: true,
            ),
          ),
        ),
      );
      Future<void> pumpReply() async {
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
      }

      await pumpReply();
      expect(find.text('Who is thirsty?'), findsOneWidget);
      await tester.tap(find.byTooltip('嘈杂环境，逐句确认'));
      await tester.pump();
      expect(find.text('逐句确认已开，转写后由你发送'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      await tester.tap(find.byTooltip('逐句确认已开，点此恢复自动判断'));
      await tester.pump();
      await tester.tap(find.byTooltip('放大老师头像'));
      await tester.pump();
      expect(find.byTooltip('缩小老师头像'), findsOneWidget);
      await tester.tap(find.byTooltip('缩小老师头像'));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'Why does he need water?');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send));
      await pumpReply();
      await tester.tap(find.text('重试'));
      await pumpReply();
      expect(requests.last['context_excerpt'], 'Crow.');
      expect(requests.last['session_id'], 'session1');
      expect(requests.last['history'], [
        {'role': 'assistant', 'content': 'Who is thirsty?'},
      ]);
      expect(find.text('Why does he need water?'), findsOneWidget);
      expect(audio, ['Who is thirsty?', 'Thirsty means you need a drink.']);
      await tester.pumpWidget(const SizedBox());
    },
  );

  test('lift survives OCR across a line break and an affirmative answer', () {
    final page = bookCaption(['This dog is light.', 'I can litt', 'it.']);
    final question = openingLine(page)!;
    expect(question, 'This dog is light. I can lift it. Can I lift it?');
    expect(quickReadingTurn(page, 'Yes', question), contains("That's right"));
  });
  test('RAZ page turns keep numbers in the story but skip page furniture', () {
    final text = companionBookText(
      '3 I read all by myself. All By Myself • Level B 10 I think all by myself.',
      title: 'All by myself',
    );
    expect(text, 'I read all by myself. I think all by myself.');
    expect(openingLine(text), isNot(contains('3 I read')));
    expect(
      companionBookText(
        '3 apples cost 5 dollars. How Many? · Level aa 12',
        title: 'How Many?',
      ),
      '3 apples cost 5 dollars.',
    );
    expect(
      companionBookText('I have 10 books. 2 cats sleep.', title: 'Counting'),
      'I have 10 books. 2 cats sleep.',
    );
  });

  test('page OCR and grounded opening', () {
    expect(
      usablePageText('~ O oo = C __ as DD ore yo ct 2 aO C FI Light'),
      isFalse,
    );
    final text = bookCaption([
      'This dog is heavy.',
      'I cannot lift it.',
      'Light and Heavy • Level B',
      '3',
    ]);
    expect(text, 'This dog is heavy. I cannot lift it.');
    final prompt = openingLine(text)!;
    expect(prompt, endsWith('Can I lift it?'));
    expect(quickReadingTurn(text, 'No', prompt), contains("That's right"));
    expect(quickReadingTurn(text, 'Yes', prompt), contains('check'));
    expect(
      quickReadingTurn(text, 'What does heavy mean?', prompt),
      contains('hard to lift'),
    );
  });
  test(
    'recast a missing copula without rewriting a valid or negative phrase',
    () {
      expect(
        recastDescription('My school bag very heavy', 'What feels heavy?'),
        contains('My school bag is very heavy.'),
      );
      expect(
        recastDescription('The puppy really small', 'small'),
        contains('The puppy is really small.'),
      );
      for (final line in [
        'My bag is heavy',
        'My bag not heavy',
        'My books heavy',
        'My bag feels heavy',
      ]) {
        expect(recastDescription(line, 'heavy'), isNull);
      }
    },
  );
  test('requests for help bypass grading', () {
    for (final text in [
      "I don’t know what is fable",
      "What does thirsty mean?",
      "没听懂",
      "fable是什么意思？",
    ]) {
      expect(asksForReadingHelp(text), isTrue);
    }
    expect(asksForReadingHelp('The crow was thirsty.'), isFalse);
  });
  test('use turn context and fit tutor API', () {
    expect(companionTurnPrompt('hungry'), contains('hungry'));
    expect(
      companionTurnPrompt('why', practiceQuestion: 'Who?'),
      contains('Who?'),
    );
    expect(
      companionTurnPrompt('a' * 5000, practiceQuestion: 'b' * 5000).length,
      lessThanOrEqualTo(2000),
    );
  });
  test('pages have separate keys without vocabulary tokens', () {
    final key = guidedPageKey('ABC', 'page one');
    expect(key, matches(RegExp(r'^[0-9]{48}$')));
    expect(key, guidedPageKey('ABC', 'page one'));
    expect(key, isNot(guidedPageKey('ABC', 'page two')));
    expect(key, isNot(guidedPageKey('other', 'page one')));
  });
}
