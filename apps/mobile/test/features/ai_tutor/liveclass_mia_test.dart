import 'dart:async';
import 'dart:typed_data';

import 'package:common_learn_english/features/ai_tutor/presentation/ai_tutor_liveclass_screen.dart';
import 'package:common_learn_english/features/digital_human/data/companion_voice.dart';
import 'package:common_learn_english/features/digital_human/domain/mia_speech.dart';
import 'package:common_learn_english/features/digital_human/presentation/widgets/mia_face.dart';
import 'package:common_learn_english/features/settings/presentation/settings_provider.dart';
import 'package:common_learn_english/features/shared/data/word_pronunciation_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Settings extends LearningSettingsNotifier {
  @override
  LearningSettingsState build() =>
      LearningSettingsState.defaults().copyWith(digitalHumanId: 'mia');
}

class _Voice extends CompanionVoice {
  int envelopes = 0;
  @override
  Future<String> resolve(
    LearningSettingsState settings,
    String text, {
    String? selected,
  }) async => 'https://example.org/teacher.mp3';

  @override
  Uint8List envelopeFor(String url) {
    envelopes++;
    return Uint8List(100)..fillRange(50, 100, 180);
  }
}

class _Player extends WordPronunciationService {
  late ValueChanged<Duration> position;
  Completer<void>? pending;

  @override
  Future<void> playRecordingOnly(
    String text, {
    required String recordedUrl,
    double rate = 1,
    ValueChanged<Duration>? onAudioDuration,
    ValueChanged<Duration>? onAudioPosition,
  }) {
    onAudioDuration!(const Duration(seconds: 4));
    position = onAudioPosition!;
    pending = Completer<void>();
    return pending!.future;
  }

  @override
  Future<void> stop() async {
    pending?.complete();
    pending = null;
  }
}

void main() {
  for (final Size size in const <Size>[Size(375, 812), Size(1080, 760)]) {
    testWidgets(
      'Mia has room for gestures and follows active classroom audio at $size',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.reset);
        final _Voice voice = _Voice();
        final _Player player = _Player();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              learningSettingsProvider.overrideWith(_Settings.new),
              companionVoiceProvider.overrideWithValue(voice),
              wordPronunciationServiceProvider.overrideWithValue(player),
            ],
            child: const MaterialApp(home: AiTutorLiveclassScreen()),
          ),
        );
        await tester.pump();
        final Finder teacher = find.byType(MiaFace);
        final Rect stage = tester.getRect(teacher);
        expect(stage.width, greaterThan(150));
        expect(stage.height, closeTo(stage.width, .1));
        expect(stage.overlaps(tester.getRect(find.text('点播放听老师讲'))), isFalse);
        final MiaSpeech speech = tester.widget<MiaFace>(teacher).speech;
        Future<void> toggle(IconData icon) async {
          await tester.tap(find.byIcon(icon));
          await tester.pump();
          await tester.pump();
        }

        await toggle(Icons.play_arrow_rounded);
        expect(voice.envelopes, 1);
        expect(speech.started, isFalse);
        final ValueChanged<Duration> previous = player.position;
        previous(const Duration(milliseconds: 100));
        expect(speech.active, isTrue);
        expect(speech.articulating, isFalse);
        previous(const Duration(seconds: 3));
        expect(speech.articulating, isTrue);
        await tester.pump();
        expect(find.text('老师正在讲'), findsOneWidget);
        await toggle(Icons.pause_rounded);
        expect(speech.started, isFalse);
        await toggle(Icons.play_arrow_rounded);
        previous(const Duration(seconds: 1));
        expect(speech.started, isFalse);
        player.position(const Duration(seconds: 1));
        expect(speech.active, isTrue);
        await tester.pumpWidget(const SizedBox.shrink());
        player.position(const Duration(seconds: 2));
        expect(speech.started, isFalse);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
