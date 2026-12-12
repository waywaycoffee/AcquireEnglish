import 'dart:convert';

import 'package:flutter/services.dart';

/// Bundled lesson titles / hasText flags from authorized NCE ingest.
class NceLessonTitle {
  const NceLessonTitle({
    required this.lesson,
    required this.title,
    required this.titleZh,
    required this.hasText,
    required this.unit,
  });

  final int lesson;
  final String title;
  final String titleZh;
  final bool hasText;
  final int unit;

  String get displayTitle {
    final String en = title.trim();
    final String zh = titleZh.trim();
    if (en.isEmpty && zh.isEmpty) return 'Lesson $lesson';
    if (zh.isEmpty) return en.startsWith('Lesson') ? en : 'Lesson $lesson · $en';
    if (en.isEmpty || en == 'Lesson $lesson') return 'Lesson $lesson · $zh';
    return 'Lesson $lesson · $en · $zh';
  }
}

class NceLessonTitleIndex {
  NceLessonTitleIndex(this._byBook);

  final Map<int, Map<int, NceLessonTitle>> _byBook;

  static NceLessonTitleIndex empty() => NceLessonTitleIndex(<int, Map<int, NceLessonTitle>>{});

  NceLessonTitle? of(int book, int lesson) => _byBook[book]?[lesson];

  Map<int, NceLessonTitle> book(int bookNumber) =>
      _byBook[bookNumber] ?? const <int, NceLessonTitle>{};

  int withTextCount(int bookNumber) =>
      book(bookNumber).values.where((NceLessonTitle t) => t.hasText).length;
}

NceLessonTitleIndex? _cached;

Future<NceLessonTitleIndex> loadNceLessonTitleIndex() async {
  if (_cached != null) return _cached!;
  try {
    final String raw = await rootBundle.loadString(
      'assets/curriculum/nce_lesson_titles.json',
    );
    final Object? decoded = jsonDecode(raw);
    if (decoded is! Map) {
      _cached = NceLessonTitleIndex.empty();
      return _cached!;
    }
    final Object? books = decoded['books'];
    final Map<int, Map<int, NceLessonTitle>> byBook =
        <int, Map<int, NceLessonTitle>>{};
    if (books is Map) {
      books.forEach((Object? key, Object? value) {
        final int bookNum = int.tryParse('$key') ?? 0;
        if (bookNum < 1 || value is! List) return;
        final Map<int, NceLessonTitle> lessons = <int, NceLessonTitle>{};
        for (final Object? row in value) {
          if (row is! Map) continue;
          final int lesson = int.tryParse('${row['lesson']}') ?? 0;
          if (lesson < 1) continue;
          lessons[lesson] = NceLessonTitle(
            lesson: lesson,
            title: '${row['title'] ?? ''}',
            titleZh: '${row['titleZh'] ?? ''}',
            hasText: row['hasText'] == true,
            unit: int.tryParse('${row['unit']}') ?? 1,
          );
        }
        byBook[bookNum] = lessons;
      });
    }
    _cached = NceLessonTitleIndex(byBook);
  } catch (_) {
    _cached = NceLessonTitleIndex.empty();
  }
  return _cached!;
}
