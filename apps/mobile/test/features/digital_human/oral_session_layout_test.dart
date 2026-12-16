import 'dart:async';
import 'dart:typed_data' show Int16List;

import 'package:common_learn_english/features/digital_human/data/companion_voice.dart';
import 'package:common_learn_english/features/digital_human/data/oral_coach_pipeline_client.dart';
import 'package:common_learn_english/features/digital_human/domain/free_chat_topic.dart';
import 'package:common_learn_english/features/digital_human/presentation/study_oral_coach_tab.dart';

import 'package:common_learn_english/features/digital_human/domain/coach_explain_style.dart';
import 'package:common_learn_english/features/digital_human/domain/learning_scenario.dart';
import 'package:common_learn_english/features/digital_human/presentation/coach_explain_style_provider.dart';
import 'package:common_learn_english/features/digital_human/presentation/oral_session_flow.dart';
import 'package:common_learn_english/features/digital_human/presentation/widgets/coach_avatar_stage.dart';
import 'package:common_learn_english/features/player/data/pronunciation_providers.dart';
import 'package:common_learn_english/features/settings/presentation/settings_provider.dart';
import 'package:common_learn_english/features/sync/data/acquire_api_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

// Keep the optional lesson list pending. A chosen free-chat topic must open
// directly, without the menu fetch or a physical microphone.
class _PendingLessons extends Fake implements AcquireApiClient {
  @override
  Future<List<LearningScenario>> fetchLearningTasks() =>
      Completer<List<LearningScenario>>().future;
}

class _OfflineMic extends Fake implements PronunciationMicrophone {
  final StreamController<Uint8List> input = StreamController<Uint8List>();
  @override
  Future<bool> requestPermission() async => true;
  @override
  Future<Stream<Uint8List>> start() async {
    final samples = Int16List(11200);
    for (int i = 0; i < 8000; i++) {
      samples[i] = i.isEven ? 4200 : -4200;
    }
    input.add(samples.buffer.asUint8List());
    return input.stream;
  }

  @override
  Future<void> stop() async {
    if (input.hasListener) unawaited(input.close());
  }

  @override
  Future<void> dispose() async {}
}

class _Coach extends Fake implements OralCoachPipelineClient {
  final List<String> events = [];
  final Completer<OralCoachTurnResult> answer =
      Completer<OralCoachTurnResult>();
  String? openingVoice;
  bool failSession = false;

  @override
  Future<OralCoachSession> createSession({
    required String rawBaseUrl,
    required OralCoachVideoContext context,
    Duration latencyBudget = const Duration(seconds: 20),
  }) async {
    events.add(context.scenarioTaskId);
    openingVoice = context.ttsVoice;
    if (failSession) throw StateError('not connected');
    return OralCoachSession(id: 'oral', baseUrl: rawBaseUrl);
  }

  @override
  Future<OralCoachDraftResult> createAudioDraft({
    required OralCoachSession session,
    required List<int> wav,
    Duration latencyBudget = const Duration(seconds: 15),
  }) async {
    events.add(String.fromCharCodes(wav.take(4)));
    return const OralCoachDraftResult(
      draftId: 'draft',
      transcript: 'I like pieces.',
      pronunciationOverall: 1,
      pronunciationNotes: '',
    );
  }

  @override
  Future<OralCoachTurnResult> confirmDraft({
    required OralCoachSession session,
    required String draftId,
    String? confirmedText,
    String? digitalHumanId,
    String? ttsVoice,
    String? replyLanguage,
    bool textOnly = false,
    Duration latencyBudget = const Duration(minutes: 3),
  }) async {
    events.add('$confirmedText/$replyLanguage/$textOnly');
    expect(ttsVoice, openingVoice);
    return answer.future;
  }
}

class _Voice extends Fake implements CompanionVoice {
  final List<String> spoken = [];
  @override
  Future<String> resolve(
    LearningSettingsState settings,
    String text, {
    String? selected,
  }) async {
    spoken.add(text);
    return Completer<String>().future;
  }
}

class _Settings extends LearningSettingsNotifier {
  @override
  LearningSettingsState build() => LearningSettingsState.defaults().copyWith(
    oralCoachPipelineUrl: 'https://example.org',
  );
}

class _Explain extends CoachExplainStyleNotifier {
  @override
  CoachExplainStyle build() => CoachExplainStyle.enTeacher;
}

