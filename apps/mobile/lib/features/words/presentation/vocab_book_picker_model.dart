import '../domain/server_syllabus_catalog.dart';
import '../domain/syllabus_book.dart';
import '../domain/syllabus_book_category.dart';

/// Group title for open-source (Lilinji) folder shelves.
const String kVocabPickerOpenSourceGroup = '开源书架';

/// Group title that collects tags with fewer than [kVocabPickerMinGroupSize] books.
const String kVocabPickerMoreGroup = '更多词书';

/// Tags with at least this many books get their own horizontal shelf.
const int kVocabPickerMinGroupSize = 2;

/// Rail slot 0 is 「我的」; slots 1..N map to [SyllabusBookCategory.tabs].
const int kVocabPickerMineRail = 0;

int vocabPickerRailIndexOf(SyllabusBookCategory category) =>
    category.index + 1;

SyllabusBookCategory? vocabPickerCategoryOfRail(int rail) {
  if (rail <= kVocabPickerMineRail) return null;
  final int i = rail - 1;
  if (i >= SyllabusBookCategory.tabs.length) return null;
  return SyllabusBookCategory.tabs[i];
}

/// One card on the picker (cloud / local / open-source folder).
class VocabPickerEntry {
  const VocabPickerEntry({
    required this.id,
    required this.title,
    required this.category,
    required this.group,
    this.badge = '',
    this.coverUrl = '',
    this.wordCount = 0,
    this.unitLabel = '词',
    this.downloaded = false,
    this.learned = 0,
    this.active = false,
    this.deletable = false,
    this.busy = false,
    this.folderPath,
  });

  final String id;
  final String title;
  final SyllabusBookCategory category;
  final String group;
  final String badge;
  final String coverUrl;
  final int wordCount;
  final String unitLabel;
  final bool downloaded;
  final int learned;
  final bool active;
  final bool deletable;
  final bool busy;

  /// Non-null for open-source folder shelves (no download / progress).
  final String? folderPath;

  bool get isFolder => folderPath != null;

  double get progress {
    if (wordCount <= 0) return 0;
    return (learned / wordCount).clamp(0.0, 1.0);
  }

  bool get started => downloaded && learned > 0;

  /// 「4,500 词」 / 「打开书架」.
  String get countLabel => isFolder
      ? '打开书架'
      : wordCount <= 0
      ? ''
      : '${formatVocabPickerCount(wordCount)} $unitLabel';

  VocabPickerEntry copyWith({bool? busy}) => VocabPickerEntry(
    id: id,
    title: title,
    category: category,
    group: group,
    badge: badge,
    coverUrl: coverUrl,
    wordCount: wordCount,
    unitLabel: unitLabel,
    downloaded: downloaded,
    learned: learned,
    active: active,
    deletable: deletable,
    busy: busy ?? this.busy,
    folderPath: folderPath,
  );
}

class VocabPickerGroup {
  const VocabPickerGroup({required this.title, required this.entries});

  final String title;
  final List<VocabPickerEntry> entries;
}

/// 4500 → 4,500
String formatVocabPickerCount(int n) {
  final String s = n.abs().toString();
  final StringBuffer out = StringBuffer(n < 0 ? '-' : '');
  for (int i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) out.write(',');
    out.write(s[i]);
  }
  return out.toString();
}

String _groupKey(String examTag, SyllabusBookKind kind) {
  final String tag = examTag.trim();
  if (tag.isNotEmpty) return tag.toUpperCase();
  return kind.labelCn;
}

/// Merge cloud catalog + local books (+ optional folder shelves) into entries.
///
/// A book present both in cloud and locally becomes a single, `downloaded` card.
List<VocabPickerEntry> buildVocabPickerEntries({
  required List<ServerSyllabusCatalogItem> cloud,
  required List<SyllabusBook> local,
  required String activeBookId,
  required int Function(String bookId) learnedCount,
  String? downloadingId,
  List<VocabPickerFolder> folders = const <VocabPickerFolder>[],
}) {
  final Map<String, SyllabusBook> localById = <String, SyllabusBook>{
    for (final SyllabusBook b in local) b.id: b,
  };
  final Set<String> seen = <String>{};
  final List<VocabPickerEntry> out = <VocabPickerEntry>[];

  for (final ServerSyllabusCatalogItem item in cloud) {
    if (item.id.isEmpty || !seen.add(item.id)) continue;
    final SyllabusBook? own = localById[item.id];
    out.add(
      VocabPickerEntry(
        id: item.id,
        title: item.title,
        category: classifySyllabusBookCategory(
          title: item.title,
          examTag: item.examTag,
          kind: item.kind,
        ),
        group: _groupKey(item.examTag, item.kind),
        badge: item.examTag.isNotEmpty ? item.examTag : item.kind.labelCn,
        coverUrl: item.coverUrl.isNotEmpty
            ? item.coverUrl
            : (own?.coverUrl ?? ''),
        wordCount: own?.wordCount ?? item.wordCount,
        unitLabel: item.unitLabel,
        downloaded: own != null,
        learned: own == null ? 0 : learnedCount(item.id),
        active: activeBookId == item.id,
        deletable: own != null && !own.builtin && !isSceneMemoryBookId(item.id),
        busy: downloadingId == item.id,
      ),
    );
  }

  for (final SyllabusBook book in local) {
    if (!seen.add(book.id)) continue;
    out.add(
      VocabPickerEntry(
        id: book.id,
        title: book.title,
        category: classifySyllabusBookCategory(
          title: book.title,
          examTag: book.examTag,
          kind: book.kind,
        ),
        group: _groupKey(book.examTag, book.kind),
        badge: book.examTag.isNotEmpty ? book.examTag : book.kind.labelCn,
        coverUrl: book.coverUrl,
        wordCount: book.wordCount,
        unitLabel: switch (book.kind) {
          SyllabusBookKind.pattern => '句型',
          SyllabusBookKind.foundation => '条目',
          SyllabusBookKind.word => '词',
        },
        downloaded: true,
        learned: learnedCount(book.id),
        active: activeBookId == book.id,
        deletable: !book.builtin && !isSceneMemoryBookId(book.id),
        busy: downloadingId == book.id,
      ),
    );
  }

  for (final VocabPickerFolder f in folders) {
    out.add(
      VocabPickerEntry(
        id: 'folder:${f.path}',
        title: f.title,
        category: classifySyllabusBookCategory(
          title: f.title,
          examTag: f.tag,
          path: f.path,
        ),
        group: kVocabPickerOpenSourceGroup,
        badge: f.tag,
        folderPath: f.path,
      ),
    );
  }
  return out;
}

