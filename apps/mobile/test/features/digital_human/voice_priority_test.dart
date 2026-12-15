import 'dart:async';

import 'package:common_learn_english/constants/feature_flags.dart';
import 'package:common_learn_english/features/digital_human/data/livetalking_client.dart';
import 'package:common_learn_english/features/digital_human/data/oral_coach_pipeline_client.dart';
import 'package:common_learn_english/features/settings/presentation/settings_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('hold-to-talk stays the default', () {
    expect(digitalHumanFullDuplexEnabled, isFalse);
    for (final backend in ['LiveTalking', '本地 TTS', '视频陪练管线']) {
      final settings = LearningSettingsState.defaults().copyWith(
        oralCoachBackend: backend,
      );
      expect(settings.usesRealtimeLipSync, isFalse);
      expect(settings.wantsDigitalHumanAvatar, isTrue);
    }
  });

  for (final status in [502, 504]) {
    test(
      'failed $status probe does not select an offline WebRTC host',
      () async {
        final dio = Dio();
        final paths = <String>[];
        dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (opts, handler) {
              paths.add(opts.uri.path);
              handler.reject(
                DioException(
                  requestOptions: opts,
                  response: Response(requestOptions: opts, statusCode: status),
                ),
              );
            },
          ),
        );
        await expectLater(
          LiveTalkingClient.pickReachableBaseUrl(
            candidates: const [],
            dio: dio,
          ),
          throwsStateError,
        );
        expect(paths.single, endsWith('/index.html'));
        dio.close(force: true);
      },
    );
  }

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
