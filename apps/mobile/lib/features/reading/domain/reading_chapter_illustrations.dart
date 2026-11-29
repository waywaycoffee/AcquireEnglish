/// ECS-hosted chapter illustrations for long-form reading (never in the APK).
class ReadingChapterIllustration {
  const ReadingChapterIllustration({
    required this.chapterIndex,
    required this.chapterTitle,
    required this.imageUrl,
    this.caption = '',
    this.attribution = '',
  });

  final int chapterIndex;
  final String chapterTitle;
  final String imageUrl;
  final String caption;
  final String attribution;

  factory ReadingChapterIllustration.fromJson(Map<String, dynamic> json) {
    return ReadingChapterIllustration(
      chapterIndex: (json['chapter_index'] as num?)?.toInt() ?? 0,
      chapterTitle: (json['chapter_title'] as String?) ?? '',
      imageUrl: (json['image_url'] as String?) ?? '',
      caption: (json['caption'] as String?) ?? '',
      attribution: (json['attribution'] as String?) ?? '',
    );
  }
}

class ReadingChapterIllustrationManifest {
  const ReadingChapterIllustrationManifest({
    required this.docId,
    required this.chapters,
    this.title = '',
    this.license = '',
  });

  final String docId;
  final String title;
  final String license;
  final List<ReadingChapterIllustration> chapters;

  static final ReadingChapterIllustrationManifest empty =
      ReadingChapterIllustrationManifest(docId: '', chapters: const []);

  factory ReadingChapterIllustrationManifest.fromJson(Map<String, dynamic> json) {
    final List<ReadingChapterIllustration> chapters = <ReadingChapterIllustration>[];
    final Object? raw = json['chapters'];
    if (raw is List) {
      for (final Object? item in raw) {
        if (item is Map<String, dynamic>) {
          final ReadingChapterIllustration ch =
              ReadingChapterIllustration.fromJson(item);
          if (ch.chapterIndex > 0 && ch.imageUrl.trim().isNotEmpty) {
            chapters.add(ch);
          }
        } else if (item is Map) {
          final ReadingChapterIllustration ch =
              ReadingChapterIllustration.fromJson(Map<String, dynamic>.from(item));
          if (ch.chapterIndex > 0 && ch.imageUrl.trim().isNotEmpty) {
            chapters.add(ch);
          }
        }
      }
    }
    return ReadingChapterIllustrationManifest(
      docId: (json['doc_id'] as String?) ?? '',
      title: (json['title'] as String?) ?? '',
      license: (json['license'] as String?) ?? '',
      chapters: List<ReadingChapterIllustration>.unmodifiable(chapters),
    );
  }

  ReadingChapterIllustration? forChapterIndex(int? index) {
    if (index == null || index < 1) return null;
    for (final ReadingChapterIllustration ch in chapters) {
      if (ch.chapterIndex == index) return ch;
    }
    return null;
  }
}

const Map<String, int> _romanValues = <String, int>{
  'i': 1,
  'v': 5,
  'x': 10,
  'l': 50,
  'c': 100,
  'd': 500,
  'm': 1000,
};

int? parseRomanNumeral(String raw) {
  final String text = raw.trim().toLowerCase();
  if (text.isEmpty) return null;
  int total = 0;
  int prev = 0;
  for (int i = text.length - 1; i >= 0; i--) {
    final int? val = _romanValues[text[i]];
    if (val == null) return null;
    if (val < prev) {
      total -= val;
    } else {
      total += val;
      prev = val;
    }
  }
  return total > 0 ? total : null;
}

/// Detect chapter index from the start of a reader page (Standard Ebooks / Gutenberg).
int? parseReadingChapterIndex(String text) {
  final String trimmed = text.trimLeft();
  if (trimmed.isEmpty) return null;
  // Dart rejects (?im) inline flags ("Invalid group"). Flags belong on the constructor.
  final RegExp re = RegExp(
    r'^(chapter|chapitre)\s+([IVXLCDM]+|\d+)\b',
    caseSensitive: false,
    multiLine: true,
  );
  final RegExpMatch? m = re.firstMatch(trimmed);
  if (m == null) return null;
  final String token = (m.group(2) ?? '').trim();
  if (token.isEmpty) return null;
  final int? digits = int.tryParse(token);
  if (digits != null && digits > 0) return digits;
  return parseRomanNumeral(token);
}

/// Map each split reader page to the active chapter index (carry forward).
List<int?> chapterIndexByPage(List<String> pages) {
  int? current;
  final List<int?> out = <int?>[];
  for (final String page in pages) {
    final int? detected = parseReadingChapterIndex(page);
    if (detected != null) current = detected;
    out.add(current);
  }
  return out;
}