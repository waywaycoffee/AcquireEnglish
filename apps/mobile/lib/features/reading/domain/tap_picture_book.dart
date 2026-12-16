import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'prepared_book_lesson.dart';
import 'tap_story_text.dart';

export 'tap_story_text.dart' show correctTapOcr;

List<T> _correctTapTokens<T>(
  List<T> items,
  String Function(T) text,
  T Function(T) corrected,
) {
  for (int i = 1; i + 1 < items.length; i++) {
    if (text(items[i]) != 'litt') continue;
    final phrase = '${text(items[i - 1])} litt ${text(items[i + 1])}';
    if (correctTapOcr(phrase) != phrase) items[i] = corrected(items[i]);
  }
  return items;
}

/// TapBook-format picture book served from ECS (/api/reading/tapbooks).
///
/// Primary reader UX is karaoke caption highlight driven by [TapWordTiming]
/// (Edge TTS word boundaries). Canvas OCR hotspots remain optional secondary.
class TapWordBox {
  const TapWordBox({
    required this.x,
    required this.y,
    required this.w,
    required this.h,
  });

  final double x;
  final double y;
  final double w;
  final double h;

  factory TapWordBox.fromJson(Map<String, dynamic> json) => TapWordBox(
    x: (json['x'] as num?)?.toDouble() ?? 0,
    y: (json['y'] as num?)?.toDouble() ?? 0,
    w: (json['w'] as num?)?.toDouble() ?? 0,
    h: (json['h'] as num?)?.toDouble() ?? 0,
  );
}

class TapWordTiming {
  const TapWordTiming({
    required this.text,
    required this.start,
    required this.duration,
  });

  /// Spoken token text from TTS WordBoundary.
  final String text;

  /// Start offset in seconds within the English page narration.
  final double start;

  /// Duration in seconds.
  final double duration;

  double get end => start + duration;

  factory TapWordTiming.fromJson(Map<String, dynamic> json) => TapWordTiming(
    text: '${json['text'] ?? ''}'.trim(),
    start: (json['start'] as num?)?.toDouble() ?? 0,
    duration: (json['duration'] as num?)?.toDouble() ?? 0,
  );
}

class TapPictureWord {
  const TapPictureWord({
    required this.text,
    required this.meaningZh,
    required this.audioUrl,
    required this.box,
  });

  final String text;
  final String meaningZh;
  final String audioUrl;
  final TapWordBox box;

  factory TapPictureWord.fromJson(Map<String, dynamic> json) {
    final Map<String, dynamic> boxMap = json['box'] is Map
        ? Map<String, dynamic>.from(json['box'] as Map)
        : <String, dynamic>{};
    return TapPictureWord(
      text: '${json['text'] ?? ''}'.trim(),
      meaningZh: '${json['meaningZh'] ?? ''}'.trim(),
      audioUrl: '${json['audio_url'] ?? json['audio'] ?? ''}'.trim(),
      box: TapWordBox.fromJson(boxMap),
    );
  }
}

class TapPicturePage {
  const TapPicturePage({
    required this.index,
    required this.imageUrl,
    required this.enText,
    required this.zhText,
    required this.words,
    this.wordTimings = const <TapWordTiming>[],
    this.englishAudioUrl = '',
    this.chineseAudioUrl = '',
    this.isCreditsPage = false,
  });

  final int index;
  final String imageUrl;
  final String enText;
  final String zhText;
  final List<TapPictureWord> words;
  final List<TapWordTiming> wordTimings;
  final String englishAudioUrl;
  final String chineseAudioUrl;

  final bool isCreditsPage;

