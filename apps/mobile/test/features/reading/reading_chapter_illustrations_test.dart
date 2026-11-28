import 'package:flutter_test/flutter_test.dart';

import 'package:common_learn_english/features/reading/domain/reading_chapter_illustrations.dart';

void main() {
  group('parseReadingChapterIndex', () {
    test('parses roman and arabic chapter headings', () {
      expect(
        parseReadingChapterIndex('Chapter I\n\nDorothy lived in Kansas.'),
        1,
      );
      expect(
        parseReadingChapterIndex('CHAPTER XII\n\nThe trial.'),
        12,
      );
      expect(
        parseReadingChapterIndex('Chapter 3\n\nSomething'),
        3,
      );
      expect(parseReadingChapterIndex('No heading here'), isNull);
    });

    test('chapterIndexByPage carries chapter across continuation pages', () {
      final List<String> pages = <String>[
        'Chapter I\n\nStart.',
        'Still in chapter one without a new heading.',
        'Chapter II\n\nNext.',
      ];
      expect(
        chapterIndexByPage(pages),
        <int?>[1, 1, 2],
      );
    });
  });
}