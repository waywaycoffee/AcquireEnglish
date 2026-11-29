/// A heading the reader can jump to (preface, chapter, part).
class ReadingChapterAnchor {
  const ReadingChapterAnchor({required this.title, required this.charOffset});

  final String title;
  final int charOffset;

  bool get isFrontMatter {
    final String t = title.toLowerCase();
    return t.startsWith('preface') ||
        t.startsWith('foreword') ||
        t.startsWith('introduction') ||
        t.startsWith('prologue') ||
        t.startsWith('acknowledg') ||
        t.startsWith('序') ||
        t.startsWith('前言') ||
        t.startsWith('引言') ||
        t.startsWith('楔子');
  }
}

final RegExp _anchorAtBreak = RegExp(
  '(?:^|[\\n]|[.!?]\\s{1,3})'
  '((?:preface|foreword|introduction|prologue|epilogue)\\b'
  '|chapter\\s+(?:\\d+|[ivxlcdm]+|[a-z]+)\\b'
  '|part\\s+(?:\\d+|[ivxlcdm]+|[a-z]+)\\b'
  '|第[一二三四五六七八九十百零〇两\\d]+[章节回][^\\n.!?]{0,24}'
  '|序言|前言|引言|楔子)',
  caseSensitive: false,
);

/// Headings in [text]. EPUB import often keeps one paragraph per spine file,
/// so a chapter may be the start of a long line, not its own short line.
List<ReadingChapterAnchor> readingChapterAnchors(String text) {
  if (text.trim().isEmpty) return const <ReadingChapterAnchor>[];
  final String normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final List<ReadingChapterAnchor> out = <ReadingChapterAnchor>[];
  for (final RegExpMatch m in _anchorAtBreak.allMatches(normalized)) {
    final String raw = (m.group(1) ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (raw.isEmpty) continue;
    final String title = raw.length > 42 ? '${raw.substring(0, 42)}…' : raw;
    final int offset = m.start + (m.group(0)!.length - (m.group(1)?.length ?? 0));
    if (out.isNotEmpty && (offset - out.last.charOffset).abs() < 8) continue;
    if (out.isNotEmpty && out.last.title.toLowerCase() == title.toLowerCase()) {
      continue;
    }
    out.add(ReadingChapterAnchor(title: title, charOffset: offset));
  }
  return out;
}

/// First body chapter, skipping preface / foreword. 0 when none is found.
int readingBodyStartOffset(String text) {
  for (final ReadingChapterAnchor anchor in readingChapterAnchors(text)) {
    if (!anchor.isFrontMatter) return anchor.charOffset;
  }
  return 0;
}
