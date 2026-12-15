import 'package:common_learn_english/features/digital_human/data/coach_english_voices.dart';
import 'package:common_learn_english/features/digital_human/data/digital_human_catalog.dart';
import 'package:common_learn_english/features/digital_human/data/oral_coach_pipeline_client.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final mia = digitalHumanCatalog.firstWhere((p) => p.id == 'mia');
  test('Mia uses auditioned default or an explicit saved speaker', () {
    expect(coachPreviewVoice(mia, null), 'longanfengyue_v3.1');
    expect(coachPreviewVoice(mia, 'invalid'), 'longanfengyue_v3.1');
    expect(coachPreviewVoice(mia, 'longanfengyue_v3.1'), 'longanfengyue_v3.1');
  });
  for (final provider in ['edge', 'cache', 'qwen-audio', '']) {
    test('Mia checks provider $provider before playback', () async {
      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {'provider': provider, 'tts_url': '/audio.mp3'},
              ),
            );
          },
        ),
      );
      final hit = await OralCoachPipelineClient(dio: dio).synthesizeSpeech(
        rawBaseUrl: 'https://example.org',
        text: 'Hello',
        digitalHumanId: 'mia',
        ttsVoice: coachPreviewVoice(mia, null),
      );
      expect(hit != null, ['qwen-audio', 'cache'].contains(provider));
      dio.close(force: true);
    });
  }
}
