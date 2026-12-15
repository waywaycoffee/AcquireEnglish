import 'package:common_learn_english/features/reading/domain/tap_picture_book.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'correct confused f/t in verb position across captions, taps and lesson',
    () {
      const line = 'This dog is light. I can litt it.';
      final tokens = line
          .split(' ')
          .map((word) => {'text': word, 'duration': .3, 'start': 1.5})
          .toList();
      final page = TapPicturePage.fromJson({
        'enText': line,
        'words': tokens,
        'wordTimings': tokens,
      });
      expect(page.enText, 'This dog is light. I can lift it.');
      expect(page.words[6].text, 'lift');
      expect(TapKaraokeClock.captionTokens(page)[6], 'lift');
      expect(page.wordTimings[6].start, 1.5);
      expect(correctTapOcr('Dr. Litt is little.'), 'Dr. Litt is little.');
      expect(correctTapOcr('I cannot litt the bag.'), 'I cannot lift the bag.');
    },
  );
  test('TapPictureBookMedia parses enriched API shape with wordTimings', () {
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
            'enText': 'Hello world',
            'zhText': '你好世界',
            'english_audio_url': 'https://example/page-en.mp3',
            'wordTimings': <Map<String, dynamic>>[
              <String, dynamic>{'text': 'Hello', 'start': 0.0, 'duration': 0.4},
              <String, dynamic>{
                'text': 'world',
                'start': 0.45,
                'duration': 0.5,
              },
            ],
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
              <String, dynamic>{
                'text': 'world',
                'meaningZh': '世界',
                'audio_url': 'https://example/b.mp3',
                'box': <String, dynamic>{
                  'x': 0.2,
                  'y': 0.2,
                  'w': 0.06,
                  'h': 0.04,
                },
              },
            ],
          },
        ],
      },
    );
    expect(book.bookId, 'tap-demo');
    expect(book.pages.single.words.length, 2);
    expect(book.pages.single.words.first.audioUrl, contains('example'));
    expect(book.pages.single.wordTimings.length, 2);
    expect(book.pages.single.wordTimings.last.text, 'world');
    expect(book.pages.single.englishAudioUrl, contains('page-en'));
  });

  test('TapHotspotGeometry expands small boxes to min touch target', () {
    const TapWordBox box = TapWordBox(x: 0.4, y: 0.4, w: 0.01, h: 0.01);
    final RectLike rect = TapHotspotGeometry.targetRect(
      box: box,
      frameWidth: 400,
      frameHeight: 600,
    );
    expect(rect.width, greaterThanOrEqualTo(TapHotspotGeometry.minTouchTarget));
    expect(
      rect.height,
      greaterThanOrEqualTo(TapHotspotGeometry.minTouchTarget),
    );
  });

  test('TapHotspotGeometry wordAtPoint accepts near miss within slop', () {
    const TapPictureWord word = TapPictureWord(
      text: 'cat',
      meaningZh: '猫',
      audioUrl: '',
      box: TapWordBox(x: 0.5, y: 0.5, w: 0.02, h: 0.02),
    );
    final RectLike exact = TapHotspotGeometry.highlightRect(
      box: word.box,
      frameWidth: 400,
      frameHeight: 600,
    );
    final OffsetLike near = OffsetLike(
      exact.left + exact.width / 2 + 20,
      exact.top + exact.height / 2,
    );
    final TapPictureWord? hit = TapHotspotGeometry.wordAtPoint(
      words: const <TapPictureWord>[word],
      point: near,
      frameWidth: 400,
      frameHeight: 600,
    );
    expect(hit?.text, 'cat');
  });

  test('TapHotspotGeometry highlightRect keeps exact OCR size', () {
    const TapWordBox box = TapWordBox(x: 0.1, y: 0.2, w: 0.05, h: 0.04);
    final RectLike rect = TapHotspotGeometry.highlightRect(
      box: box,
      frameWidth: 1000,
      frameHeight: 600,
    );
    expect(rect.left, closeTo(100, 0.01));
    expect(rect.top, closeTo(120, 0.01));
    expect(rect.width, closeTo(50, 0.01));
    expect(rect.height, closeTo(24, 0.01));
  });

  test(
    'TapHotspotGeometry containRect letterboxes landscape into portrait',
    () {
      final RectLike content = TapHotspotGeometry.containRect(
        frameWidth: 300,
        frameHeight: 400,
        imageAspect: 3000 / 1941,
      );
      expect(content.left, 0);
      expect(content.width, 300);
      expect(content.height, lessThan(400));
      expect(content.top, greaterThan(0));
    },
  );

  test('TapKaraokeClock picks timing index by audio seconds', () {
    const List<TapWordTiming> timings = <TapWordTiming>[
      TapWordTiming(text: 'Good', start: 0.0, duration: 0.3),
      TapWordTiming(text: 'morning', start: 0.35, duration: 0.55),
    ];
    expect(TapKaraokeClock.timingIndexAt(timings, 0.1), 0);
    expect(TapKaraokeClock.timingIndexAt(timings, 0.4), 1);
    expect(TapKaraokeClock.timingIndexAt(timings, 2.0), -1);
  });

  test('TapKaraokeClock captionTokens prefer wordTimings', () {
    const TapPicturePage page = TapPicturePage(
      index: 1,
      imageUrl: '',
      enText: 'fallback text',
      zhText: '',
      words: <TapPictureWord>[
        TapPictureWord(
          text: 'OCR',
          meaningZh: '',
          audioUrl: '',
          box: TapWordBox(x: 0, y: 0, w: 0.1, h: 0.1),
        ),
      ],
      wordTimings: <TapWordTiming>[
        TapWordTiming(text: 'Hello', start: 0, duration: 0.2),
        TapWordTiming(text: 'there', start: 0.25, duration: 0.3),
      ],
    );
    expect(TapKaraokeClock.captionTokens(page), <String>['Hello', 'there']);
  });

  test('TapKaraokeClock proportionalIndex spreads by token weight', () {
    final List<String> tokens = <String>['a', 'bbbb', 'cc'];
    expect(
      TapKaraokeClock.proportionalIndex(
        tokens: tokens,
        position: Duration.zero,
        total: const Duration(seconds: 10),
      ),
      0,
    );
    expect(
      TapKaraokeClock.proportionalIndex(
        tokens: tokens,
        position: const Duration(seconds: 5),
        total: const Duration(seconds: 10),
      ),
      1,
    );
  });

  test('TapKaraokeClock maps timing index onto OCR words', () {
    const TapPicturePage page = TapPicturePage(
      index: 1,
      imageUrl: '',
      enText: 'Hello world',
      zhText: '',
      words: <TapPictureWord>[
        TapPictureWord(
          text: 'Hello',
          meaningZh: '你好',
          audioUrl: '',
          box: TapWordBox(x: 0, y: 0, w: 0.1, h: 0.1),
        ),
        TapPictureWord(
          text: 'world!',
          meaningZh: '世界',
          audioUrl: '',
          box: TapWordBox(x: 0.2, y: 0, w: 0.1, h: 0.1),
        ),
      ],
      wordTimings: <TapWordTiming>[
        TapWordTiming(text: 'Hello', start: 0, duration: 0.2),
        TapWordTiming(text: 'world', start: 0.3, duration: 0.3),
      ],
    );
    expect(TapKaraokeClock.wordIndexForTiming(page, 1), 1);
  });

  test('TapRazLevels sorts aa before a then b…z', () {
    expect(
      TapRazLevels.sortedUnique(<String>['C', 'aa', 'B', 'A', 'z', '']),
      <String>['AA', 'A', 'B', 'C', 'Z'],
    );
    expect(TapRazLevels.compare('aa', 'a'), lessThan(0));
    expect(TapRazLevels.display('aa'), 'AA');
    expect(TapRazLevels.levelOfRow(<String, dynamic>{'level': '  b '}), 'b');
  });

  test('TapBookPlayAll prefers English and skips silent pages', () {
    const List<TapPicturePage> pages = <TapPicturePage>[
      TapPicturePage(
        index: 1,
        imageUrl: '',
        enText: '',
        zhText: '',
        words: <TapPictureWord>[],
      ),
      TapPicturePage(
        index: 2,
        imageUrl: '',
        enText: 'Hi',
        zhText: '嗨',
        words: <TapPictureWord>[],
        chineseAudioUrl: 'https://example/zh.mp3',
      ),
      TapPicturePage(
        index: 3,
        imageUrl: '',
        enText: 'Hello',
        zhText: '',
        words: <TapPictureWord>[],
        englishAudioUrl: 'https://example/en.mp3',
        chineseAudioUrl: 'https://example/zh2.mp3',
      ),
    ];
    expect(TapBookPlayAll.nextPlayablePageIndex(pages, fromIndex: 0), 1);
    expect(TapBookPlayAll.sentenceAudioUrl(pages[1]), 'https://example/zh.mp3');
    expect(TapBookPlayAll.sentenceAudioUrl(pages[2]), 'https://example/en.mp3');
    expect(TapBookPlayAll.nextPlayablePageIndex(pages, fromIndex: 2), 2);
    expect(TapBookPlayAll.nextPlayablePageIndex(pages, fromIndex: 3), isNull);
  });

  test('TapPlaybackMode parse and labels', () {
    expect(TapPlaybackModeX.parse('playAll'), TapPlaybackMode.playAll);
    expect(TapPlaybackModeX.parse('point_read'), TapPlaybackMode.pointRead);
    expect(TapPlaybackModeX.parse('nope'), TapPlaybackMode.page);
    expect(TapPlaybackMode.page.shortLabel, '单页');
    expect(TapPlaybackMode.playAll.storageValue, 'playAll');
    expect(TapPlaybackMode.pointRead.label, '手工点读');
  });
}
