import 'package:common_learn_english/features/reading/domain/tap_picture_book.dart';
import 'package:flutter_test/flutter_test.dart';

TapPicturePage _page({
  required String en,
  String zh = '',
  List<TapWordTiming> timings = const <TapWordTiming>[],
}) {
  return TapPicturePage(
    index: 1,
    imageUrl: '',
    enText: en,
    zhText: zh,
    words: const <TapPictureWord>[],
    wordTimings: timings,
  );
}

void main() {
  group('TapKaraokeClock.captionSegments', () {
    test('把一整段英文切成一句一段', () {
      final TapPicturePage page = _page(
        en: 'The fox runs fast. He sees a bird! Where is it now?',
      );
      final List<TapCaptionSegment> segments =
          TapKaraokeClock.captionSegments(page);
      expect(segments.length, 3);
      expect(segments[0].text, 'The fox runs fast.');
      expect(segments[1].text, 'He sees a bird!');
      expect(segments[2].text, 'Where is it now?');
    });

    test('首尾 token 连续且覆盖全部分词', () {
      final TapPicturePage page = _page(
        en: 'One two. Three four five. Six.',
      );
      final List<TapCaptionSegment> segments =
          TapKaraokeClock.captionSegments(page);
      final List<String> tokens = TapKaraokeClock.captionTokens(page);
      expect(segments.first.startToken, 0);
      expect(segments.last.endToken, tokens.length);
      for (int i = 1; i < segments.length; i++) {
        expect(segments[i].startToken, segments[i - 1].endToken);
      }
    });

    test('没有句末标点时整页算一句', () {
      final TapPicturePage page = _page(en: 'a quiet little forest');
      final List<TapCaptionSegment> segments =
          TapKaraokeClock.captionSegments(page);
      expect(segments.length, 1);
      expect(segments.first.text, 'a quiet little forest');
    });

    test('超长句按逗号拆短，单段不超过 16 个词', () {
      final String long = <String>[
        'When',
        'the',
        'sun',
        'goes',
        'down',
        'behind',
        'the',
        'tall',
        'green',
        'trees,',
        'the',
        'little',
        'fox',
        'walks',
        'home',
        'slowly,',
        'and',
        'the',
        'owls',
        'wake',
        'up',
        'one',
        'by',
        'one.',
      ].join(' ');
      final TapPicturePage page = _page(en: long);
      final List<TapCaptionSegment> segments =
          TapKaraokeClock.captionSegments(page);
      expect(segments.length, greaterThan(1));
      for (final TapCaptionSegment s in segments) {
        expect(s.tokenCount, lessThanOrEqualTo(16));
      }
      expect(
        segments.map((TapCaptionSegment s) => s.text).join(' '),
        contains('fox'),
      );
    });

    test('segmentIndexForToken 落在对应段', () {
      final TapPicturePage page = _page(en: 'Aa bb. Cc dd. Ee ff.');
      final List<TapCaptionSegment> segments =
          TapKaraokeClock.captionSegments(page);
      expect(TapKaraokeClock.segmentIndexForToken(segments, 0), 0);
      expect(TapKaraokeClock.segmentIndexForToken(segments, 2), 1);
      expect(TapKaraokeClock.segmentIndexForToken(segments, 5), 2);
      expect(TapKaraokeClock.segmentIndexForToken(segments, -1), 0);
    });
  });

  group('TapKaraokeClock.zhForSegment', () {
    test('中英句数相等时一对一', () {
      const String zh = '狐狸跑得快。他看见一只鸟！它现在在哪？';
      expect(TapKaraokeClock.zhForSegment(zh, 0, 3), '狐狸跑得快。');
      expect(TapKaraokeClock.zhForSegment(zh, 1, 3), '他看见一只鸟！');
      expect(TapKaraokeClock.zhForSegment(zh, 2, 3), '它现在在哪？');
    });

    test('中文只有一句时整句返回', () {
      expect(TapKaraokeClock.zhForSegment('小狐狸回家了。', 2, 5), '小狐狸回家了。');
    });

    test('中文为空返回空串', () {
      expect(TapKaraokeClock.zhForSegment('', 0, 3), '');
    });
  });
}