class VocabPickerFolder {
  const VocabPickerFolder({
    required this.path,
    required this.title,
    required this.tag,
  });

  final String path;
  final String title;
  final String tag;
}

/// Case-insensitive AND-match on title / badge / group / category label.
List<VocabPickerEntry> filterVocabPickerEntries(
  List<VocabPickerEntry> entries,
  String query,
) {
  final List<String> tokens = query
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((String t) => t.isNotEmpty)
      .toList();
  if (tokens.isEmpty) return entries;
  return entries
      .where((VocabPickerEntry e) {
        final String hay =
            '${e.title} ${e.badge} ${e.group} ${e.category.label}'
                .toLowerCase();
        return tokens.every(hay.contains);
      })
      .toList(growable: false);
}

/// Downloaded (local) books: downloaded books + currently active.
List<VocabPickerEntry> vocabPickerMineEntries(List<VocabPickerEntry> all) => all
    .where((VocabPickerEntry e) => e.downloaded && !e.isFolder)
    .toList(growable: false);

/// Group one category into horizontal shelves.
///
/// Tags with ≥ [kVocabPickerMinGroupSize] books keep their own shelf (largest
/// first); the rest are merged into 「更多词书」. 「开源书架」 is always last.
List<VocabPickerGroup> groupVocabPickerCategory(
  List<VocabPickerEntry> entries,
) {
  final Map<String, List<VocabPickerEntry>> byGroup =
      <String, List<VocabPickerEntry>>{};
  for (final VocabPickerEntry e in entries) {
    byGroup.putIfAbsent(e.group, () => <VocabPickerEntry>[]).add(e);
  }
  final List<VocabPickerEntry> openSource =
      byGroup.remove(kVocabPickerOpenSourceGroup) ?? <VocabPickerEntry>[];
  final List<VocabPickerEntry> more = <VocabPickerEntry>[];
  final List<MapEntry<String, List<VocabPickerEntry>>> named =
      <MapEntry<String, List<VocabPickerEntry>>>[];
  for (final MapEntry<String, List<VocabPickerEntry>> g in byGroup.entries) {
    if (g.value.length >= kVocabPickerMinGroupSize) {
      named.add(g);
    } else {
      more.addAll(g.value);
    }
  }
  named.sort((a, b) {
    final int byLen = b.value.length.compareTo(a.value.length);
    return byLen != 0 ? byLen : a.key.compareTo(b.key);
  });
  return <VocabPickerGroup>[
    for (final MapEntry<String, List<VocabPickerEntry>> g in named)
      VocabPickerGroup(title: g.key, entries: _sorted(g.value)),
    if (more.isNotEmpty)
      VocabPickerGroup(title: kVocabPickerMoreGroup, entries: _sorted(more)),
    if (openSource.isNotEmpty)
      VocabPickerGroup(
        title: kVocabPickerOpenSourceGroup,
        entries: _sorted(openSource),
      ),
  ];
}

/// Search results: one shelf per category, in pill order.
List<VocabPickerGroup> groupVocabPickerByCategory(
  List<VocabPickerEntry> entries,
) {
  return <VocabPickerGroup>[
    for (final SyllabusBookCategory c in SyllabusBookCategory.tabs)
      if (entries.any((VocabPickerEntry e) => e.category == c))
        VocabPickerGroup(
          title: c.label,
          entries: _sorted(
            entries.where((VocabPickerEntry e) => e.category == c).toList(),
          ),
        ),
  ];
}

/// 「我的」: 在背 (active / started) first, then the rest of the downloads.
List<VocabPickerGroup> groupVocabPickerMine(List<VocabPickerEntry> mine) {
  final List<VocabPickerEntry> active = mine
      .where((VocabPickerEntry e) => e.active || e.started)
      .toList();
  active.sort((a, b) {
    if (a.active != b.active) return a.active ? -1 : 1;
    return b.progress.compareTo(a.progress);
  });
  final List<VocabPickerEntry> rest = mine
      .where((VocabPickerEntry e) => !(e.active || e.started))
      .toList();
  return <VocabPickerGroup>[
    if (active.isNotEmpty) VocabPickerGroup(title: '在背', entries: active),
    if (rest.isNotEmpty) VocabPickerGroup(title: '已下载', entries: _sorted(rest)),
  ];
}

List<VocabPickerEntry> _sorted(List<VocabPickerEntry> list) {
  final List<VocabPickerEntry> copy = List<VocabPickerEntry>.of(list);
  copy.sort((a, b) => a.title.compareTo(b.title));
  return copy;
}
