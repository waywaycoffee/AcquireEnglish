import 'package:common_learn_english/features/digital_human/data/oral_coach_pipeline_client.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('camera sends only object hints, then explicitly clears them', () async {
    final List<RequestOptions> requests = <RequestOptions>[];
    final Dio dio = Dio();
    addTearDown(dio.close);
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (RequestOptions options, RequestInterceptorHandler handler) {
          requests.add(options);
          handler.resolve(
            Response<void>(requestOptions: options, statusCode: 200),
          );
        },
      ),
    );
    const OralCoachSession session = OralCoachSession(
      id: 'abc',
      baseUrl: 'https://example.invalid/coach',
    );
    final OralCoachPipelineClient client = OralCoachPipelineClient(dio: dio);
    for (final String text in <String>['book', '']) {
      await client.updateLiveScene(session: session, description: text);
      expect(requests.last.method, 'PATCH');
      expect(requests.last.path, endsWith('/sessions/abc/context'));
      expect(requests.last.data, <String, String>{'scene_description': text});
    }
    expect(requests, hasLength(2));
  });
}