  factory TapPicturePage.fromJson(
    Map<String, dynamic> json, {
    String title = '',
  }) => TapPicturePage(
    index: (json['index'] as num?)?.toInt() ?? 0,
    imageUrl: '${json['image_url'] ?? json['image'] ?? ''}'.trim(),
    enText: correctTapOcr('${json['enText'] ?? ''}'.trim()),
    zhText: '${json['zhText'] ?? ''}'.trim(),
    englishAudioUrl:
        '${json['english_audio_url'] ?? json['englishAudio'] ?? ''}'.trim(),
    chineseAudioUrl:
        '${json['chinese_audio_url'] ?? json['chineseAudio'] ?? ''}'.trim(),
    words: _correctTapTokens<TapPictureWord>(
      (json['words'] as List?)
              ?.whereType<Map<dynamic, dynamic>>()
              .map(
                (Map<dynamic, dynamic> row) =>
                    TapPictureWord.fromJson(Map<String, dynamic>.from(row)),
              )
              .toList(growable: false) ??
          const <TapPictureWord>[],
      (w) => w.text,
      (w) => TapPictureWord(
        text: 'lift',
        meaningZh: '举起',
        audioUrl: '',
        box: w.box,
      ),
    ),
    wordTimings: _correctTapTokens<TapWordTiming>(
      (json['wordTimings'] as List? ?? json['word_timings'] as List?)
              ?.whereType<Map<dynamic, dynamic>>()
              .map(
                (Map<dynamic, dynamic> row) =>
                    TapWordTiming.fromJson(Map<String, dynamic>.from(row)),
              )
              .toList(growable: false) ??
          const <TapWordTiming>[],
      (w) => w.text,
      (w) => TapWordTiming(text: 'lift', start: w.start, duration: w.duration),
    ),
  )._story(title);

  // Never persist a modified pack. Older downloads and freshly fetched pages
  // pass through this factory with the same original image and page index.
  TapPicturePage _story(String title) {
    final String raw = enText.isNotEmpty
        ? enText
        : TapKaraokeClock.captionTokens(this).join(' ');
    if (raw.isEmpty) return this;
    final String text = companionBookText(raw, title: title);
    // A partial cache refresh can replace the page text while leaving old
    // photo or credit tokens in either independent caption source.
    bool stale(Iterable<String> labels) {
      final String line = labels.join(' ').trim();
      return line.isNotEmpty &&
          line != raw &&
          companionBookText(line, title: title) != line;
    }

    final bool trimmed = text != raw.replaceAll(RegExp(r'\s+'), ' ');
    final bool trimWords =
        trimmed || stale(words.map((TapPictureWord w) => w.text));
    final bool trimTimings =
        trimmed || stale(wordTimings.map((TapWordTiming w) => w.text));
    if (text == raw && !trimWords && !trimTimings) return this;
    final bool credits =
        text.isEmpty && companionIsCreditsPage(raw, title: title);
    final List<String> tokens = text
        .split(RegExp(r'\s+'))
        .map(TapKaraokeClock.normalizeWord)
        .where((String token) => token.isNotEmpty)
        .toList();

    // A bad prefix may occur twice, including the same name in a photo
    // caption. Keep only an exact aligned span, preserving the source clock.
    List<T> aligned<T>(List<T> source, String Function(T) label) {
      if (tokens.isEmpty || source.length < tokens.length) return <T>[];
      final List<String> keys = source
          .map((T item) => TapKaraokeClock.normalizeWord(label(item)))
          .toList();
      for (int i = 0; i <= keys.length - tokens.length; i++) {
        int n = 0;
        while (n < tokens.length && keys[i + n] == tokens[n]) {
          n++;
        }
        if (n == tokens.length) return source.sublist(i, i + n);
      }
      return <T>[];
    }

    return TapPicturePage(
      index: index,
      imageUrl: imageUrl,
      enText: text,
      zhText: text.isEmpty ? '' : zhText,
      isCreditsPage: credits,
      englishAudioUrl: englishAudioUrl,
      chineseAudioUrl: chineseAudioUrl,
      words: trimWords
          ? aligned(words, (TapPictureWord word) => word.text)
          : words,
      wordTimings: trimTimings
          ? aligned(wordTimings, (TapWordTiming timing) => timing.text)
          : wordTimings,
    );
  }
}

class TapPictureBookMedia {
  const TapPictureBookMedia({
    required this.bookId,
    required this.title,
    required this.level,
    required this.coverUrl,
    required this.pages,
    this.preparedCourse,
    this.coursePages = const <String>[],
  });

  final String bookId;
  final String title;
  final String level;
  final String coverUrl;
  final List<TapPicturePage> pages;
  final PreparedBookLesson? preparedCourse;

  /// Separate text for teaching and pages with no original captions.
  /// Do not alter the player's word anchors, timings or original text.
  final List<String> coursePages;

