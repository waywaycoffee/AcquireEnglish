import 'package:common_learn_english/features/reading/data/reading_tts.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

DioException _status(int code, {Object? data}) {
  final RequestOptions options = RequestOptions(path: '/api/reading/speech');
  return DioException(
    requestOptions: options,
    response: Response<dynamic>(
      requestOptions: options,
      statusCode: code,
      data: data,
    ),
    type: DioExceptionType.badResponse,
  );
}

void main() {
  test('only a real 401 asks the reader to log in', () {
    expect(
      readingSpeechFailureMessage(_status(401)),
      '请先登录后再使用朗读',
    );
    expect(
      readingSpeechFailureMessage(
        _status(502, data: <String, String>{
          'detail': '阿里云配音失败：401 Unauthorized',
        }),
      ),
      '朗读暂不可用，请稍后重试',
    );
    expect(
      readingSpeechFailureMessage(_status(403)),
      '朗读暂不可用，请稍后重试',
    );
  });
}
