import 'dart:io';
import 'dart:typed_data';

import 'package:common_learn_english/features/digital_human/data/oral_coach_pipeline_client.dart';
import 'package:dio/dio.dart';

import 'package:common_learn_english/features/digital_human/presentation/study_oral_coach_tab.dart';
import 'package:common_learn_english/features/player/domain/pronunciation_assessment.dart';
import 'package:common_learn_english/features/reading/domain/reading_voice.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'draft upload waits for the edited transcript before a text-only turn',
    () async {
      final dir = await Directory.systemTemp.createTemp('coach-review-');
      addTearDown(() => dir.delete(recursive: true));
      final wav = File('${dir.path}/test.wav');
      await wav.writeAsBytes(
        Pcm16MonoAudio(bytes: Uint8List(3200), sampleRate: 16000).toWav(),
      );
      final dio = Dio();
      addTearDown(() => dio.close(force: true));
      final requests = <RequestOptions>[];
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (opts, handler) {
            requests.add(opts);
            handler.resolve(
              Response<dynamic>(
                requestOptions: opts,
                data: opts.path.endsWith('/draft')
                    ? {'draft_id': 'once', 'transcript': 'I live it.'}
                    : {
                        'transcript': 'I lift it.',
                        'coach_text': 'What else can you lift?',
                      },
              ),
            );
          },
        ),
      );
      final client = OralCoachPipelineClient(dio: dio);
      const session = OralCoachSession(
        id: 'x',
        baseUrl: 'https://example.invalid/coach',
      );
      final draft = await client.createDraft(
        session: session,
        audioPath: wav.path,
      );
      expect(requests.single.uri.path, '/coach/api/sessions/x/draft');
      expect(draft.transcript, 'I live it.');
      final turn = await client.confirmDraft(
        session: session,
        draftId: draft.draftId,
        confirmedText: 'I lift it.',
        textOnly: true,
        digitalHumanId: 'mia',
        replyLanguage: 'en',
      );
      expect(requests.length, 2);
      expect(requests.last.uri.path, '/coach/api/sessions/x/confirm');
      expect(requests.last.data, {
        'draft_id': 'once',
        'confirmed_text': 'I lift it.',
        'text_only': true,
        'digital_human_id': 'mia',
        'reply_language': 'en',
      });
      expect(turn.coachText, 'What else can you lift?');
    },
  );

  String? review(
    String text, {
    String coach = '',
    bool bilingual = false,
    bool repeat = false,
    bool always = false,
    VoiceQuality quality = VoiceQuality.clear,
  }) => oralVoiceReview(
    transcript: text,
    lastTeacher: coach,
    allowChinese: bilingual,
    alwaysConfirm: always,
    quality: quality,
    repeating: repeat,
  );

  test(
    'oral conversation confirms suspicious input but keeps normal speech quick',
    () {
      expect(review('I like the bus.'), isNull);
      expect(review('Yes'), isNull);
      expect(review('Yes', always: true), isNotNull);
      expect(
        review('My puppy is brown', quality: VoiceQuality.crowded),
        isNotNull,
      );
      expect(review('because'), isNotNull);
      expect(review('嗯'), isNotNull);
      expect(review('一个白色的杯子'), isNotNull);
      expect(review('请用中文讲这句话'), isNull);
      expect(review('一个白色的杯子', bilingual: true), isNull);
      expect(review('这个 dog 是我家的', bilingual: true), isNull);
      expect(review('这个 dog 是我家的', bilingual: true, always: true), isNotNull);
      expect(
        review('我昨天去了公园', bilingual: true, quality: VoiceQuality.weak),
        isNotNull,
      );
    },
  );

  test('a bilingual turn keeps the audio and background checks', () {
    expect(review('', bilingual: true), isNotNull);
    expect(review('嗯', bilingual: true), isNotNull);
    expect(review('这个 dog 是我家的，点赞关注', bilingual: true), isNotNull);
    expect(
      review('请用中文讲这句话', quality: VoiceQuality.crowded),
      isNotNull,
    );
    expect(review('请用中文讲这句话', always: true), isNotNull);
    expect(review('这个 dog 是我家的 because', bilingual: true), isNotNull);
  });

  test('coach echo is reviewed in either language outside shadow practice', () {
    const line = 'Can you tell me about your puppy?';
    const cn = '你能讲讲你的小狗吗？';
    expect(review(line.toLowerCase(), coach: line), isNotNull);
    expect(review(line, coach: line, repeat: true), isNull);
    expect(review(cn, coach: cn, bilingual: true), isNotNull);
    expect(review(cn, coach: cn, bilingual: true, repeat: true), isNull);
  });

  test('80 ms peaks preserve quiet windows and detect sustained noise', () {
    VoiceQuality measure(List<int> peaks) {
      const samples = Pcm16MonoAudio.expectedSampleRate * 80 ~/ 1000;
      final bytes = ByteData(peaks.length * samples * 2);
      for (int i = 0; i < peaks.length; i++) {
        bytes.setInt16(i * samples * 2, peaks[i], Endian.little);
      }
      return oralRecordingQuality(
        Pcm16MonoAudio(
          bytes: bytes.buffer.asUint8List(),
          sampleRate: Pcm16MonoAudio.expectedSampleRate,
        ),
      );
    }

    expect(measure(List.filled(16, 0)), VoiceQuality.quiet);
    expect(measure(List.filled(16, 140)), VoiceQuality.weak);
    expect(measure(List.filled(16, -3600)), VoiceQuality.crowded);
    expect(
      measure([0, 0, 0, 0, ...List.filled(12, -4000)]),
      VoiceQuality.clear,
    );
  });

  for (final dark in [false, true]) {
    testWidgets('narrow dialog edits before explicit send, dark=$dark', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 540);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      String? sent;
      await tester.pumpWidget(
        MaterialApp(
          theme: dark ? ThemeData.dark() : ThemeData.light(),
          home: Scaffold(
            body: Builder(
              builder: (context) {
                return TextButton(
                  onPressed: () async {
                    sent = await showDialog<String>(
                      context: context,
                      barrierDismissible: false,
                      builder: (_) => const OralTranscriptDialog(
                        transcript: 'I can live it.',
                        reason: '背景声较强，请确认内容',
                      ),
                    );
                  },
                  child: const Text('Review'),
                );
              },
            ),
          ),
        ),
      );
      await tester.tap(find.text('Review'));
      await tester.pumpAndSettle();
      expect(find.text('I can live it.'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '  ');
      await tester.pump();
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      await tester.enterText(find.byType(TextField), 'I can lift it.');
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('I can lift it.'), findsOneWidget);
      expect(sent, isNull);
      await tester.tap(find.text('发送'));
      await tester.pumpAndSettle();
      expect(sent, 'I can lift it.');
      await tester.tap(find.text('Review'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('重说'));
      await tester.pumpAndSettle();
      expect(sent, isEmpty);
      expect(tester.takeException(), isNull);
    });
  }
}
