import 'package:common_learn_english/features/reading/data/reading_continuous_tts.dart';
import 'package:common_learn_english/features/sync/data/acquire_api_client.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final String hash = 'a' * 40;
  final Map<String, dynamic> index = {'6899ee404683a14e8c2a0314': hash};
  test('matches combined dialogue without skipping the following line', () {
    const String page = '“One.” “Two.” “Three.” Four.';
    final Map<String, String> urls = {};
    final units = alignPublishedNarration(
      page,
      splitReadingSpeakUnits(page),
      index,
      'longze_v3.1',
      (String path) => path,
      urls,
    );
    expect(units.length, 2);
    expect(units.first.wordCount, 3);
    expect(units.last.firstWordIndex, 3);
    expect(urls.values.single, '/media/reading/tts/longze_v3-1/$hash.mp3');
  });
  test('same start with changed words must not play another recording', () {
    const String page = 'One. Two. Four.';
    final Map<String, String> urls = {};
    alignPublishedNarration(
      page,
      splitReadingSpeakUnits(page),
      index,
      'longanfengyue',
      (String path) => path,
      urls,
    );
    expect(urls, isEmpty);
  });
  test('only known signed OSS reading clips use the stable media route', () {
    final client = AcquireApiClient(
      Dio(BaseOptions(baseUrl: 'https://example.com')),
    );
    final String path = '/media/reading/tts/longanfengyue/$hash.mp3';
    final String stale =
        'https://acquireenglish.oss-cn-guangzhou.aliyuncs.com$path?x-oss-signature=expired';
    expect(client.absoluteReadingMediaUrl(stale), 'https://example.com$path');
    final String other = stale.replaceFirst('acquireenglish.', 'other.');
    expect(client.absoluteReadingMediaUrl(other), other);
  });
}
