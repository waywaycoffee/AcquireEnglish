import 'package:common_learn_english/features/digital_human/data/coach_english_voices.dart';
import 'package:common_learn_english/features/digital_human/data/digital_human_catalog.dart';
import 'package:common_learn_english/features/digital_human/data/companion_voice.dart';
import 'package:common_learn_english/features/digital_human/data/oral_coach_pipeline_client.dart';
import 'package:common_learn_english/features/settings/presentation/settings_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final settings = LearningSettingsState.defaults().copyWith(
    digitalHumanId: 'mia',
  );
  late Dio dio;
  late CompanionVoice voice;
  String? saved;
  final calls = <Map<String, dynamic>>[];
  late String provider;
  final metadata = <String, String>{};
  setUp(() {
    calls.clear();
    metadata.clear();
    saved = null;
    provider = 'qwen-audio';
    dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (o, h) {
          calls.add(o.data as Map<String, dynamic>);
          if (provider == 'offline') {
            h.reject(
              DioException(
                requestOptions: o,
                type: DioExceptionType.connectionTimeout,
              ),
            );
            return;
          }
          h.resolve(
            Response(
              requestOptions: o,
              statusCode: 200,
              data: {
                'tts_url': '/clip-${calls.length}.mp3',
                'provider': provider,
                ...metadata,
              },
            ),
          );
        },
      ),
    );
    voice = CompanionVoice(
      client: OralCoachPipelineClient(dio: dio),
      preference: (p) async => saved,
    );
  });
  tearDown(() => dio.close(force: true));
  test('Mia timing follows the exact verified clip, even on replay', () async {
    metadata['rms_20ms'] = 'AAH/Ag==';
    final String url = await voice.resolve(settings, 'Say hello.');
    expect(calls.single['include_envelope'], true);
    expect(voice.envelopeFor(url), <int>[0, 1, 255, 2]);
    expect(await voice.resolve(settings, 'Say hello.'), url);
    expect(calls, hasLength(1));
    expect(voice.envelopeFor('$url-other'), isNull);

    metadata['rms_20ms'] = '?invalid?';
    final String another = await voice.resolve(settings, 'Another line.');
    expect(voice.envelopeFor(another), isNull);
    expect(voice.envelopeFor(url), <int>[0, 1, 255, 2]);
    await voice.resolve(settings.copyWith(digitalHumanId: 'finley'), 'Hi');
    expect(calls.last.containsKey('include_envelope'), isFalse);
  });

  test('substitute audio cannot set lip timing', () async {
    metadata['rms_20ms'] = 'AAH/Ag==';
    metadata['digital_human_id'] = 'finley';
    await expectLater(voice.resolve(settings, 'Try'), throwsStateError);
    expect(
      voice.envelopeFor(
        '${OralCoachPipelineClient.normalizeBaseUrl(settings.oralCoachPipelineUrl)}/clip-1.mp3',
      ),
      isNull,
    );
  });

  test(
    'same Mia speaker across languages; in-flight prefetch is shared',
    () async {
      final replies = await Future.wait([
        voice.resolve(settings, 'Hello'),
        voice.resolve(settings, 'Hello'),
      ]);
      expect(replies.first, replies.last);
      await voice.resolve(settings, '你好，Hello');
      expect(calls.length, 2);
      for (final call in calls) {
        expect(call['tts_voice'], 'longanfengyue_v3.1');
        expect(call['language'], 'zh');
        expect(call['digital_human_id'], 'mia');
      }
    },
  );
  test('teacher and speaker both partition cached lines', () async {
    await voice.resolve(settings, 'Hello');
    saved = 'longanlingxi';
    await voice.resolve(settings, 'Hello');
    expect(calls.last['tts_voice'], saved);
    await voice.resolve(settings.copyWith(digitalHumanId: 'luna'), 'Hello');
    expect(calls.length, 3);
  });
  for (final failure in ['offline', 'edge', 'mock', '']) {
    test('reject $failure and allow retry without alternate speech', () async {
      provider = failure;
      await expectLater(voice.resolve(settings, 'Hi'), throwsA(anything));
      expect(calls.length, 1);
      provider = 'cache';
      await voice.resolve(settings, 'Hi');
      expect(calls.length, 2);
      expect(calls.first['tts_voice'], calls.last['tts_voice']);
    });
  }

  test(
    'all teachers use their auditioned voice and reject substitute providers',
    () async {
      expect(digitalHumanCatalog, hasLength(16));
      for (final teacher in digitalHumanCatalog) {
        final current = settings.copyWith(digitalHumanId: teacher.id);
        final expected = coachPreviewVoice(teacher, null);
        expect(
          coachVoices.any((v) => v.id == expected),
          isTrue,
          reason: teacher.id,
        );
        for (final bad in ['offline', 'edge', 'device', 'mock', '']) {
          provider = bad;
          await expectLater(
            voice.resolve(current, 'Hello'),
            throwsA(anything),
            reason: teacher.id,
          );
          expect(calls.last['digital_human_id'], teacher.id);
          expect(calls.last['tts_voice'], expected);
        }
        provider = 'qwen-audio';
        final url = await voice.resolve(current, 'Hello');
        expect(calls.last['tts_voice'], expected);
        expect(await voice.resolve(current, 'Hello'), url);
      }
    },
  );

  test(
    'Finley never consumes stale teacher or voice replies on retry',
    () async {
      final current = settings.copyWith(digitalHumanId: 'finley');
      provider = 'cache';
      metadata['digital_human_id'] = 'mia';
      await expectLater(voice.resolve(current, 'Hi'), throwsA(anything));
      metadata['digital_human_id'] = 'finley';
      metadata['tts_voice'] = 'longshu_v3.1';
      await expectLater(voice.resolve(current, 'Hi'), throwsA(anything));
      metadata['tts_voice'] = 'longjielidou_v3.6';
      expect(await voice.resolve(current, 'Hi'), endsWith('/clip-3.mp3'));
      expect(calls.last['language'], 'zh');
      expect(calls.last['tts_voice'], 'longjielidou_v3.6');
    },
  );

  test(
    'unconfigured requests also use Finley’s explicit child speaker',
    () async {
      await OralCoachPipelineClient(dio: dio).synthesizeSpeech(
        rawBaseUrl: 'https://example.org',
        text: 'Hello',
        digitalHumanId: 'finley',
      );
      expect(calls.single['tts_voice'], 'longjielidou_v3.6');
    },
  );
}
