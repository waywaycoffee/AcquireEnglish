import 'package:common_learn_english/features/learn_loop/data/learn_loop_client.dart';
import 'package:common_learn_english/features/ai_tutor/domain/photo_coach_line.dart';
import 'package:dio/dio.dart';
import 'package:common_learn_english/features/digital_human/data/companion_voice.dart';
import 'package:common_learn_english/features/ai_tutor/domain/photo_lesson.dart';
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
  }) async {
    expect(settings.selectedDigitalHuman.id, 'mia');
    return 'https://example.org/recording.mp3';
  }
}

class _Settings extends LearningSettingsNotifier {
  @override
  LearningSettingsState build() =>
      LearningSettingsState.defaults().copyWith(digitalHumanId: 'finley');
}

void main() {
  test('reject unrelated or partial cat matches', () {
    expect(
      PhotoLesson.mentions('Dad came home just as dinner was ready.', 'cat'),
      isFalse,
    );
    expect(PhotoLesson.mentions('We catch fish.', 'cat'), isFalse);
    expect(PhotoLesson.mentions('Two cats sleep.', 'cat'), isTrue);
  });
  test('photo scaffolding and closing leave no dangling question', () {
    final PhotoLesson plan = PhotoLesson('local', <String>[
      'cup',
    ], () => <PhotoCoachLine>[]);
    expect(plan.guide('I like it.', 1), endsWith('?'));
    expect(plan.guide('You like milk. Do you want more?', 3), 'You like milk.');
    expect(plan.scaffold(1), isNot(plan.scaffold(2)));
    expect(
      PhotoLesson('local', <String>['fire'], () => <PhotoCoachLine>[]).opening,
      contains('stay back'),
    );
  });

  testWidgets(
    'Mia starts without corpus, uses late examples and ends after three answers',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final heard = <String>[];
      final corpus = <PhotoCoachLine>[];
      final plan = PhotoLesson('/not-a-real-file', ['cup'], () => corpus);
      final requests = <dynamic>[];
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              requests.add(options.data);
              handler.resolve(
                Response<dynamic>(
                  requestOptions: options,
                  data: {
                    'reply': [
                      'What do you drink?',
                      'Do you like milk?',
                      'You drink milk.',
                    ][requests.length - 1],
                  },
                ),
              );
            },
          ),
        );
      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            readingTutorProvider.overrideWithValue(LearnLoopClient(dio: dio)),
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
            home: ReadingCompanionScreen(
              materialId: 'photo-test',
              chunkText: 'cup',
              conversation: true,
              photoLesson: plan,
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
      expect(heard.first, plan.opening);
      corpus.add(const PhotoCoachLine(word: 'cup', en: 'This is my cup.'));
      await submit('Yes.');
      expect(requests.first['context_excerpt'], contains('This is my cup.'));
      expect(requests.first['context_excerpt'], isNot(contains(plan.path)));
      await submit('I drink milk.');
      await submit('We likes milk.');
      await advance();
      expect(find.text('✓ 已自动收藏到错题本'), findsOneWidget);
      expect(find.text('正确表达'), findsOneWidget);
      await tester.tap(find.text('明白了，继续'));
      await advance();
      await advance();
      expect(find.text('看图聊 · 课堂小结'), findsOneWidget);
      expect(requests.length, 3);
    },
  );
}
