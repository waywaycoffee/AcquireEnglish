import 'reading_chapter_anchors.dart';
import 'reading_doc.dart';
import 'reading_series_slice.dart';

/// Daily-slice sizing (docs/product/reading-daily-slices.md §2).
const int kReadingSliceMinWords = 400;
const int kReadingSliceTargetWords = 600;
const int kReadingSliceMaxWords = 800;

/// Hard ceiling: a tail merged into the previous slice may reach this.
const int kReadingSliceHardMaxWords = 1000;

/// Books shorter than this stay a single「整篇」read (no serial slicing).
const int kReadingSeriesMinWords = 1200;

final RegExp _headingLine = RegExp(
  r'^\s*(?:(?:chapter|part|book|volume|act|scene)\s+[\divxlcdm]+\b.*|'
  r'第[一二三四五六七八九十百零〇两\d]+[章节回幕卷部].*)$',
  caseSensitive: false,
);

/// `\r\n` / `\r` → `\n`. Slice offsets index into this text.
String normalizeReadingSeriesText(String text) =>
    text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

int _countWords(String text) {
  int n = 0;
  bool inWord = false;
  for (int i = 0; i < text.length; i++) {
    final int c = text.codeUnitAt(i);
    final bool space =
        c == 0x20 || c == 0x0A || c == 0x09 || c == 0x0D || c == 0xA0;
    if (space) {
      inWord = false;
    } else if (!inWord) {
      inWord = true;
      n++;
    }
  }
  return n;
}

class _Unit {
  _Unit(this.start, this.end, this.words, this.isHeading);
  final int start;
  final int end;
  final int words;
  final bool isHeading;
}

bool _isSentenceEnd(String text, int i) {
  final String ch = text[i];
  if (!'.!?。！？…'.contains(ch)) return false;
  // Swallow closing quotes / brackets after the terminator.
  int j = i + 1;
  while (j < text.length && '"\'”’)]»'.contains(text[j])) {
    j++;
  }
  return j >= text.length || text[j] == ' ' || text[j] == '\n';
}

/// Split one oversized paragraph into sentence-ish units ≤ [maxWords].
void _splitLongParagraph(
  String text,
  int start,
  int end,
  int maxWords,
  List<_Unit> out,
) {
  int unitStart = start;
  int unitWords = 0;
  bool inWord = false;
  int lastBreak = -1; // end offset of the last sentence terminator
  int wordsAtBreak = 0;

  void flush(int cutEnd) {
    if (cutEnd <= unitStart) return;
    final String piece = text.substring(unitStart, cutEnd);
    final int w = _countWords(piece);
    if (w > 0) out.add(_Unit(unitStart, cutEnd, w, false));
  }

  int i = start;
  while (i < end) {
    final int c = text.codeUnitAt(i);
    final bool space = c == 0x20 || c == 0x0A || c == 0x09 || c == 0xA0;
    if (space) {
      inWord = false;
    } else if (!inWord) {
      inWord = true;
      unitWords++;
    }
    if (_isSentenceEnd(text, i)) {
      lastBreak = i + 1;
      wordsAtBreak = unitWords;
    }
    if (unitWords > maxWords) {
      // Cut at the last sentence end; else hard-cut at this word boundary.
      final int cut = (lastBreak > unitStart && wordsAtBreak >= maxWords ~/ 3)
          ? lastBreak
          : i;
      flush(cut);
      unitStart = cut;
      while (unitStart < end && text[unitStart] == ' ') {
        unitStart++;
      }
      i = unitStart;
      unitWords = 0;
      inWord = false;
      lastBreak = -1;
      wordsAtBreak = 0;
      continue;
    }
    i++;
  }
  flush(end);
}

List<_Unit> _paragraphUnits(String text, int maxWords) {
  final List<_Unit> units = <_Unit>[];
  final RegExp gap = RegExp(r'\n[ \t]*\n+');
  int cursor = 0;
  void addParagraph(int start, int end) {
    // Trim.
    while (start < end && (text[start] == '\n' || text[start] == ' ')) {
      start++;
    }
    while (end > start && (text[end - 1] == '\n' || text[end - 1] == ' ')) {
      end--;
    }
    if (end <= start) return;
    final String para = text.substring(start, end);
    final int words = _countWords(para);
    if (words == 0) return;
    final bool heading = words <= 14 &&
        para.length <= 100 &&
        !para.contains('\n') &&
        _headingLine.hasMatch(para);
    if (words > maxWords) {
      _splitLongParagraph(text, start, end, maxWords, units);
    } else {
      units.add(_Unit(start, end, words, heading));
    }
  }

  for (final RegExpMatch m in gap.allMatches(text)) {
    addParagraph(cursor, m.start);
    cursor = m.end;
  }
  addParagraph(cursor, text.length);
  return units;
}

class _RawSlice {
  _RawSlice(this.start, this.end, this.words, this.chapter);
  int start;
  int end;
  int words;
  String chapter;
}

