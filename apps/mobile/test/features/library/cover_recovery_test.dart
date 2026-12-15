import 'package:common_learn_english/features/import_course/domain/bilibili_import.dart';
import 'package:common_learn_english/features/library/presentation/widgets/cover_recovery.dart';
import 'package:common_learn_english/features/library/presentation/widgets/library_course_poster.dart';
import 'package:common_learn_english/features/library/data/authorized_cover_paths.dart';
import 'package:common_learn_english/features/reading/presentation/reading_vocab_lists_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('restore unique catalog casing without guessing ambiguous IDs', () {
    addTearDown(() => BilibiliImport.indexCatalogIds(const <String>[]));
    const String stale = 'https://www.bilibili.com/video/BV1AW4M1K7QU?p=2';
    expect(BilibiliImport.extractIds(stale)?['bvid'], 'BV1Aw4m1k7qU');
    expect(
      BilibiliImport.watchUrl(bvid: 'BV1AW4M1K7QU', page: 2),
      contains('BV1Aw4m1k7qU?p=2'),
    );
    BilibiliImport.indexCatalogIds(['BV1aB2345678']);
    expect(BilibiliImport.canonicalBvid('BV1AB2345678'), 'BV1aB2345678');
    BilibiliImport.indexCatalogIds(['BV1aB2345678', 'BV1Ab2345678']);
    expect(BilibiliImport.canonicalBvid('BV1AB2345678'), 'BV1AB2345678');
  });
  test('official courses and their episodes resolve the original artwork', () {
    for (final String id in [
      'british_ipa_bbc',
      'american_ipa_20',
      'phonics_nessy',
    ]) {
      expect(seriesPoster(id), startsWith('https://'));
      expect(seriesPoster('$id-02'), seriesPoster(id));
    }
    expect(seriesPoster('custom'), isEmpty);
  });
  test('only local video paths are eligible for native decoding', () async {
    for (final String path in [
      'https://example.invalid/demo.mp4',
      '/media/video/a.mp4',
      '/api/content/media/file',
      'assets/demo.mp4',
      'file:///bad%00path',
    ]) {
      expect(await localVideoPoster(path), isNull);
    }
  });
  test('authorized channels can recover missing covers', () {
    expect(
      authorizedFeedCover(id: 'authorized-bob-abcdefghijk', coverUrl: ''),
      contains('frame-cover'),
    );
  });
  testWidgets('empty and missing covers display the correct title on reuse', (
    WidgetTester tester,
  ) async {
    for (final String title in ['家庭日常', '英语学习 · 今天一起去超市']) {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(
              width: 96,
              height: 54,
              child: LibraryCoursePoster(
                title: title,
                path: 'assets/img/app_icon.png',
                alternatives: const ['missing.jpg'],
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
        ),
      );
      expect(find.text(title), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });
  test('pasted and CSV lists normalize case and deduplicate', () {
    expect(parseReadingWords('\ufeffApple,APPLE\r\n"pear"；fruit 42 中文'), {
      'apple',
      'pear',
      'fruit',
    });
  });
}
