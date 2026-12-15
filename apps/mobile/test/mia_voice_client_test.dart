import 'package:common_learn_english/features/reading/data/reading_companion_client.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'reading voice uses its own authenticated endpoint and M4A field',
    () async {
      final dio = Dio();
      late RequestOptions sent;
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            sent = options;
            handler.resolve(
              Response(requestOptions: options, data: {'text': 'My puppy.'}),
            );
          },
        ),
      );
      final client = ReadingCompanionClient(dio: dio, authToken: 'test-user');
      final result = await client.transcribe(bytes: [1, 2, 3]);
      expect(sent.uri.path, endsWith('/api/learn-loop/tutor/reading-asr'));
      expect(sent.headers['Authorization'], 'Bearer test-user');
      final part = (sent.data as FormData).files.single;
      expect(part.key, 'audio');
      expect(part.value.filename, 'answer.m4a');
      expect(result['text'], 'My puppy.');
    },
  );
}
