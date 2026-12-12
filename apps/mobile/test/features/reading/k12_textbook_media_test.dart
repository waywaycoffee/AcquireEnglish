import 'package:common_learn_english/features/reading/domain/k12_textbook_catalog.dart';
import 'package:common_learn_english/features/reading/domain/k12_textbook_media.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('catalog id maps to ECS book id', () {
    expect(
      k12TextbookMediaBookId('k12-textbook:beijing:k12_g4:b'),
      'beijing-g4-b',
    );
    expect(
      k12TextbookMediaBookId('k12-textbook:pep-y3-wuxin:k12_g3:a'),
      'pep-y3-wuxin-g3-a',
    );
    expect(k12TextbookMediaBookId('bad'), isNull);
  });

  test('merge keeps only ECS-ready books and drops placeholders', () {
    final List<K12TextbookEntry> local = k12TextbooksForGrade('k12_g3');
    expect(local, isNotEmpty);
    final List<K12TextbookEntry> empty = mergeK12TextbookShelf(
      gradeId: 'k12_g3',
      local: local,
      mediaRows: const <Map<String, dynamic>>[],
    );
    expect(empty, isEmpty);

    final List<K12TextbookEntry> merged = mergeK12TextbookShelf(
      gradeId: 'k12_g3',
      local: local,
      mediaRows: <Map<String, dynamic>>[
        <String, dynamic>{
          'book_id': 'pep-y3-wuxin-g3-a',
          'catalog_id': 'k12-textbook:pep-y3-wuxin:k12_g3:a',
          'grade_id': 'k12_g3',
          'title': 'English · 三年级 上册',
          'title_zh': '英语 三年级 上册',
          'edition': '人教版 PEP',
          'publisher': '人民教育出版社',
          'volume': '上册',
          'level': 'A1',
          'cover_url':
              'https://example.com/media/reading/k12/pep-y3-wuxin-g3-a/cover.jpg',
        },
      ],
    );
    expect(merged, hasLength(1));
    expect(merged.single.id, 'k12-textbook:pep-y3-wuxin:k12_g3:a');
    expect(merged.single.hasMedia, isTrue);
    expect(merged.single.coverUrl, contains('cover.jpg'));
  });

  test('curriculum NCE shelf keeps bundled books without ECS media', () {
    final List<K12TextbookEntry> local = k12TextbooksForGrade('nce');
    expect(local, hasLength(4));
    final List<K12TextbookEntry> merged = mergeK12TextbookShelf(
      gradeId: 'nce',
      local: local,
      mediaRows: const <Map<String, dynamic>>[],
    );
    expect(merged, hasLength(4));
    expect(merged.every((K12TextbookEntry e) => !e.hasMedia), isTrue);

    final List<K12TextbookEntry> ignoreMetaOnly = mergeK12TextbookShelf(
      gradeId: 'nce',
      local: local,
      mediaRows: <Map<String, dynamic>>[
        <String, dynamic>{
          'book_id': 'nce-book1',
          'catalog_id': 'k12-textbook:nce:nce:book1',
          'grade_id': 'nce',
          'has_media': false,
          'title_zh': '新概念英语 第一册',
        },
      ],
    );
    expect(ignoreMetaOnly, hasLength(4));
    expect(ignoreMetaOnly.first.hasMedia, isFalse);
  });

  test('lesson display title prefers lesson number', () {
    const K12TextbookLesson lesson = K12TextbookLesson(
      seq: 1,
      unit: 1,
      unitLabel: 'Unit One',
      lesson: 1,
      kind: 'lesson',
      title: "What's Your Hobby",
      audioKey: '01',
      audioUrl: 'https://example.com/01.mp3',
    );
    expect(lesson.displayTitle, "Lesson 1 · What's Your Hobby");
  });

  test('parses server page_to_seq maps', () {
    final K12TextbookMedia book = K12TextbookMedia.fromJson(
      <String, dynamic>{
        'book_id': 'pep-demo',
        'catalog_id': 'k12-textbook:pep:k12_g3:a',
        'title': 'Demo',
        'title_zh': '演示',
        'edition': '人教版 PEP',
        'publisher': '人民教育出版社',
        'grade_id': 'k12_g3',
        'volume': '上册',
        'pdf_url': 'https://example.com/book.pdf',
        'page_to_seq': <String, int>{'1': 1, '8': 2},
        'seq_to_start_page': <String, int>{'1': 1, '2': 8},
        'lessons': <Map<String, dynamic>>[
          <String, dynamic>{
            'seq': 1,
            'unit': 1,
            'unit_label': 'Unit 1',
            'kind': 'lesson',
            'title': 'Listen and chant',
            'audio_key': 'u01',
            'audio_url': 'https://example.com/1.mp3',
          },
        ],
      },
    );
    expect(book.pageToSeq[8], 2);
    expect(book.seqToStartPage[2], 8);
  });
}
