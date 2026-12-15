import 'dart:async';

import 'package:common_learn_english/features/digital_human/data/companion_voice.dart';
import 'package:common_learn_english/features/learning_modules/module_screen.dart';
import 'package:common_learn_english/features/settings/presentation/settings_provider.dart';
import 'package:common_learn_english/features/shared/data/word_pronunciation_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/misc.dart' show Override;

class _Settings extends LearningSettingsNotifier {
  @override
  LearningSettingsState build() =>
      LearningSettingsState.defaults().copyWith(digitalHumanId: 'finley');
}

class _Teacher extends CompanionVoice {
  final List<(String, String)> requests = <(String, String)>[];
  Completer<String>? pending;
  bool offline = false;

  @override
  Future<String> resolve(
    LearningSettingsState settings,
    String text, {
    String? selected,
  }) async {
    final String teacher = settings.selectedDigitalHuman.id;
    requests.add((teacher, text));
    if (offline) throw StateError('unavailable');
    if (pending != null) return pending!.future;
    return 'https://example.org/$teacher/${requests.length}.mp3';
  }
}

class _Player extends WordPronunciationService {
  _Player(List<String> unexpected)
    : super(speakOverride: (String text) async => unexpected.add(text));

  bool failPlayback = false;
  final List<String> played = <String>[];

  @override
  Future<void> playRecordingOnly(
    String text, {
    required String recordedUrl,
    double rate = 1.0,
    void Function(Duration)? onAudioDuration,
    void Function(Duration)? onAudioPosition,
  }) async {
    played.add(recordedUrl);
    if (failPlayback) throw StateError('broken audio');
  }
}

void main() {
  late _Teacher teacher;
  late _Player player;
  late List<String> fallback;
  setUp(() {
    teacher = _Teacher();
    fallback = <String>[];
    player = _Player(fallback);
  });

  Future<void> open(WidgetTester tester, String kind) async {
    await tester.binding.setSurfaceSize(const Size(1280, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          learningSettingsProvider.overrideWith(_Settings.new),
          companionVoiceProvider.overrideWithValue(teacher),
          wordPronunciationServiceProvider.overrideWithValue(player),
        ],
        child: MaterialApp(home: ModuleScreen(kind: kind)),
      ),
    );
    await tester.pump();
  }

  Future<void> press(WidgetTester tester, String label) async {
    final Finder button = find.text(label);
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pump();
  }

  testWidgets('listening uses the chosen teacher for the whole passage', (
    WidgetTester tester,
  ) async {
    await open(tester, 'listening');
    await press(tester, '播放全文 / 停止');
    final List<String> lines = moduleLessons['listening']!.first.lines;
    expect(teacher.requests, <(String, String)>[
      for (final String line in lines) ('finley', line),
    ]);
    expect(player.played, <String>[
      for (int i = 1; i <= lines.length; i++)
        'https://example.org/finley/$i.mp3',
    ]);
    expect(fallback, isEmpty);
  });

  testWidgets(
    'dialogue can retry a failed request or clip without another voice',
    (WidgetTester tester) async {
      await open(tester, 'dialogue');
      final Finder error = find.textContaining('所选老师的语音暂时无法播放');
      teacher.offline = true;
      await press(tester, '听示范');
      expect(error, findsOneWidget);
      expect(player.played, isEmpty);
      teacher.offline = false;
      player.failPlayback = true;
      await press(tester, '听示范');
      expect(error, findsOneWidget);
      player.failPlayback = false;
      await press(tester, '听示范');
      expect(error, findsNothing);
      expect(
        teacher.requests,
        List<(String, String)>.filled(3, ('finley', 'What would you like?')),
      );
      expect(player.played.last, 'https://example.org/finley/3.mp3');
      expect(fallback, isEmpty);
    },
  );

  testWidgets('stopped requests cannot play over the next line', (
    WidgetTester tester,
  ) async {
    await open(tester, 'dialogue');
    final Completer<String> first = Completer<String>();
    teacher.pending = first;
    await press(tester, '听示范');
    await press(tester, '下一句');
    teacher.pending = null;
    await press(tester, '听示范');
    first.complete('https://example.org/old.mp3');
    await tester.pump();
    expect(player.played, <String>['https://example.org/finley/2.mp3']);
    expect(fallback, isEmpty);
  });
}
