/// One line from `POST /api/learning/photo-coach`.
class PhotoCoachLine {
  const PhotoCoachLine({
    required this.word,
    required this.en,
    this.zh = '',
    this.ask = '',
    this.origin = '',
    this.qualityStatus = '',
  });

  final String word;
  final String en;
  final String zh;
  final String ask;
  final String origin;
  final String qualityStatus;

  static PhotoCoachLine? parse(Map<dynamic, dynamic> row) {
    final String en = '${row['en'] ?? ''}'.trim();
    final String word = '${row['word'] ?? ''}'.trim();
    if (en.isEmpty || word.isEmpty) return null;
    final String status = '${row['quality_status'] ?? ''}'.trim();
    final String origin = '${row['origin'] ?? ''}'.trim();
    if (origin == 'llm' && status != 'ai_reviewed') return null;
    return PhotoCoachLine(
      word: word,
      en: en,
      zh: '${row['zh'] ?? ''}'.trim(),
      ask: '${row['ask'] ?? ''}'.trim(),
      origin: origin,
      qualityStatus: status,
    );
  }

  static List<PhotoCoachLine> parseList(Object? body) {
    if (body is! Map) return const <PhotoCoachLine>[];
    final Object? raw = body['items'];
    if (raw is! List) return const <PhotoCoachLine>[];
    return raw
        .whereType<Map<dynamic, dynamic>>()
        .map(parse)
        .whereType<PhotoCoachLine>()
        .toList(growable: false);
  }

  /// What the teacher says first. Chinese coaches hear the short gloss, then English.
  static String spokenLine(
    List<PhotoCoachLine> lines, {
    required bool speaksChinese,
  }) {
    if (lines.isEmpty) return '';
    final PhotoCoachLine line = lines.first;
    if (!speaksChinese || line.zh.isEmpty) return line.en;
    return '${line.zh} ${line.en}';
  }
}