/// Split [rawText] into 400–800 word slices on paragraph boundaries.
///
/// Sentence-level cuts only happen inside a single paragraph that is itself
/// longer than [maxWords]. Never cuts mid-sentence otherwise.
List<ReadingSeriesSlice> splitReadingSeries({
  required String seriesId,
  required String title,
  required String rawText,
  int minWords = kReadingSliceMinWords,
  int targetWords = kReadingSliceTargetWords,
  int maxWords = kReadingSliceMaxWords,
}) {
  final String text = normalizeReadingSeriesText(rawText);
  // Skip copyright / preface / ISBN blocks so day-1 is the story (Chapter 1).
  final int bodyStart = readingBodyStartOffset(text);
  final List<_Unit> units = _paragraphUnits(text, maxWords)
      .where((_Unit u) => u.end > bodyStart)
      .map(
        (_Unit u) => u.start >= bodyStart
            ? u
            : _Unit(bodyStart, u.end, _countWords(text.substring(bodyStart, u.end)), u.isHeading),
      )
      .where((_Unit u) => u.words > 0)
      .toList(growable: false);
  if (units.isEmpty) return const <ReadingSeriesSlice>[];

  final List<_RawSlice> raws = <_RawSlice>[];
  _RawSlice? cur;
  String chapterCarry = '';

  for (final _Unit u in units) {
    if (u.isHeading) {
      chapterCarry = text.substring(u.start, u.end).trim();
    }
    final bool close = cur != null &&
        (cur.words + u.words > maxWords ||
            cur.words >= targetWords ||
            (u.isHeading && cur.words >= minWords));
    if (close) {
      raws.add(cur);
      cur = null;
    }
    if (cur == null) {
      cur = _RawSlice(u.start, u.end, u.words, chapterCarry);
    } else {
      cur
        ..end = u.end
        ..words += u.words;
    }
  }
  if (cur != null) raws.add(cur);

  // Merge a short tail into its predecessor when it stays under the hard cap.
  if (raws.length > 1 && raws.last.words < minWords) {
    final _RawSlice tail = raws.last;
    final _RawSlice prev = raws[raws.length - 2];
    if (prev.words + tail.words <= kReadingSliceHardMaxWords) {
      prev
        ..end = tail.end
        ..words += tail.words;
      raws.removeLast();
    }
  }

  // Chapter refs: if a chapter spans several slices label them "Chapter 3 · 2/4".
  final Map<String, int> chapterTotal = <String, int>{};
  for (final _RawSlice r in raws) {
    if (r.chapter.isNotEmpty) {
      chapterTotal[r.chapter] = (chapterTotal[r.chapter] ?? 0) + 1;
    }
  }
  final Map<String, int> chapterSeen = <String, int>{};

  return <ReadingSeriesSlice>[
    for (int i = 0; i < raws.length; i++)
      () {
        final _RawSlice r = raws[i];
        String ref = r.chapter;
        if (ref.isNotEmpty) {
          final int total = chapterTotal[ref] ?? 1;
          final int seen = (chapterSeen[ref] ?? 0) + 1;
          chapterSeen[ref] = seen;
          if (total > 1) ref = '$ref · $seen/$total';
        }
        return ReadingSeriesSlice(
          seriesId: seriesId,
          title: title,
          sliceIndex: i,
          sliceTotal: raws.length,
          plainText: text.substring(r.start, r.end).trim(),
          wordCount: r.words,
          charStart: r.start,
          charEnd: r.end,
          chapterRef: ref.length > 36 ? '${ref.substring(0, 35)}…' : ref,
        );
      }(),
  ];
}

/// Whether [doc] should be read as a serial (long text with a body).
bool isReadingSeriesCandidate(ReadingDoc doc) {
  if (!doc.hasBody) return false;
  if (doc.sourceType == ReadingSourceType.video) return false;
  return doc.wordCount >= kReadingSeriesMinWords;
}

final Map<String, List<ReadingSeriesSlice>> _sliceCache =
    <String, List<ReadingSeriesSlice>>{};

/// Memoized slices for [doc]; empty when the doc is not a series candidate.
List<ReadingSeriesSlice> readingSeriesSlicesFor(ReadingDoc doc) {
  if (!isReadingSeriesCandidate(doc)) return const <ReadingSeriesSlice>[];
  final String key = '${doc.id}:${doc.plainText.length}:body';
  final List<ReadingSeriesSlice>? hit = _sliceCache.remove(key);
  if (hit != null) {
    _sliceCache[key] = hit; // LRU touch
    return hit;
  }
  final List<ReadingSeriesSlice> slices = splitReadingSeries(
    seriesId: doc.id,
    title: doc.displayTitle,
    rawText: doc.plainText,
  );
  _sliceCache[key] = slices;
  while (_sliceCache.length > 6) {
    _sliceCache.remove(_sliceCache.keys.first);
  }
  return slices;
}

/// Index of the slice containing [offsetChars] (clamped), for seeding series
/// progress from legacy whole-book reading progress.
int readingSliceIndexForOffset(
  List<ReadingSeriesSlice> slices,
  int offsetChars,
) {
  if (slices.isEmpty) return 0;
  for (final ReadingSeriesSlice s in slices) {
    if (offsetChars < s.charEnd) return s.sliceIndex;
  }
  return slices.length - 1;
}