  String? missingCaption(int index) {
    if (index < 0 ||
        index >= pages.length ||
        index >= coursePages.length ||
        coursePages[index].isEmpty)
      return null;
    final TapPicturePage page = pages[index];
    if (page.words.isNotEmpty ||
        page.wordTimings.isNotEmpty ||
        page.enText.isNotEmpty) {
      return null;
    }
    return coursePages[index];
  }

  factory TapPictureBookMedia.fromJson(Map<String, dynamic> json) {
    final String id = '${json['book_id'] ?? ''}'.trim();
    final String title = '${json['title'] ?? ''}'.trim();
    final List<Map<dynamic, dynamic>> rows =
        (json['pages'] as List?)?.whereType<Map<dynamic, dynamic>>().toList() ??
        const <Map<dynamic, dynamic>>[];
    final List<TapPicturePage> pages = <TapPicturePage>[
      for (final Map<dynamic, dynamic> row in rows)
        TapPicturePage.fromJson(Map<String, dynamic>.from(row), title: title),
    ];
    final Object? pack = json['prepared_course'];
    PreparedBookLesson? course;
    List<String> sources = const <String>[];
    if (pack is Map<String, dynamic> && pack['source_pages'] is List<Object?>) {
      final List<Object?> input = pack['source_pages'] as List<Object?>;
      // The server hashes raw ordered page coordinates before URL signing.
      // Reject the entire pack if a different edition was paired with it.
      if (input.length == pages.length &&
          input.length <= 128 &&
          input.every((Object? v) => v is String && v.length <= 3000) &&
          pack['page_digest'] ==
              sha256
                  .convert(
                    utf8.encode(
                      jsonEncode([
                        for (final row in rows)
                          [row['index'], row['image'], row['enText']],
                      ]),
                    ),
                  )
                  .toString()) {
        final List<String> clean = <String>[
          for (int i = 0; i < pages.length; i++)
            // A scan containing only a footer can be marked as credits in
            // the player. Validate the independent OCR transcript itself.
            companionBookText(input[i]! as String, title: title),
        ];
        course = PreparedBookLesson.tryParse(pack, bookId: id, pages: clean);
        if (course != null) sources = List<String>.unmodifiable(clean);
      }
    }
    return TapPictureBookMedia(
      bookId: id,
      title: title,
      level: '${json['level'] ?? 'A1'}'.trim(),
      coverUrl: '${json['cover_url'] ?? ''}'.trim(),
      pages: pages,
      coursePages: sources,
      preparedCourse: course,
    );
  }
}

/// One caption line in the player-style subtitle bar.
///
/// [startToken] is inclusive and [endToken] exclusive over
/// [TapKaraokeClock.captionTokens].
class TapCaptionSegment {
  const TapCaptionSegment({
    required this.startToken,
    required this.endToken,
    required this.text,
  });

  final int startToken;
  final int endToken;
  final String text;

  int get tokenCount => endToken - startToken;
}

/// Karaoke helpers for caption highlight synced to English narration clock.
class TapKaraokeClock {
  TapKaraokeClock._();

  static final RegExp _tokenSplit = RegExp(r'\s+');
  static final RegExp _normalizeNoise = RegExp(r"[^a-z0-9']+");

  static String normalizeWord(String raw) =>
      raw.toLowerCase().replaceAll(_normalizeNoise, '');

  /// Caption chips: prefer TTS timings, else OCR words, else space-split enText.
  static List<String> captionTokens(TapPicturePage page) {
    if (page.wordTimings.isNotEmpty) {
      return page.wordTimings
          .map((TapWordTiming t) => t.text)
          .where((String t) => t.isNotEmpty)
          .toList(growable: false);
    }
    if (page.words.isNotEmpty) {
      return page.words
          .map((TapPictureWord w) => w.text)
          .where((String t) => t.isNotEmpty)
          .toList(growable: false);
    }
    if (page.enText.trim().isEmpty) {
      return const <String>[];
    }
    return page.enText
        .trim()
        .split(_tokenSplit)
        .where((String t) => t.isNotEmpty)
        .toList(growable: false);
  }

  /// Active timing index for [seconds], or -1 when outside all windows.
  static int timingIndexAt(List<TapWordTiming> timings, double seconds) {
    if (timings.isEmpty || !seconds.isFinite || seconds < 0) {
      return -1;
    }
    for (int i = 0; i < timings.length; i++) {
      final TapWordTiming t = timings[i];
      if (seconds >= t.start && seconds < t.end) {
        return i;
      }
    }
    // After last word start but within a tiny epsilon of the last end: keep last.
    final TapWordTiming last = timings.last;
    if (seconds >= last.start && seconds <= last.end + 0.05) {
      return timings.length - 1;
    }
    return -1;
  }

