import 'dart:async';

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

// Hold startup on the first request. Layout should not need the server, a
// physical microphone, entitlement checks or a running conversation.
class _PendingLessons extends Fake implements AcquireApiClient {
  @override
  Future<List<LearningScenario>> fetchLearningTasks() =>
      Completer<List<LearningScenario>>().future;
}

class _OfflineMic extends Fake implements PronunciationMicrophone {
  @override
  Future<void> stop() async {}
  @override
  Future<void> dispose() async {}
}

class _Settings extends LearningSettingsNotifier {
  @override
  LearningSettingsState build() => LearningSettingsState.defaults().copyWith(
    oralCoachBackend: '视频陪练管线',
    oralCoachPipelineUrl: 'https://example.org',
  );
}

class _Explain extends CoachExplainStyleNotifier {
  @override
  CoachExplainStyle build() => CoachExplainStyle.enTeacher;
}

void main() {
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
