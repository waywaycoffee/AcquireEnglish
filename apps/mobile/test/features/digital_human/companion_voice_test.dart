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
  setUp(() {
    calls.clear();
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
}