void main() {
  for (final bool offline in [false, true]) {
    testWidgets(
      'default free chat opens immediately and confirms real microphone data, offline=$offline',
      (tester) async {
        final coach = _Coach()..failSession = offline;
        final voice = _Voice();
        final food = FreeChatTopic.choices.firstWhere(
          (topic) => topic.id == 'food',
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              learningSettingsProvider.overrideWith(_Settings.new),
              acquireApiClientProvider.overrideWithValue(_PendingLessons()),
              pronunciationMicrophoneFactoryProvider.overrideWithValue(
                _OfflineMic.new,
              ),
              coachExplainStyleProvider.overrideWith(_Explain.new),
              oralConversationClientProvider.overrideWithValue(coach),
              companionVoiceProvider.overrideWithValue(voice),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: StudyOralCoachTab(
                  topicSummary: 'Food',
                  articleExcerpt: '',
                  standalone: true,
                  initialScenarioId: 'freechat',
                  initialFreeChatTopic: food,
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump();
        expect(voice.spoken, [food.question]);
        expect(coach.events, ['freechat']);
        if (!offline) {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = const Size(390, 844);
          addTearDown(tester.view.reset);
          await tester.pump();
          final stage = find.byType(CoachAvatarStage);
          expect(tester.widget<CoachAvatarStage>(stage).immersive, isTrue);
          final full = tester.getSize(stage);
          expect(full.width, 390);
          expect(full.height, greaterThan(470));
          expect(find.text('对话记录'), findsNothing);
          await tester.tap(find.byTooltip('展开对话记录'));
          await tester.pump();
          expect(find.text('对话记录'), findsOneWidget);
          expect(tester.getSize(stage).height, lessThan(full.height));
          expect(find.text('按住说话').hitTestable(), findsOneWidget);
          await tester.tap(find.byTooltip('放大老师'));
          await tester.pump();
          expect(tester.getSize(stage), full);
          expect(coach.events, ['freechat']);
          expect(voice.spoken, [food.question]);
        }
        await tester.tap(find.byKey(const ValueKey('oral-confirm-all')));
        await tester.pump();
        final gesture = await tester.startGesture(
          tester.getCenter(find.text('按住说话')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        await gesture.up();
        await tester.pump();
        // StreamSubscription.cancel() can return a root-zone future.
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        if (offline) {
          expect(coach.events, ['freechat', 'freechat']);
          expect(voice.spoken, [food.question]);
          expect(find.text('语音消息（暂无转写）'), findsNothing);
          expect(find.textContaining('暂时无法转写'), findsOneWidget);
        } else {
          expect(coach.events, ['freechat', 'RIFF']);
          expect(find.byType(OralTranscriptDialog), findsOneWidget);
          await tester.enterText(find.byType(TextField), 'I like pizza.');
          await tester.pump();
          await tester.tap(find.text('发送'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
          expect(coach.events.last, 'I like pizza./en/true');
          expect(
            find.textContaining('I like pizza.', findRichText: true),
            findsOneWidget,
          );
          coach.answer.complete(
            OralCoachTurnResult.fromJson({
              'transcript': 'I like pizza.',
              'coach_text': 'Which pizza toppings do you like? Who makes it?',
            }, 'https://example.org'),
          );
          await tester.pump();
          await tester.pump();
          expect(voice.spoken.last, 'Which pizza toppings do you like?');
          expect(find.text('按住说话'), findsOneWidget);
        }
        await tester.pumpWidget(const SizedBox.shrink());
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final guided in [false, true]) {
    testWidgets(
      'oral coach keeps teacher, transcript control and mic accessible, guided=$guided',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 568);
        addTearDown(tester.view.reset);
        const tts = MethodChannel('flutter_tts');
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          tts,
          (_) async => 1,
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            tts,
            null,
          ),
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              oralConversationClientProvider.overrideWithValue(_Coach()),
              companionVoiceProvider.overrideWithValue(_Voice()),
              learningSettingsProvider.overrideWith(_Settings.new),
              acquireApiClientProvider.overrideWithValue(_PendingLessons()),
              pronunciationMicrophoneFactoryProvider.overrideWithValue(
                _OfflineMic.new,
              ),
              coachExplainStyleProvider.overrideWith(_Explain.new),
            ],
            child: MaterialApp(
              theme: guided ? ThemeData.dark() : ThemeData.light(),
              home: OralSessionChatPage(
                request: OralSessionRequest(
                  title: 'A meeting with my English language teacher',
                  scenarioId: guided ? 'video_line' : 'freechat',
                  material: guided
                      ? 'A puppy is running up the hill. Can you see her?'
                      : '',
                  guidedLesson: guided,
                ),
                onFinished: (_) {},
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.byType(CoachAvatarStage), findsOneWidget);
        expect(find.text('按住说话').hitTestable(), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('oral-confirm-all')));
        await tester.pump();
        expect(find.byTooltip('已逐句确认，点此恢复自动判断'), findsOneWidget);
        tester.view.physicalSize = const Size(740, 370);
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.text('按住说话').hitTestable(), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
