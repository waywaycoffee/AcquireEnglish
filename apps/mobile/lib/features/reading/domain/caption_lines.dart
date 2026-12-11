/// 通用「整段英文 → 一句一行」切分。
///
/// 视频式字幕栏和教材 PDF 页共用：先按句末标点断句，单句过长再按逗号切短，
/// 这样一行字幕不会占满屏幕，也不会出现一整页英文糊在一起。
class CaptionLine {
  const CaptionLine({
    required this.startWord,
    required this.endWord,
    required this.text,
  });

  final int startWord;
  final int endWord;
  final String text;

  int get wordCount => endWord - startWord;
}

final RegExp _sentenceEnd = RegExp(r'[.!?。！？]["”’)]*$');
final RegExp _softBreak = RegExp(r'[,;:，；：—–]["”’)]*$');

List<String> tokenizeEnglish(String text) => text
    .replaceAll(RegExp(r'[\u2000-\u200b\ufeff]'), ' ')
    .split(RegExp(r'\s+'))
    .where((String s) => s.isNotEmpty)
    .toList(growable: false);

List<CaptionLine> splitCaptionLines(String text, {int maxWords = 16}) {
  final List<String> tokens = tokenizeEnglish(text);
  if (tokens.isEmpty) return const <CaptionLine>[];
  final List<CaptionLine> out = <CaptionLine>[];
  int start = 0;
  for (int i = 0; i < tokens.length; i++) {
    final bool last = i == tokens.length - 1;
    if (!last && !_sentenceEnd.hasMatch(tokens[i])) continue;
    for (final List<int> part in _splitLong(tokens, start, i + 1, maxWords)) {
      out.add(
        CaptionLine(
          startWord: part[0],
          endWord: part[1],
          text: tokens.sublist(part[0], part[1]).join(' ').trim(),
        ),
      );
    }
    start = i + 1;
  }
  return List<CaptionLine>.unmodifiable(out);
}

List<List<int>> _splitLong(
  List<String> tokens,
  int from,
  int to,
  int maxWords,
) {
  if (to - from <= maxWords) {
    return <List<int>>[
      <int>[from, to],
    ];
  }
  final List<List<int>> out = <List<int>>[];
  int start = from;
  for (int i = from; i < to - 1; i++) {
    final int count = i + 1 - start;
    final bool hard = count >= maxWords;
    final bool soft = count >= maxWords ~/ 2 && _softBreak.hasMatch(tokens[i]);
    if (hard || soft) {
      out.add(<int>[start, i + 1]);
      start = i + 1;
    }
  }
  if (start < to) out.add(<int>[start, to]);
  return out;
}

/// 没有词级时间戳时，按词数比例估当前句。
int captionLineForRatio(List<CaptionLine> lines, double ratio) {
  if (lines.isEmpty) return 0;
  final int total = lines.last.endWord;
  if (total <= 0) return 0;
  final int target = (ratio.clamp(0.0, 0.999) * total).floor();
  for (int i = 0; i < lines.length; i++) {
    if (target < lines[i].endWord) return i;
  }
  return lines.length - 1;
}
