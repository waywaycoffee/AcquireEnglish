import 'dart:async';

import 'package:common_learn_english/constants/feature_flags.dart';
import 'package:common_learn_english/features/digital_human/data/oral_coach_pipeline_client.dart';
import 'package:common_learn_english/features/settings/presentation/settings_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('hold-to-talk stays the default', () {
    expect(digitalHumanFullDuplexEnabled, isFalse);
    for (final backend in ['本地 TTS', '视频陪练管线']) {
      final settings = LearningSettingsState.defaults().copyWith(
        oralCoachBackend: backend,
      );
      expect(settings.wantsDigitalHumanAvatar, isTrue);
    }
  });

  test('speech timeout also cancels a stalled connection', () async {
    final dio = Dio();
    late CancelToken token;
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (opts, handler) {
          token = opts.cancelToken!;
          token.whenCancel.then(handler.reject);
        },
      ),
    );
    await expectLater(
      OralCoachPipelineClient(dio: dio).synthesizeSpeechWithProvider(
        rawBaseUrl: 'https://example.org',
        text: 'Hello',
        digitalHumanId: 'mia',
        latencyBudget: const Duration(milliseconds: 80),
      ),
      throwsA(isA<TimeoutException>()),
    );
    expect(token.isCancelled, isTrue);
    dio.close(force: true);
  });
}
