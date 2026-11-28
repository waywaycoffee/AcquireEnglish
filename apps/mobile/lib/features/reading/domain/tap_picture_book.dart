/// TapBook-format picture book served from ECS (/api/reading/tapbooks).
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
      audioUrl:
          '${json['audio_url'] ?? json['audio'] ?? ''}'.trim(),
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
    this.englishAudioUrl = '',
    this.chineseAudioUrl = '',
  });

  final int index;
  final String imageUrl;
  final String enText;
  final String zhText;
  final List<TapPictureWord> words;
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

/// Normalized [0,1] box expanded to at least [minSize] logical pixels (TapBook parity).
class TapHotspotGeometry {
  TapHotspotGeometry._();

  static const double minTouchTarget = 44;

  static RectLike targetRect({
    required TapWordBox box,
    required double frameWidth,
    required double frameHeight,
    double minSize = minTouchTarget,
  }) {
    if (frameWidth <= 0 ||
        frameHeight <= 0 ||
        box.w <= 0 ||
        box.h <= 0) {
      return RectLike.zero;
    }
    final double wordLeft = box.x * frameWidth;
    final double wordTop = box.y * frameHeight;
    final double wordWidth = box.w * frameWidth;
    final double wordHeight = box.h * frameHeight;
    final double targetWidth = wordWidth < minSize
        ? (wordWidth < frameWidth ? minSize : frameWidth)
        : wordWidth;
    final double targetHeight = wordHeight < minSize
        ? (wordHeight < frameHeight ? minSize : frameHeight)
        : wordHeight;
    final double centerX = wordLeft + wordWidth / 2;
    final double centerY = wordTop + wordHeight / 2;
    double left = centerX - targetWidth / 2;
    double top = centerY - targetHeight / 2;
    left = left.clamp(0, frameWidth - targetWidth);
    top = top.clamp(0, frameHeight - targetHeight);
    return RectLike(left, top, targetWidth, targetHeight);
  }

  static TapPictureWord? wordAtPoint({
    required List<TapPictureWord> words,
    required OffsetLike point,
    required double frameWidth,
    required double frameHeight,
  }) {
    TapPictureWord? nearest;
    double nearestDistance = double.infinity;
    for (final TapPictureWord word in words) {
      final RectLike rect = targetRect(
        box: word.box,
        frameWidth: frameWidth,
        frameHeight: frameHeight,
      );
      if (!rect.contains(point)) continue;
      final double cx = rect.left + rect.width / 2;
      final double cy = rect.top + rect.height / 2;
      final double d =
          (point.dx - cx) * (point.dx - cx) + (point.dy - cy) * (point.dy - cy);
      if (d < nearestDistance) {
        nearest = word;
        nearestDistance = d;
      }
    }
    return nearest;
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