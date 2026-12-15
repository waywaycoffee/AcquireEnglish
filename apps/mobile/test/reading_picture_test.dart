import 'package:common_learn_english/features/digital_human/data/companion_voice.dart';
import 'package:common_learn_english/features/learn_loop/data/learn_loop_client.dart';
import 'package:common_learn_english/features/reading/data/reading_picture.dart';
import 'package:common_learn_english/features/reading/domain/book_lesson.dart';
import 'package:common_learn_english/features/reading/domain/book_lesson_plan.dart';
import 'package:common_learn_english/features/reading/presentation/reading_companion_screen.dart';
import 'package:common_learn_english/features/settings/presentation/settings_provider.dart';
import 'package:common_learn_english/features/shared/data/word_pronunciation_service.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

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

const ReadingPageKey key = (
  bookId: 'raz-test',
  index: 4,
  imagePath: '/page-005.jpg',
);
const Map<String, dynamic> sample = <String, dynamic>{
  'page_index': 4,
  'observations': <Map<String, String>>[
    <String, String>{
      'side': 'left',
      'detail': 'She has a yellow pencil.',
      'hint': 'Look at her hand.',
      'question': 'What color is the pencil?',
      'word': 'pencil',
    },
    <String, String>{
      'side': 'right',
      'detail': 'She has a red book.',
      'hint': 'Look at the bed.',
      'question': 'What is she holding?',
      'word': 'book',
    },
  ],
};

