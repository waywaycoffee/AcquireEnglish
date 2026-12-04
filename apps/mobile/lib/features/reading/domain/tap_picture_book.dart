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
  });

  final int index;
  final String imageUrl;
  final String enText;
  final String zhText;
  final List<TapPictureWord> words;
  final List<TapWordTiming> wordTimings;
  final String englishAudioUrl;
  final String chineseAudioUrl;

  factory TapPicturePage.fromJson(Map<String, dynamic> json) => TapPicturePage(
        index: (json['index'] as num?)?.toInt() ?? 0,
        imageUrl: '${json['image_url'] ?? json['image'] ?? ''}'.trim(),
        enText: '${json['enText'] ?? ''}'.trim(),
        zhText: '${json['zhText'] ?? ''}'.trim(),
        englishAudioUrl:
            '${json['english_audio_url'] ?? json['englishAudio'] ?? ''}'
                .trim(),
        chineseAudioUrl:
            '${json['chinese_audio_url'] ?? json['chineseAudio'] ?? ''}'
                .trim(),
        words: (json['words'] as List?)
                ?.whereType<Map>()
                .map((Map<dynamic, dynamic> row) =>
                    TapPictureWord.fromJson(Map<String, dynamic>.from(row)))
                .toList(growable: false) ??
            const <TapPictureWord>[],
        wordTimings: (json['wordTimings'] as List? ??
                    json['word_timings'] as List?)
                ?.whereType<Map>()
                .map((Map<dynamic, dynamic> row) =>
                    TapWordTiming.fromJson(Map<String, dynamic>.from(row)))
                .toList(growable: false) ??
            const <TapWordTiming>[],
      );
}

class TapPictureBookMedia {
  const TapPictureBookMedia({
    required this.bookId,
    required this.title,
    required this.level,
    required this.coverUrl,
    required this.pages,
  });

  final String bookId;
  final String title;
  final String level;
  final String coverUrl;
  final List<TapPicturePage> pages;

  factory TapPictureBookMedia.fromJson(Map<String, dynamic> json) =>
      TapPictureBookMedia(
        bookId: '${json['book_id'] ?? ''}'.trim(),
        title: '${json['title'] ?? ''}'.trim(),
        level: '${json['level'] ?? 'A1'}'.trim(),
        coverUrl: '${json['cover_url'] ?? ''}'.trim(),
        pages: (json['pages'] as List?)
                ?.whereType<Map>()
                .map((Map<dynamic, dynamic> row) =>
                    TapPicturePage.fromJson(Map<String, dynamic>.from(row)))
                .toList(growable: false) ??
            const <TapPicturePage>[],
      );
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

  /// When timings are missing, spread highlight by character weight across
  /// [total] duration (NCE-style proportional fallback).
  static int proportionalIndex({
    required List<String> tokens,
    required Duration position,
    required Duration total,
  }) {
    if (tokens.isEmpty || total.inMilliseconds <= 0) return -1;
    final double ratio =
        (position.inMilliseconds / total.inMilliseconds).clamp(0.0, 0.999);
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
    final RectLike base = content ??
        RectLike(0, 0, frameWidth, frameHeight);
    if (base.width <= 0 ||
        base.height <= 0 ||
        box.w <= 0 ||
        box.h <= 0) {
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
    final RectLike base = content ??
        RectLike(0, 0, frameWidth, frameHeight);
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

  /// Catalog row `level` field (falls back to empty).
  static String levelOfRow(Map<String, dynamic> row) =>
      '${row['level'] ?? ''}'.trim();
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

  static TapPlaybackMode parse(String? raw, {TapPlaybackMode fallback = TapPlaybackMode.page}) {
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
