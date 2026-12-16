import 'package:common_learn_english/features/digital_human/data/companion_voice.dart';
import 'package:common_learn_english/features/reading/domain/book_lesson.dart';
import 'package:common_learn_english/features/reading/presentation/reading_companion_screen.dart';
import 'package:common_learn_english/features/settings/presentation/settings_provider.dart';
import 'package:common_learn_english/features/shared/data/word_pronunciation_service.dart';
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

void main() {
  testWidgets(
    'whole-book room keeps a task across page changes, quizzes and restarts',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      const List<String> pages = <String>[
        '',
        'The fox was thirsty.',
        'The bag was heavy.',
      ];
      final List<String> heard = <String>[];
      final List<int> visited = <int>[];
      final CompanionBook book = CompanionBook(
        index: 0,
        length: pages.length,
        pageAt: (int i) =>
            CompanionPage(number: i + 1, total: 3, title: 'The fox'),
        textAt: (int i) async => pages[i],
        onPageChanged: visited.add,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            companionVoiceProvider.overrideWithValue(_RecordedTeacher()),
            learningSettingsProvider.overrideWith(_Settings.new),
            wordPronunciationServiceProvider.overrideWithValue(
              WordPronunciationService(
                speakOverride: (String text) async {
                  heard.add(text);
                },
              ),
            ),
          ],
          child: MaterialApp(
            home: BookLessonRoom(
              id: 'room',
              title: 'The fox',
              level: 'B',
              pages: pages,
              book: book,
            ),
          ),
        ),
      );
      Future<void> advance() async {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump();
      }

      Future<void> submit(String answer) async {
        await tester.enterText(find.byType(TextField), answer);
        await tester.pump();
        await tester.tap(find.byTooltip('发送作答'));
        await advance();
      }

      await advance();
      expect(visited, <int>[1]);
      expect(find.textContaining('读故事  1/2'), findsOneWidget);
      await tester.tap(find.byTooltip('下一页'));
      await advance();
      expect(visited.last, 2);
      expect(heard, hasLength(1));
      // Speech may be streamed in two chunks. Check the entire new answer.
      final beforeHelp = heard.length;
      await submit('What does thirsty mean?');
      expect(
        heard.skip(beforeHelp).join(' '),
        contains('Thirsty means you want a drink. Back to our question.'),
      );
      expect(visited.last, 1);
      await submit('The fox was thirsty.');
      expect(visited.last, 2);
      expect(find.textContaining('读故事  2/2'), findsOneWidget);
      await submit('The bag was heavy.');
      await submit('I like the fox because it is cute.');
      expect(find.textContaining('练词句'), findsOneWidget);
      await submit('skip');
      await submit('skip');
      expect(find.textContaining('小测  1/2'), findsOneWidget);
      await submit('see');
      expect(heard.last, contains('Which option'));
      final BookLesson lesson = tester
          .widget<ReadingCompanionScreen>(find.byType(ReadingCompanionScreen))
          .lesson!;
      expect(lesson.attempts, 0);
      for (int i = 0; i < 2; i++) {
        final Finder choice = find.text(
          lesson.option(lesson.check!.correctIndex),
        );
        await tester.ensureVisible(choice);
        await tester.tap(choice);
        await advance();
      }
      expect(find.text('说收获'), findsOneWidget);
      await submit('skip');
      expect(find.textContaining('小测首答正确  2 / 2'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      await tester.tap(find.text('再读一遍'));
      await advance();
      expect(find.text('第 2 遍'), findsOneWidget);
      expect(heard.last, contains('different angle'));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
