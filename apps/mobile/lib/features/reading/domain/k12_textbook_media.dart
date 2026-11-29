import 'k12_textbook_catalog.dart';

/// ECS-hosted licensed textbook package (PDF + lesson audio).
class K12TextbookLesson {
  const K12TextbookLesson({
    required this.seq,
    required this.unitLabel,
    required this.kind,
    required this.title,
    required this.audioKey,
    required this.audioUrl,
    this.unit,
    this.lesson,
    this.section = '',
    this.sourceName = '',
  });

  final int seq;
  final int? unit;
  final String unitLabel;
  final int? lesson;
  final String kind;
  final String title;
  final String audioKey;
  final String audioUrl;
  final String section;
  final String sourceName;

  String get displayTitle {
    if (kind == 'letters') {
      return 'Letters and Sounds · $title';
    }
    if (lesson != null) {
      return 'Lesson $lesson · $title';
    }
    return title;
  }

  factory K12TextbookLesson.fromJson(Map<String, dynamic> json) =>
      K12TextbookLesson(
        seq: (json['seq'] as num?)?.toInt() ?? 0,
        unit: (json['unit'] as num?)?.toInt(),
        unitLabel: '${json['unit_label'] ?? ''}'.trim(),
        lesson: (json['lesson'] as num?)?.toInt(),
        kind: '${json['kind'] ?? 'lesson'}'.trim(),
        title: '${json['title'] ?? ''}'.trim(),
        audioKey: '${json['audio_key'] ?? ''}'.trim(),
        audioUrl: '${json['audio_url'] ?? ''}'.trim(),
        section: '${json['section'] ?? ''}'.trim(),
        sourceName: '${json['source_name'] ?? ''}'.trim(),
      );
}

class K12TextbookMedia {
  const K12TextbookMedia({
    required this.bookId,
    required this.catalogId,
    required this.title,
    required this.titleZh,
    required this.edition,
    required this.publisher,
    required this.gradeId,
    required this.volume,
    required this.pdfUrl,
    required this.lessons,
    this.level = 'A1',
    this.pageToSeq = const <int, int>{},
    this.seqToStartPage = const <int, int>{},
  });

  final String bookId;
  final String catalogId;
  final String title;
  final String titleZh;
  final String edition;
  final String publisher;
  final String gradeId;
  final String volume;
  final String level;
  final String pdfUrl;
  final List<K12TextbookLesson> lessons;

  /// Optional server-baked PDF page → lesson seq (1-based pages).
  final Map<int, int> pageToSeq;
  final Map<int, int> seqToStartPage;

  String get displayTitle {
    final String zh = titleZh.trim();
    if (zh.isEmpty) return title;
    if (title.trim().isEmpty) return zh;
    return '$title（$zh）';
  }

  factory K12TextbookMedia.fromJson(Map<String, dynamic> json) {
    final List<K12TextbookLesson> lessons = <K12TextbookLesson>[];
    final Object? raw = json['lessons'];
    if (raw is List) {
      for (final Object? row in raw) {
        if (row is Map) {
          lessons.add(
            K12TextbookLesson.fromJson(Map<String, dynamic>.from(row)),
          );
        }
      }
    }
    Map<int, int> readIntMap(Object? value) {
      if (value is! Map) return const <int, int>{};
      final Map<int, int> out = <int, int>{};
      for (final MapEntry<dynamic, dynamic> e in value.entries) {
        final int? k = int.tryParse('${e.key}');
        final int? v = (e.value is num)
            ? (e.value as num).toInt()
            : int.tryParse('${e.value}');
        if (k != null && v != null) out[k] = v;
      }
      return Map<int, int>.unmodifiable(out);
    }

    return K12TextbookMedia(
      bookId: '${json['book_id'] ?? ''}'.trim(),
      catalogId: '${json['catalog_id'] ?? ''}'.trim(),
      title: '${json['title'] ?? ''}'.trim(),
      titleZh: '${json['title_zh'] ?? ''}'.trim(),
      edition: '${json['edition'] ?? ''}'.trim(),
      publisher: '${json['publisher'] ?? ''}'.trim(),
      gradeId: '${json['grade_id'] ?? ''}'.trim(),
      volume: '${json['volume'] ?? ''}'.trim(),
      level: '${json['level'] ?? 'A1'}'.trim(),
      pdfUrl: '${json['pdf_url'] ?? ''}'.trim(),
      lessons: List<K12TextbookLesson>.unmodifiable(lessons),
      pageToSeq: readIntMap(json['page_to_seq'] ?? json['pageToSeq']),
      seqToStartPage:
          readIntMap(json['seq_to_start_page'] ?? json['seqToStartPage']),
    );
  }
}

