import 'dart:io';

import 'package:common_learn_english/features/words/domain/aewb_book.dart';
import 'package:common_learn_english/features/words/domain/server_syllabus_catalog.dart';
import 'package:common_learn_english/features/words/domain/syllabus_book.dart';
import 'package:flutter_test/flutter_test.dart';

const String _srt = '''
1
00:00:01,000 --> 00:00:03,000
The shrine is hidden in the forest.

2
00:00:03,200 --> 00:00:05,800
The shrine glows at night.
''';

void main() {
  test('sample .aewb parses gloss, phonetic, and a free marketplace stub', () {
    final File sample = File(_samplePath());
    expect(sample.existsSync(), isTrue, reason: sample.path);
    final SyllabusBook book = parseAewb(sample.readAsStringSync());
    expect(book.id, 'sample_shrine');
    expect(book.title, '神庙');
    expect(book.wordCount, 2);
    expect(book.words.first.gloss, '神庙');
    expect(book.words.first.ipa, '/ʃraɪn/');
    expect(book.words.first.example, 'The shrine glows at night.');
    expect(book.marketplace.author, 'acquireenglish');
    expect(book.marketplace.priceCents, 0);
    expect(book.marketplace.hasListPrice, isFalse);
    expect(book.builtin, isFalse);
    expect(book.sourceType, 'manual');
  });

  test('priced stub is stored and does not start a sale', () {
    final SyllabusBook book = parseAewb('''
{
  "format": "aewb",
  "version": 1,
  "id": "hobby_garden",
  "title": "园艺",
  "commerce": {
    "author": "ada",
    "license": "personal",
    "sku": "wb.garden",
    "priceCents": 990,
    "currency": "CNY"
  },
  "words": [{"word": "shovel", "gloss": "铲子"}]
}
''');
    expect(book.marketplace.hasListPrice, isTrue);
    expect(book.marketplace.priceCents, 990);
    expect(book.marketplace.sku, 'wb.garden');
    expect(book.disclaimer, contains('不单本收费'));
    final Map<String, Object?> saved = book.toJson();
    final SyllabusBook again = SyllabusBook.fromJson(saved);
    expect(again.marketplace.author, 'ada');
    expect(again.marketplace.priceCents, 990);
  });

  test('rejects the wrong format version and system book id', () {
    expect(
      () => parseAewb('{"format":"aewb","version":2,"title":"x","words":[{"word":"tree"}]}'),
      throwsA(isA<AewbException>()),
    );
    expect(
      () => parseAewb(
        '{"format":"aewb","version":1,"id":"scene_memory","title":"x","words":[{"word":"tree"}]}',
      ),
      throwsA(isA<AewbException>()),
    );
  });

  test('transcript extraction drops timestamps and function words', () {
    final List<SyllabusWord> words = wordsFromTranscript(_srt);
    expect(
      words.map((SyllabusWord word) => word.word).toList(),
      <String>['shrine', 'forest', 'glows', 'hidden', 'night'],
    );
    expect(words.every((SyllabusWord word) => word.gloss.isEmpty), isTrue);
  });

  test('encode then parse keeps phonetic and commerce', () {
    final SyllabusBook book = parseAewb('''
{
  "format": "aewb",
  "version": 1,
  "id": "round_trip",
  "title": "往返",
  "source": {"type": "creator", "note": "自备"},
  "commerce": {"bookId": "round_trip", "author": "ada", "license": "personal", "priceCents": 0},
  "words": [{"word": "shrine", "gloss": "神庙", "phonetic": "/ʃraɪn/"}]
}
''');
    final SyllabusBook again = parseAewb(encodeAewb(book));
    expect(again.id, 'round_trip');
    expect(again.words.single.ipa, '/ʃraɪn/');
    expect(again.marketplace.author, 'ada');
    expect(again.sourceType, 'creator');
    expect(again.sourceNote, '自备');
  });

  test('file names lose the word-book extension', () {
    expect(importTitleFromFileName('My Game.aewb'), 'My Game');
    expect(importTitleFromFileName(r'C:\lists\ket.csv'), 'ket');
  });

  test('catalog item keeps the marketplace stub', () {
    final ServerSyllabusCatalogItem item = ServerSyllabusCatalogItem.fromJson(
      <String, dynamic>{
        'id': 'sample_shrine',
        'title': '神庙',
        'kind': 'word',
        'examTag': 'IMPORT',
        'disclaimer': '',
        'wordCount': 2,
        'url': 'https://example.test/api/syllabus/books/sample_shrine',
        'marketplace': <String, Object?>{
          'bookId': 'sample_shrine',
          'author': 'ada',
          'license': 'personal',
          'sku': '',
          'priceCents': 0,
          'currency': 'CNY',
          'purchasable': false,
        },
      },
    );
    expect(item.marketplace.author, 'ada');
    expect(item.marketplace.hasListPrice, isFalse);
  });

  test('vocab draft marks deepseek glosses', () {
    final AewbVocabDraft draft = AewbVocabDraft.fromJson(<String, dynamic>{
      'source': 'deepseek',
      'title': '神庙',
      'message': '已用云端模型补上中文释义。',
      'words': <Map<String, String>>[
        <String, String>{'word': 'shrine', 'gloss': '神庙'},
      ],
    });
    expect(draft.usedAi, isTrue);
    expect(draft.words.single.gloss, '神庙');
  });
}

String _samplePath() {
  final List<String> candidates = <String>[
    '../../docs/samples/aewb/shrine.aewb',
    'docs/samples/aewb/shrine.aewb',
  ];
  for (final String path in candidates) {
    if (File(path).existsSync()) return path;
  }
  return candidates.first;
}
