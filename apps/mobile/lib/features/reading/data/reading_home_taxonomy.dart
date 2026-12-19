import 'reading_catalog.dart';
import 'reading_china_copyright.dart';

/// Doc ids that already have a finished ECS TTS pack (one voice is enough).
const Set<String> kReadingAudioReadyDocIds = <String>{
  'catalog_00e44c299d02edf8',
  'catalog_400aaea940af82d2',
  'se-l-frank-baum-the-wonderful-wizard-of-oz',
  'ebook-se-classics-01',
  'ebook-se-classics-06',
  'ebook-harry-potter-01',
  'ebook-harry-potter-02',
  'ebook-harry-potter-03',
  'ebook-harry-potter-04',
  'ebook-harry-potter-05',
  'ebook-harry-potter-06',
  'ebook-harry-potter-07',
};

/// Shelf label for a book whose narration pack is already on ECS.
const String kReadingAudiobookBadge = '已有配音';

bool readingDocHasAudiobook(String docId) {
  final String id = docId.trim().toLowerCase();
  if (kReadingAudioReadyDocIds.contains(docId) ||
      kReadingAudioReadyDocIds.contains(id)) {
    return true;
  }
  if (RegExp(r'^ebook-harry-potter-0[1-7]$').hasMatch(id)) return true;
  return id.contains('wizard-of-oz') || id.contains('huckleberry-finn');
}

/// Shelf doc id → doc id that owns the finished ECS speech packs.
///
/// 绿野仙踪 is stored on device as `catalog_00e44c299d02edf8`, while the
/// ready packs were written under the Standard Ebooks id.
const Map<String, String> kReadingAudiobookPackDocIds = <String, String>{
  'catalog_00e44c299d02edf8': 'se:l-frank-baum/the-wonderful-wizard-of-oz',
};

String readingAudiobookPackDocId(String docId) {
  final String id = docId.trim();
  return kReadingAudiobookPackDocIds[id] ??
      kReadingAudiobookPackDocIds[id.toLowerCase()] ??
      id;
}

ReadingCatalogEntry featuredEntryFromSpec(
  ({String path, String title, String titleZh, String author}) book,
) {
  return ReadingCatalogEntry(
    id: 'se:${book.path}',
    title: book.title,
    titleZh: book.titleZh,
    kind: ReadingCatalogEntryKind.ebook,
    subtitle: book.author,
    path: book.path,
    level: 'B1',
    externalUrl: 'https://standardebooks.org/ebooks/${book.path}',
  );
}

List<({String path, String title, String titleZh, String author})>
allFeaturedStandardEbooks() => kStandardEbooksFeatured;

List<ReadingCatalogEntry> featuredEntriesForGenre(String genre) {
  final Set<String> paths = switch (genre) {
    'fantasy' => <String>{
      'l-frank-baum/the-wonderful-wizard-of-oz',
      'lewis-carroll/alices-adventures-in-wonderland',
      'jonathan-swift/gullivers-travels',
      'jules-verne/twenty-thousand-leagues-under-the-seas',
      'h-g-wells/the-war-of-the-worlds',
    },
    'adventure' => <String>{
      'robert-louis-stevenson/treasure-island',
      'mark-twain/the-adventures-of-huckleberry-finn',
      'herman-melville/moby-dick',
      'jack-london/the-call-of-the-wild',
      'jules-verne/twenty-thousand-leagues-under-the-seas',
    },
    'mystery' => <String>{
      'arthur-conan-doyle/the-adventures-of-sherlock-holmes',
      'bram-stoker/dracula',
      'mary-shelley/frankenstein',
      'oscar-wilde/the-picture-of-dorian-gray',
    },
    'romance' => <String>{
      'jane-austen/pride-and-prejudice',
      'charlotte-bronte/jane-eyre',
      'louisa-may-alcott/little-women',
      'charles-dickens/a-christmas-carol',
    },
    _ => <String>{},
  };
  return <ReadingCatalogEntry>[
    for (final ({String path, String title, String titleZh, String author})
        book
        in allFeaturedStandardEbooks())
      if (paths.contains(book.path) &&
          isChinaPublicDomainStandardEbook(
            path: book.path,
            author: book.author,
            title: book.title,
          ))
        featuredEntryFromSpec(book),
  ];
}

/// Hardcoded audiobook shelf cards (open/download like catalog ebooks).
final List<ReadingCatalogEntry> kAudiobookCatalogEntries =
    <ReadingCatalogEntry>[
      ReadingCatalogEntry(
        id: kDefaultWizardOfOzEntry.id,
        title: kDefaultWizardOfOzEntry.title,
        titleZh: kDefaultWizardOfOzEntry.titleZh,
        kind: ReadingCatalogEntryKind.ebook,
        subtitle: 'L. Frank Baum · 云端有声',
        level: '有声',
        path: kDefaultWizardOfOzEntry.path,
        externalUrl: kDefaultWizardOfOzEntry.externalUrl,
      ),
      for (final ReadingCatalogEntry book in kContemporaryNovelEntries)
        ReadingCatalogEntry(
          id: book.id,
          title: book.title,
          titleZh: book.titleZh,
          kind: ReadingCatalogEntryKind.ebook,
          subtitle: 'J. K. Rowling · 已有配音',
          level: '有声',
          path: book.path,
        ),
    ];

/// Discover rails in PRD order (`docs/product/reading-home-categories.md`).
/// Each rail maps onto sources that already exist — no empty placeholder
/// books. 社区热读 is intentionally not built yet.
enum ReadingDiscoverRail {
  iPlus1('刚好 i+1', '按你的词汇水平挑的适读文'),
  serialToday('今日片', '在追的长篇 · 每天读一片'),
  dailyArticle('每日一文', '每日精选分级短文'),
  classics('名著精读', '长篇按日更切片连载'),
  stories('故事 / 童话', '绘本、杂志阅读、儿童故事与当代小说'),
  news('新闻 / 时文', '分级新闻 · VOA · BBC'),
  exam('考试阅读', '中高考 · 四六级阅读篇'),
  audio('有声读物', '带朗读的书'),
  k12('K12 教材精选', '课本配套短篇与教材');

  const ReadingDiscoverRail(this.title, this.subtitle);

  final String title;
  final String subtitle;
}

/// Daily-rotating window over [entries] so a fixed pool still feels fresh.
/// Deterministic per calendar day; never invents items.
List<T> rotateDaily<T>(List<T> entries, {int take = 6, DateTime? now}) {
  if (entries.length <= take) return List<T>.of(entries);
  final DateTime d = now ?? DateTime.now();
  final int dayOfYear = d.difference(DateTime(d.year)).inDays;
  final int start = (dayOfYear * 3) % entries.length;
  return <T>[
    for (int i = 0; i < take; i++) entries[(start + i) % entries.length],
  ];
}
