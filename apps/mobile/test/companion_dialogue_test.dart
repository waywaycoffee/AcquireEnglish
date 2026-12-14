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

class _Settings extends LearningSettingsNotifier {
  @override
  LearningSettingsState build() => LearningSettingsState.defaults();
}

void main() {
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
              chunkText: 'The crow was thirsty.',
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
      await tester.tap(find.byTooltip('放大老师头像'));
      await tester.pump();
      expect(find.byTooltip('缩小老师头像'), findsOneWidget);
      await tester.tap(find.byTooltip('缩小老师头像'));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'What does thirsty mean?');
      await tester.tap(find.byIcon(Icons.send));
      await pumpReply();
      await tester.tap(find.text('重试'));
      await pumpReply();
      expect(requests.last['context_excerpt'], 'The crow was thirsty.');
      expect(requests.last['session_id'], 'session1');
      expect(requests.last['history'], [
        {'role': 'assistant', 'content': 'Who is thirsty?'},
      ]);
      expect(find.text('What does thirsty mean?'), findsOneWidget);
      expect(audio, ['Who is thirsty?', 'Thirsty means you need a drink.']);
      await tester.pumpWidget(const SizedBox());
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
