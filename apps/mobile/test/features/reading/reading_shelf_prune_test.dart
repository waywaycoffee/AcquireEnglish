import 'package:common_learn_english/features/reading/data/reading_catalog.dart';
import 'package:common_learn_english/features/reading/data/reading_continuous_tts.dart';
import 'package:common_learn_english/features/reading/data/reading_home_taxonomy.dart';
import 'package:common_learn_english/features/reading/domain/reading_doc.dart';
import 'package:common_learn_english/features/reading/domain/reading_shelf_prune.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('drops starter seeds but keeps Oz and Harry Potter', () {
    final List<ReadingDoc> docs = <ReadingDoc>[
      const ReadingDoc(
        id: 'starter-first-morning',
        title: 'A Quiet Morning',
        plainText: 'hello',
        sourceType: ReadingSourceType.catalog,
      ),
      const ReadingDoc(
        id: 'course-seed-quiet-morning',
        title: '体验课 · A Quiet Morning',
        plainText: 'hello',
        sourceType: ReadingSourceType.catalog,
      ),
      ReadingDoc(
        id: kDefaultWizardOfOzEntry.stableDocId,
        title: 'The Wonderful Wizard of Oz',
        titleZh: '绿野仙踪',
        plainText: 'Dorothy',
        sourceType: ReadingSourceType.catalog,
      ),
      const ReadingDoc(
        id: 'ebook-harry-potter-01',
        title: '哈利·波特与魔法石',
        plainText: 'harry',
        sourceType: ReadingSourceType.import,
      ),
    ];
    final List<ReadingDoc> kept = prunePersonalReadingShelf(docs);
    expect(kept.map((ReadingDoc d) => d.id), <String>[
      kDefaultWizardOfOzEntry.stableDocId,
      'ebook-harry-potter-01',
    ]);
    expect(isGeneratedTestReadingDoc(docs.first), isTrue);
  });

  test('drops test-ingest ultra-short ebooks but keeps long lit2go novels', () {
    final List<ReadingDoc> docs = <ReadingDoc>[
      const ReadingDoc(
        id: 'ebook-freekids-10',
        title: 'The Fool and The Wise',
        plainText: 'once upon a time',
        sourceType: ReadingSourceType.catalog,
      ),
      const ReadingDoc(
        id: 'ebook-newsinlevels-01',
        title: 'Why you forget English words',
        plainText: 'short news',
        sourceType: ReadingSourceType.catalog,
      ),
      const ReadingDoc(
        id: 'ebook-lit2go-11',
        title: 'A Visit from St. Nicholas',
        plainText: 'Twas the night',
        sourceType: ReadingSourceType.catalog,
      ),
      ReadingDoc(
        id: 'ebook-lit2go-09',
        title: 'A Tale of Two Cities',
        plainText: List<String>.filled(9000, 'word').join(' '),
        sourceType: ReadingSourceType.catalog,
      ),
      const ReadingDoc(
        id: 'ebook-harry-potter-07',
        title: '哈利·波特与死亡圣器',
        plainText: 'harry',
        sourceType: ReadingSourceType.catalog,
      ),
    ];
    final List<ReadingDoc> kept = prunePersonalReadingShelf(docs);
    expect(kept.map((ReadingDoc d) => d.id), <String>[
      'ebook-lit2go-09',
      'ebook-harry-potter-07',
    ]);
  });

  test('finished novel packs are marked as already dubbed', () {
    expect(readingDocHasAudiobook('ebook-harry-potter-04'), isTrue);
    expect(readingDocHasAudiobook('ebook-harry-potter-07'), isTrue);
    expect(
      readingDocHasAudiobook('se:l-frank-baum/the-wonderful-wizard-of-oz'),
      isTrue,
    );
    expect(
      readingDocHasAudiobook(
        'se:mark-twain/the-adventures-of-huckleberry-finn',
      ),
      isTrue,
    );
    expect(readingDocHasAudiobook('ebook-se-classics-02'), isFalse);
    expect(readingDocHasAudiobook('ebook-freekids-01'), isFalse);
    expect(
      readingAudiobookPackDocId(kDefaultWizardOfOzEntry.stableDocId),
      'se:l-frank-baum/the-wonderful-wizard-of-oz',
    );
    expect(
      readingSharedPackRelativePath(
        docId: readingAudiobookPackDocId(kDefaultWizardOfOzEntry.stableDocId),
        voice: 'longanfengyue',
        pageIndex: 0,
      ),
      'media/reading/packs/se-l-frank-baum-the-wonderful-wizard-of-oz/longanfengyue/page-0.json',
    );
    expect(
      kContemporaryNovelEntries.map((ReadingCatalogEntry e) => e.id),
      containsAll(<String>[
        'ebook-harry-potter-01',
        'ebook-harry-potter-07',
      ]),
    );
  });
}