  /// Map a timing index onto [page.words] (OCR list) for canvas glow.
  ///
  /// Prefer same index, then scan forward from [preferFrom] so repeated
  /// short words (a/the/to) do not jump back to earlier OCR boxes. Also
  /// accepts prefix/suffix matches when TTS token and OCR glyph differ
  /// slightly (e.g. "morning," vs "morning").
  static int wordIndexForTiming(
    TapPicturePage page,
    int timingIndex, {
    int preferFrom = 0,
  }) {
    if (timingIndex < 0 || page.words.isEmpty) {
      return -1;
    }
    final String token;
    if (timingIndex < page.wordTimings.length) {
      token = normalizeWord(page.wordTimings[timingIndex].text);
    } else if (timingIndex < page.words.length) {
      // Proportional caption fallback — index into OCR list directly.
      return timingIndex.clamp(0, page.words.length - 1);
    } else {
      return -1;
    }
    if (token.isEmpty) return -1;
    if (timingIndex < page.words.length &&
        _tokenMatches(normalizeWord(page.words[timingIndex].text), token)) {
      return timingIndex;
    }
    final int start = preferFrom.clamp(0, page.words.length);
    for (int i = start; i < page.words.length; i++) {
      if (_tokenMatches(normalizeWord(page.words[i].text), token)) {
        return i;
      }
    }
    for (int i = 0; i < start; i++) {
      if (_tokenMatches(normalizeWord(page.words[i].text), token)) {
        return i;
      }
    }
    // Last resort: keep sequential OCR cursor near the timing index.
    if (timingIndex < page.words.length) {
      return timingIndex;
    }
    return -1;
  }

  static bool _tokenMatches(String ocr, String spoken) {
    if (ocr.isEmpty || spoken.isEmpty) return false;
    if (ocr == spoken) return true;
    if (ocr.startsWith(spoken) || spoken.startsWith(ocr)) return true;
    if (ocr.length >= 3 && spoken.length >= 3) {
      if (ocr.contains(spoken) || spoken.contains(ocr)) return true;
    }
    return false;
  }

  static final RegExp _sentenceEnd = RegExp(r'[.!?。！？]["”’)]*$');
  static final RegExp _softBreak = RegExp(r'[,;:，；：—–]["”’)]*$');
  static const int _maxSegmentTokens = 16;

  /// 字幕分段：先按句末标点切句，单句过长再按逗号切短。
  ///
  /// 绘本一页常是一整段英文，整段铺进字幕栏会把页面图挤得很小；
  /// 这里切成「一句一行」的段，字幕栏只跟当前段。
  static List<TapCaptionSegment> captionSegments(TapPicturePage page) {
    final List<String> tokens = captionTokens(page);
    if (tokens.isEmpty) return const <TapCaptionSegment>[];
    final List<TapCaptionSegment> out = <TapCaptionSegment>[];
    int start = 0;
    for (int i = 0; i < tokens.length; i++) {
      final bool last = i == tokens.length - 1;
      if (!last && !_sentenceEnd.hasMatch(tokens[i])) continue;
      for (final List<int> part in _splitLong(tokens, start, i + 1)) {
        out.add(
          TapCaptionSegment(
            startToken: part[0],
            endToken: part[1],
            text: tokens.sublist(part[0], part[1]).join(' ').trim(),
          ),
        );
      }
      start = i + 1;
    }
    return List<TapCaptionSegment>.unmodifiable(out);
  }

  /// 超长句按逗号/分号切成不超过 [_maxSegmentTokens] 个词的小段。
  static List<List<int>> _splitLong(List<String> tokens, int from, int to) {
    if (to - from <= _maxSegmentTokens) {
      return <List<int>>[
        <int>[from, to],
      ];
    }
    final List<List<int>> out = <List<int>>[];
    int start = from;
    for (int i = from; i < to - 1; i++) {
      final int count = i + 1 - start;
      final bool hard = count >= _maxSegmentTokens;
      final bool soft = count >= 7 && _softBreak.hasMatch(tokens[i]);
      if (hard || soft) {
        out.add(<int>[start, i + 1]);
        start = i + 1;
      }
    }
    if (start < to) out.add(<int>[start, to]);
    return out;
  }