/// Stable ECS book_id for a catalog shelf entry, e.g. beijing-g4-b.
String? k12TextbookMediaBookId(String catalogId) {
  // k12-textbook:beijing:k12_g4:b → beijing-g4-b
  // k12-textbook:pep-y3-wuxin:k12_g3:a → pep-y3-wuxin-g3-a
  final List<String> parts = catalogId.split(':');
  if (parts.length < 4 || parts.first != 'k12-textbook') return null;
  final String edition = parts[1].trim();
  final String grade = parts[2].trim(); // k12_g4
  final String volume = parts[3].trim(); // a|b|full
  if (edition.isEmpty || grade.isEmpty || volume.isEmpty) return null;
  final String gradeShort = grade.replaceFirst(RegExp(r'^k12_'), '');
  return '$edition-$gradeShort-$volume';
}

/// Build a shelf tile from an ECS `/api/reading/textbooks` row.
K12TextbookEntry? k12TextbookEntryFromMediaRow(Map<String, dynamic> row) {
  final String catalogId = '${row['catalog_id'] ?? ''}'.trim();
  final String gradeId = '${row['grade_id'] ?? ''}'.trim();
  if (catalogId.isEmpty || gradeId.isEmpty) return null;
  final K12TextbookStage? stage = k12TextbookStageForGradeId(gradeId);
  if (stage == null) return null;
  final String titleZh = '${row['title_zh'] ?? ''}'.trim();
  final String title = '${row['title'] ?? ''}'.trim();
  return K12TextbookEntry(
    id: catalogId,
    gradeId: gradeId,
    stage: stage,
    title: title.isEmpty ? (titleZh.isEmpty ? catalogId : titleZh) : title,
    titleZh: titleZh,
    edition: '${row['edition'] ?? ''}'.trim(),
    volume: '${row['volume'] ?? ''}'.trim(),
    publisher: '${row['publisher'] ?? ''}'.trim(),
    level: '${row['level'] ?? 'A1'}'.trim(),
    coverUrl: '${row['cover_url'] ?? ''}'.trim(),
    hasMedia: true,
  );
}

/// Shelf for one grade.
///
/// K12 grades: **only** ECS-ready books (no blank placeholders).
/// Curriculum (新概念): always show the bundled local catalog; overlay ECS
/// media rows when a licensed pack exists (`has_media` / cover / PDF).
List<K12TextbookEntry> mergeK12TextbookShelf({
  required String gradeId,
  required List<K12TextbookEntry> local,
  required List<Map<String, dynamic>> mediaRows,
}) {
  final Map<String, K12TextbookEntry> byId = <String, K12TextbookEntry>{};
  final bool curriculumShelf =
      gradeId == 'nce' ||
      local.any((K12TextbookEntry e) => e.stage == K12TextbookStage.curriculum);

  if (curriculumShelf) {
    for (final K12TextbookEntry entry in local) {
      if (entry.gradeId == gradeId) {
        byId[entry.id] = entry;
      }
    }
  }

  for (final Map<String, dynamic> row in mediaRows) {
    if ('${row['grade_id'] ?? ''}'.trim() != gradeId) continue;
    // Metadata-only curriculum rows from the API must not pretend to be
    // licensed PDF/audio packs.
    if (curriculumShelf && row['has_media'] == false) {
      continue;
    }
    final K12TextbookEntry? fromMedia = k12TextbookEntryFromMediaRow(row);
    if (fromMedia != null) {
      byId[fromMedia.id] = fromMedia;
    }
  }
  final List<K12TextbookEntry> out = byId.values.toList(growable: false);
  out.sort((K12TextbookEntry a, K12TextbookEntry b) {
    final int editionCmp = a.edition.compareTo(b.edition);
    if (editionCmp != 0) return editionCmp;
    return a.volume.compareTo(b.volume);
  });
  return out;
}
