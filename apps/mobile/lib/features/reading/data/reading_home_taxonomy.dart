import 'reading_catalog.dart';
import 'reading_china_copyright.dart';

/// Doc ids that already have substantial ECS TTS packs (有声书).
const Set<String> kReadingAudioReadyDocIds = <String>{
  'catalog_00e44c299d02edf8',
  'catalog_400aaea940af82d2',
  'se-l-frank-baum-the-wonderful-wizard-of-oz',
  'ebook-harry-potter-01',
};

bool readingDocHasAudiobook(String docId) {
  final String id = docId.trim().toLowerCase();
  if (kReadingAudioReadyDocIds.contains(docId) ||
      kReadingAudioReadyDocIds.contains(id)) {
    return true;
  }
  return id.contains('wizard-of-oz') || id == 'ebook-harry-potter-01';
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
      const ReadingCatalogEntry(
        id: 'ebook-harry-potter-01',
        title: "Harry Potter and the Sorcerer's Stone",
        titleZh: '哈利·波特与魔法石',
        kind: ReadingCatalogEntryKind.ebook,
        subtitle: 'J. K. Rowling · 有声第 1 册',
        level: '有声',
        path: 'harry-potter/01',
      ),
    ];