  /// 当前 token 落在第几段；token 未知时退回第一段。
  static int segmentIndexForToken(
    List<TapCaptionSegment> segments,
    int tokenIndex,
  ) {
    if (segments.isEmpty || tokenIndex < 0) return 0;
    for (int i = 0; i < segments.length; i++) {
      if (tokenIndex >= segments[i].startToken &&
          tokenIndex < segments[i].endToken) {
        return i;
      }
    }
    return tokenIndex >= segments.last.endToken ? segments.length - 1 : 0;
  }

  /// 中文按句对齐：中英句数相等就一对一，否则按比例取最近的中文句。
  static String zhForSegment(String zh, int index, int count) {
    final String text = zh.trim();
    if (text.isEmpty || count <= 0) return '';
    final List<String> parts = _zhSentences(text);
    if (parts.isEmpty) return text;
    if (parts.length == count) {
      return parts[index.clamp(0, parts.length - 1)];
    }
    if (parts.length == 1) return parts.first;
    final int i = (index * parts.length / count).floor();
    return parts[i.clamp(0, parts.length - 1)];
  }

  static List<String> _zhSentences(String zh) {
    return RegExp(r'[^。！？!?…]+[。！？!?…]*')
        .allMatches(zh)
        .map((RegExpMatch m) => m.group(0)!.trim())
        .where((String s) => s.isNotEmpty)
        .toList(growable: false);
  }

  /// When timings are missing, spread highlight by character weight across
  /// [total] duration (NCE-style proportional fallback).
  static int proportionalIndex({
    required List<String> tokens,
    required Duration position,
    required Duration total,
  }) {
    if (tokens.isEmpty || total.inMilliseconds <= 0) return -1;
    final double ratio = (position.inMilliseconds / total.inMilliseconds).clamp(
      0.0,
      0.999,
    );
    final List<int> weights = tokens
        .map((String t) => normalizeWord(t).length.clamp(1, 64))
        .toList(growable: false);
    final int sum = weights.fold<int>(0, (int a, int b) => a + b);
    if (sum <= 0) return 0;
    double cursor = 0;
    final double target = ratio * sum;
    for (int i = 0; i < tokens.length; i++) {
      cursor += weights[i];
      if (target < cursor) return i;
    }
    return tokens.length - 1;
  }
}

/// Normalized [0,1] boxes mapped into the displayed page image frame.
///
/// Callers must size the canvas to the **image aspect** (or map through
/// [containRect]) so OCR boxes land on printed words — not the letterbox.
class TapHotspotGeometry {
  TapHotspotGeometry._();

  /// Soft floor for finger taps — small OCR glyphs must still be hittable.
  static const double minTouchTarget = 56;

  /// If the tap misses every expanded box, still accept the nearest word
  /// within this radius (logical px) so point-read feels forgiving.
  static const double nearestHitSlop = 36;

  /// Letterboxed image rect inside [frame] for [BoxFit.contain].
  static RectLike containRect({
    required double frameWidth,
    required double frameHeight,
    required double imageAspect,
  }) {
    if (frameWidth <= 0 || frameHeight <= 0 || imageAspect <= 0) {
      return RectLike.zero;
    }
    final double frameAspect = frameWidth / frameHeight;
    if (imageAspect >= frameAspect) {
      final double height = frameWidth / imageAspect;
      return RectLike(0, (frameHeight - height) / 2, frameWidth, height);
    }
    final double width = frameHeight * imageAspect;
    return RectLike((frameWidth - width) / 2, 0, width, frameHeight);
  }

  /// Exact OCR glyph bounds (for karaoke glow on the page art).
  static RectLike highlightRect({
    required TapWordBox box,
    required double frameWidth,
    required double frameHeight,
    RectLike? content,
  }) {
    final RectLike base = content ?? RectLike(0, 0, frameWidth, frameHeight);
    if (base.width <= 0 || base.height <= 0 || box.w <= 0 || box.h <= 0) {
      return RectLike.zero;
    }
    return RectLike(
      base.left + box.x * base.width,
      base.top + box.y * base.height,
      box.w * base.width,
      box.h * base.height,
    );
  }