void main() {
  test(
    'grounded questions keep sides separate and reject stale or invalid illustrations',
    () {
      final ReadingPicture page = ReadingPicture.fromResponse(sample, 4);
      expect(page.focus('右边')?.word, 'book');
      expect(page.focus('on the left')?.word, 'pencil');
      expect(page.focus('', offset: 1)?.ask, contains('right'));
      expect(page.evidence, contains('red book'));
      expect(ReadingPicture.fromResponse(sample, 3).items, isEmpty);
      expect(
        ReadingPicture.fromResponse(<String, Object>{
          'page_index': 4,
          'observations': <Object?>[<String, dynamic>{}, null],
        }, 4).items,
        isEmpty,
      );
      expect(asksAboutPicture('What is the girl holding?'), isTrue);
      expect(asksAboutPicture('图片里的女孩穿着什么'), isTrue);
    },
  );
  test(
    'requests use book reference only, coalesce and cache; offline errors are retryable',
    () async {
      final Dio dio = Dio();
      int calls = 0;
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest:
              (RequestOptions options, RequestInterceptorHandler handler) {
                calls++;
                expect(
                  options.path,
                  'https://api.example/api/reading/tapbooks/raz-test/vision',
                );
                expect(options.headers['Authorization'], 'Bearer test');
                expect(options.data, <String, int>{'page_index': 4});
                if (calls == 1) {
                  handler.reject(DioException(requestOptions: options));
                  return;
                }
                handler.resolve(
                  Response(requestOptions: options, data: sample),
                );
              },
        ),
      );
      final ReadingPictureClient client = ReadingPictureClient(
        baseUrl: 'https://api.example/',
        token: 'test',
        dio: dio,
      );
      expect((await client.load(key)).items, isEmpty);
      final List<ReadingPicture> both = await Future.wait(
        <Future<ReadingPicture>>[client.load(key), client.load(key)],
      );
      expect(both.first.items.length, 2);
      expect((await client.load(key)).items.length, 2);
      expect(calls, 2);
      client.dispose();
    },
  );

  test('only questions about the illustration trigger new analysis', () {
    for (final String text in <String>[
      'I love drawing.',
      'We have a family photo.',
      'What does picture mean?',
      'I saw a picture of a bear.',
      '我喜欢画画',
    ]) {
      expect(needsPictureAnalysis(text), isFalse, reason: text);
    }
    for (final String text in <String>[
      'What is the girl holding?',
      'What do you see?',
      'Can you describe this picture?',
      '图里有几只猫？',
      '她穿着什么？',
    ]) {
      expect(needsPictureAnalysis(text), isTrue, reason: text);
    }
  });

  testWidgets(
    'picture chat and child-led turns keep the quiz intact and restore it on request',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final Dio dio = Dio();
      int analyses = 0;
      final List<String> heard = <String>[];
      final List<Map<String, dynamic>> requests = <Map<String, dynamic>>[];
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (RequestOptions opts, RequestInterceptorHandler h) {
            if (opts.path.endsWith('/vision')) {
              analyses++;
              Future<void>.delayed(const Duration(seconds: 6), () {
                h.resolve(Response(requestOptions: opts, data: sample));
              });
            } else {
              requests.add(opts.data as Map<String, dynamic>);
              h.resolve(
                Response(
                  requestOptions: opts,
                  data: <String, String>{
                    'reply':
                        'You noticed the yellow pencil. What do you draw with yours?',
                  },
                ),
              );
            }
          },
        ),
      );
      final ReadingPictureClient client = ReadingPictureClient(
        baseUrl: 'https://api.example/',
        token: 'test',
        dio: dio,
      );
      final BookLesson lesson = BookLesson(
        title: 'A book',
        level: 'B',
        plan: BookLessonPlan.build(
          title: 'A book',
          level: 'B',
          pages: const <String>['', '', '', '', 'The fox was hungry.'],
        ),
      );
      while (lesson.stage != LessonStage.quiz && !lesson.finished) {
        lesson.skip();
      }
      expect(lesson.check, isNotNull);
      final Map<String, dynamic> before = lesson.snapshot();
      final CompanionBook book = CompanionBook(
        index: 4,
        length: 5,
        pageAt: (int i) => CompanionPage(
          number: i + 1,
          total: 5,
          title: 'A book',
          imageUrl: 'https://example.org/page-005.jpg',
        ),
        textAt: (int i) async => 'The fox was hungry.',
        onPageChanged: (_) {},
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            readingPictureProvider.overrideWithValue(client),
            companionVoiceProvider.overrideWithValue(_RecordedTeacher()),
            learningSettingsProvider.overrideWith(_Settings.new),
            readingTutorProvider.overrideWithValue(LearnLoopClient(dio: dio)),
            wordPronunciationServiceProvider.overrideWithValue(
              WordPronunciationService(
                speakOverride: (String text) async {
                  heard.add(text);
                },
              ),
            ),
          ],
          child: MaterialApp(
            home: ReadingCompanionScreen(
              lesson: lesson,
              pictureBookId: 'raz-test',
              page: book.pageAt(4),
              book: book,
              materialId: 'book',
              materialType: 'tapbook',
              chunkText: 'The fox was hungry.',
            ),
          ),
        ),
      );
      Future<void> step() async {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        await tester.pump();
      }

      await step();
      await tester.pump(const Duration(seconds: 3));
      expect(analyses, 0, reason: 'Opening a lesson never pre-pays for vision');
      await tester.tap(find.text('看图聊'));
      await step();
      await tester.pump(const Duration(seconds: 4));
      expect(find.text('正在看图…'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await step();
      expect(heard.last, contains('What color is the pencil?'));
      expect(find.text('回课堂'), findsOneWidget);
      expect(find.text(lesson.option(0)), findsNothing);
      await tester.enterText(find.byType(TextField), 'Yellow');
      await tester.pump();
      await tester.tap(find.byTooltip('发送作答'));
      await step();
      expect(requests.single['context_excerpt'], contains('yellow pencil'));
      expect(heard.last, contains('draw with yours'));
      await tester.tap(find.text('看图聊'));
      await step();
      expect(heard.last, contains('What is she holding?'));
      expect(analyses, 1, reason: 'Both panels share a single analysis');
      expect(requests.length, 1);
      expect(lesson.snapshot(), before);
      await tester.tap(find.text('回课堂'));
      await step();
      expect(heard.last, endsWith(lesson.question));
      expect(find.text(lesson.option(0)), findsOneWidget);
      await tester.tap(find.text('自由聊'));
      await step();
      expect(find.text('课堂已暂停'), findsOneWidget);
      await tester.tap(find.byTooltip('学习记忆'));
      await step();
      expect(find.text('清除跨书记忆'), findsOneWidget);
      await tester.tap(find.text('继续阅读'));
      await step();
      expect(lesson.snapshot(), before);
      await tester.pumpWidget(const SizedBox());
      client.dispose();
    },
  );
}
