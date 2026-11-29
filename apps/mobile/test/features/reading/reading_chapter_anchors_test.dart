import 'package:common_learn_english/features/reading/domain/reading_chapter_anchors.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('finds preface and chapters on their own lines', () {
    const String text = '''
Preface
A note from the author.

Chapter 1
The boy who lived.

Chapter 2
The vanishing glass.
''';
    final List<ReadingChapterAnchor> anchors = readingChapterAnchors(text);
    expect(anchors.map((ReadingChapterAnchor a) => a.title), <String>[
      'Preface',
      'Chapter 1',
      'Chapter 2',
    ]);
    expect(anchors.first.isFrontMatter, isTrue);
    expect(readingBodyStartOffset(text), anchors[1].charOffset);
  });

  test('finds chapter at the start of a collapsed epub paragraph', () {
    const String text =
        'Preface This edition keeps the original wording.\n\n'
        'Chapter 1 The boy who lived under the stairs for ten years.\n\n'
        'Chapter 2 The vanishing glass surprised everyone in the room.';
    final List<ReadingChapterAnchor> anchors = readingChapterAnchors(text);
    expect(anchors.first.isFrontMatter, isTrue);
    expect(anchors[1].title, startsWith('Chapter 1'));
    expect(readingBodyStartOffset(text), anchors[1].charOffset);
    expect(text.substring(anchors[1].charOffset), startsWith('Chapter 1'));
  });
}
