import 'package:common_learn_english/features/reading/domain/tap_picture_book.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('TapPictureBookMedia parses enriched API shape', () {
    final TapPictureBookMedia book = TapPictureBookMedia.fromJson(
      <String, dynamic>{
        'book_id': 'tap-demo',
        'title': 'Demo',
        'level': 'A1',
        'cover_url': 'https://example/cover.jpg',
        'pages': <Map<String, dynamic>>[
          <String, dynamic>{
            'index': 1,
            'image_url': 'https://example/p1.jpg',
            'enText': 'Hello',
            'zhText': '你好',
            'words': <Map<String, dynamic>>[
              <String, dynamic>{
                'text': 'Hello',
                'meaningZh': '你好',
                'audio_url': 'https://example/a.mp3',
                'box': <String, dynamic>{
                  'x': 0.1,
                  'y': 0.2,
                  'w': 0.05,
                  'h': 0.04,
                },
              },
            ],
          },
        ],
      },
    );
    expect(book.bookId, 'tap-demo');
    expect(book.pages.single.words.single.audioUrl, contains('example'));
  });

  test('TapHotspotGeometry expands small boxes to min touch target', () {
    const TapWordBox box = TapWordBox(x: 0.4, y: 0.4, w: 0.01, h: 0.01);
    final RectLike rect = TapHotspotGeometry.targetRect(
      box: box,
      frameWidth: 400,
      frameHeight: 600,
    );
    expect(rect.width, greaterThanOrEqualTo(TapHotspotGeometry.minTouchTarget));
    expect(rect.height, greaterThanOrEqualTo(TapHotspotGeometry.minTouchTarget));
  });
}