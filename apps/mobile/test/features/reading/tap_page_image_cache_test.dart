import 'package:common_learn_english/features/reading/data/tap_page_image_cache.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('page image cache key ignores the signed query', () {
    const String first =
        'https://oss.example/media/reading/tapbooks/raz/page.jpg?OSSAccessKeyId=a&Signature=b';
    const String refreshed =
        'https://oss.example/media/reading/tapbooks/raz/page.jpg?Expires=9&Signature=c';
    expect(
      TapPageImageCache.cacheKey(first),
      TapPageImageCache.cacheKey(refreshed),
    );
    expect(
      TapPageImageCache.cacheKey(first),
      isNot(
        TapPageImageCache.cacheKey(
          'https://oss.example/media/reading/tapbooks/raz/other.jpg?Signature=c',
        ),
      ),
    );
  });
}