  /// Touch target: same mapping as [highlightRect], expanded to [minSize].
  static RectLike targetRect({
    required TapWordBox box,
    required double frameWidth,
    required double frameHeight,
    double minSize = minTouchTarget,
    RectLike? content,
  }) {
    final RectLike exact = highlightRect(
      box: box,
      frameWidth: frameWidth,
      frameHeight: frameHeight,
      content: content,
    );
    if (exact.width <= 0 || exact.height <= 0) {
      return RectLike.zero;
    }
    final RectLike base = content ?? RectLike(0, 0, frameWidth, frameHeight);
    final double targetWidth = exact.width < minSize
        ? (exact.width < base.width ? minSize : base.width)
        : exact.width;
    final double targetHeight = exact.height < minSize
        ? (exact.height < base.height ? minSize : base.height)
        : exact.height;
    final double centerX = exact.left + exact.width / 2;
    final double centerY = exact.top + exact.height / 2;
    double left = centerX - targetWidth / 2;
    double top = centerY - targetHeight / 2;
    left = left.clamp(base.left, base.left + base.width - targetWidth);
    top = top.clamp(base.top, base.top + base.height - targetHeight);
    return RectLike(left, top, targetWidth, targetHeight);
  }

  static TapPictureWord? wordAtPoint({
    required List<TapPictureWord> words,
    required OffsetLike point,
    required double frameWidth,
    required double frameHeight,
    RectLike? content,
    double nearestSlop = nearestHitSlop,
  }) {
    TapPictureWord? nearestInside;
    double nearestInsideDistance = double.infinity;
    TapPictureWord? nearestOverall;
    double nearestOverallDistance = double.infinity;
    for (final TapPictureWord word in words) {
      final RectLike rect = targetRect(
        box: word.box,
        frameWidth: frameWidth,
        frameHeight: frameHeight,
        content: content,
      );
      if (rect.width <= 0 || rect.height <= 0) continue;
      final double cx = rect.left + rect.width / 2;
      final double cy = rect.top + rect.height / 2;
      final double d =
          (point.dx - cx) * (point.dx - cx) + (point.dy - cy) * (point.dy - cy);
      if (d < nearestOverallDistance) {
        nearestOverall = word;
        nearestOverallDistance = d;
      }
      if (!rect.contains(point)) continue;
      if (d < nearestInsideDistance) {
        nearestInside = word;
        nearestInsideDistance = d;
      }
    }
    if (nearestInside != null) return nearestInside;
    if (nearestOverall == null || nearestSlop <= 0) return null;
    final double maxD = nearestSlop * nearestSlop;
    return nearestOverallDistance <= maxD ? nearestOverall : null;
  }
}

/// Lightweight rect helpers usable from tests without importing dart:ui.
class RectLike {
  const RectLike(this.left, this.top, this.width, this.height);

  final double left;
  final double top;
  final double width;
  final double height;

  static const RectLike zero = RectLike(0, 0, 0, 0);

  double get right => left + width;
  double get bottom => top + height;

  bool contains(OffsetLike p) =>
      p.dx >= left && p.dx <= right && p.dy >= top && p.dy <= bottom;
}

class OffsetLike {
  const OffsetLike(this.dx, this.dy);

  final double dx;
  final double dy;
}

/// RAZ reading levels (aa, a…z) as stored on catalog `level` / book JSON.
class TapRazLevels {
  TapRazLevels._();

  /// Canonical display order: aa → a → b → … → z, then unknown labels.
  static const List<String> canonicalOrder = <String>[
    'aa',
    'a',
    'b',
    'c',
    'd',
    'e',
    'f',
    'g',
    'h',
    'i',
    'j',
    'k',
    'l',
    'm',
    'n',
    'o',
    'p',
    'q',
    'r',
    's',
    't',
    'u',
    'v',
    'w',
    'x',
    'y',
    'z',
  ];

  static String normalize(String raw) => raw.trim().toLowerCase();

  static String display(String raw) {
    final String n = normalize(raw);
    if (n.isEmpty) return '';
    return n.toUpperCase();
  }

  static int rank(String raw) {
    final String n = normalize(raw);
    if (n.isEmpty) return 1000;
    final int known = canonicalOrder.indexOf(n);
    if (known >= 0) return known;
    return 500 + n.codeUnitAt(0);
  }

