import 'package:common_learn_english/features/reading/domain/caption_lines.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('splitCaptionLines', () {
    test('三句切三段', () {
      final List<CaptionLine> lines = splitCaptionLines(
        'Hello there. How are you today? I am fine!',
      );
      expect(lines.length, 3);
      expect(lines[0].text, 'Hello there.');
      expect(lines[1].text, 'How are you today?');
      expect(lines[2].text, 'I am fine!');
    });

    test('词区间连续覆盖全文', () {
      final List<CaptionLine> lines = splitCaptionLines(
        'One two. Three four five. Six.',
      );
      expect(lines.first.startWord, 0);
      expect(lines.last.endWord, 6);
      for (int i = 1; i < lines.length; i++) {
        expect(lines[i].startWord, lines[i - 1].endWord);
      }
    });

    test('无标点整段一行', () {
      final List<CaptionLine> lines = splitCaptionLines('Just some words here');
      expect(lines.length, 1);
      expect(lines.single.text, 'Just some words here');
    });

    test('超长句按逗号拆短且不超过上限', () {
      final String long =
          'a, b, c, d, e, f, g, h, i, j, k, l, m, n, o, p, '
          'q, r, s, t, u, v, w, x, y, z.';
      final List<CaptionLine> lines = splitCaptionLines(long, maxWords: 8);
      expect(lines.length, greaterThan(1));
      for (final CaptionLine line in lines) {
        expect(line.wordCount, lessThanOrEqualTo(8));
      }
    });

    test('空串返回空列表', () {
      expect(splitCaptionLines('   '), isEmpty);
    });
  });

  group('captionLineForRatio', () {
    final List<CaptionLine> lines = splitCaptionLines(
      'One two three. Four five six. Seven eight nine.',
    );

    test('进度为零落在第一句', () {
      expect(captionLineForRatio(lines, 0), 0);
    });

    test('进度接近结束落在最后一句', () {
      expect(captionLineForRatio(lines, 0.99), lines.length - 1);
    });

    test('中段落在中间句', () {
      expect(captionLineForRatio(lines, 0.5), 1);
    });

    test('空列表返回零', () {
      expect(captionLineForRatio(const <CaptionLine>[], 0.6), 0);
    });
  });

  group('tokenizeEnglish', () {
    test('压缩多余空白', () {
      expect(tokenizeEnglish('  a  b\n c '), <String>['a', 'b', 'c']);
    });
  });
}