  static int compare(String a, String b) {
    final int byRank = rank(a).compareTo(rank(b));
    if (byRank != 0) return byRank;
    return normalize(a).compareTo(normalize(b));
  }

  /// Unique levels sorted for tab strips / section headers.
  static List<String> sortedUnique(Iterable<String> rawLevels) {
    final Map<String, String> byNorm = <String, String>{};
    for (final String raw in rawLevels) {
      final String n = normalize(raw);
      if (n.isEmpty) continue;
      byNorm.putIfAbsent(n, () => display(raw));
    }
    final List<String> keys = byNorm.keys.toList(growable: false)
      ..sort(compare);
    return <String>[for (final String k in keys) byNorm[k]!];
  }

  /// True when [raw] is a RAZ letter level (aa / a…z), not CEFR like A1.
  static bool isLetterLevel(String raw) {
    final String n = normalize(raw);
    return n.isNotEmpty && canonicalOrder.contains(n);
  }

  /// Prefer `raz_level`, then letter-like `level`, then parse `book_id` (`raz-aa-…`).
  static String levelOfRow(Map<String, dynamic> row) {
    final String raz = '${row['raz_level'] ?? row['razLevel'] ?? ''}'.trim();
    if (isLetterLevel(raz)) return raz;
    final String level = '${row['level'] ?? ''}'.trim();
    if (isLetterLevel(level)) return level;
    final String id = '${row['book_id'] ?? ''}'.trim().toLowerCase();
    final Match? match = RegExp(r'^raz-(aa|[a-z])(?:-|$)').firstMatch(id);
    if (match != null) return match.group(1)!;
    return '';
  }
}

/// Sequential whole-book narration helpers (prefer English page audio).
/// Mutually exclusive TapBook reader modes (单页 / 整本 / 手工点读).
enum TapPlaybackMode {
  /// Page karaoke; blank canvas toggles page audio.
  page,

  /// Sequential narration across pages until the end.
  playAll,

  /// Only word hits play; blank canvas does not start page audio.
  pointRead,
}

extension TapPlaybackModeX on TapPlaybackMode {
  String get label => switch (this) {
    TapPlaybackMode.page => '单页播放',
    TapPlaybackMode.playAll => '整本播放',
    TapPlaybackMode.pointRead => '手工点读',
  };

  String get shortLabel => switch (this) {
    TapPlaybackMode.page => '单页',
    TapPlaybackMode.playAll => '整本',
    TapPlaybackMode.pointRead => '点读',
  };

  static TapPlaybackMode parse(
    String? raw, {
    TapPlaybackMode fallback = TapPlaybackMode.page,
  }) {
    switch ((raw ?? '').trim().toLowerCase()) {
      case 'playall':
      case 'play_all':
      case 'all':
        return TapPlaybackMode.playAll;
      case 'pointread':
      case 'point_read':
      case 'point':
        return TapPlaybackMode.pointRead;
      case 'page':
        return TapPlaybackMode.page;
      default:
        return fallback;
    }
  }

  String get storageValue => switch (this) {
    TapPlaybackMode.page => 'page',
    TapPlaybackMode.playAll => 'playAll',
    TapPlaybackMode.pointRead => 'pointRead',
  };
}

class TapBookPlayAll {
  TapBookPlayAll._();

  static String? sentenceAudioUrl(
    TapPicturePage page, {
    bool preferEnglish = true,
  }) {
    final String en = page.englishAudioUrl.trim();
    final String zh = page.chineseAudioUrl.trim();
    if (preferEnglish) {
      if (en.isNotEmpty) return en;
      if (zh.isNotEmpty) return zh;
      return null;
    }
    if (zh.isNotEmpty) return zh;
    if (en.isNotEmpty) return en;
    return null;
  }

  static bool pageHasSentenceAudio(TapPicturePage page) =>
      sentenceAudioUrl(page) != null;

  /// Next page index with sentence audio at/after [fromIndex], or null if none.
  static int? nextPlayablePageIndex(
    List<TapPicturePage> pages, {
    required int fromIndex,
    bool preferEnglish = true,
  }) {
    if (pages.isEmpty) return null;
    final int start = fromIndex < 0 ? 0 : fromIndex;
    for (int i = start; i < pages.length; i++) {
      if (sentenceAudioUrl(pages[i], preferEnglish: preferEnglish) != null) {
        return i;
      }
    }
    return null;
  }
}
