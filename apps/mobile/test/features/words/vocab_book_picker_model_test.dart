import 'package:common_learn_english/features/words/domain/server_syllabus_catalog.dart';
import 'package:common_learn_english/features/words/domain/syllabus_book.dart';
import 'package:common_learn_english/features/words/domain/syllabus_book_category.dart';
import 'package:common_learn_english/features/words/presentation/vocab_book_picker_model.dart';
import 'package:flutter_test/flutter_test.dart';

ServerSyllabusCatalogItem cloud(
  String id,
  String title,
  String tag, {
  int words = 100,
}) => ServerSyllabusCatalogItem(
  id: id,
  title: title,
  kind: SyllabusBookKind.word,
  examTag: tag,
  disclaimer: '',
  wordCount: words,
  url: 'https://example.test/$id',
);

SyllabusBook local(
  String id,
  String title,
  String tag, {
  bool builtin = false,
}) => SyllabusBook(
  id: id,
  title: title,
  examTag: tag,
  builtin: builtin,
  words: List<SyllabusWord>.generate(4, (int i) => SyllabusWord(word: 'w$i')),
);

List<VocabPickerEntry> build({
  List<ServerSyllabusCatalogItem> cloudItems =
      const <ServerSyllabusCatalogItem>[],
  List<SyllabusBook> books = const <SyllabusBook>[],
  String active = '',
  Map<String, int> learned = const <String, int>{},
  List<VocabPickerFolder> folders = const <VocabPickerFolder>[],
  String? downloading,
}) => buildVocabPickerEntries(
  cloud: cloudItems,
  local: books,
  activeBookId: active,
  learnedCount: (String id) => learned[id] ?? 0,
  folders: folders,
  downloadingId: downloading,
);

void main() {
  test('formatVocabPickerCount adds thousands separators', () {
    expect(formatVocabPickerCount(0), '0');
    expect(formatVocabPickerCount(999), '999');
    expect(formatVocabPickerCount(4500), '4,500');
    expect(formatVocabPickerCount(1234567), '1,234,567');
  });

  test('cloud book that is also local becomes one downloaded card', () {
    final List<VocabPickerEntry> all = build(
      cloudItems: <ServerSyllabusCatalogItem>[
        cloud('cet4', '四级核心词汇', 'CET-4', words: 4500),
        cloud('cet6', '六级高频词汇', 'CET-6'),
      ],
      books: <SyllabusBook>[local('cet4', '四级核心词汇', 'CET-4', builtin: true)],
      active: 'cet4',
      learned: <String, int>{'cet4': 2},
      downloading: 'cet6',
    );
    expect(all.length, 2);
    final VocabPickerEntry cet4 = all.firstWhere((e) => e.id == 'cet4');
    expect(cet4.downloaded, isTrue);
    expect(cet4.active, isTrue);
    expect(cet4.started, isTrue);
    expect(cet4.progress, 0.5); // local book has 4 words
    expect(cet4.deletable, isFalse); // builtin
    expect(cet4.category, SyllabusBookCategory.college);
    final VocabPickerEntry cet6 = all.firstWhere((e) => e.id == 'cet6');
    expect(cet6.downloaded, isFalse);
    expect(cet6.busy, isTrue);
    expect(cet6.countLabel, '100 词');
  });

  test('local-only imported book is listed and deletable', () {
    final List<VocabPickerEntry> all = build(
      books: <SyllabusBook>[local('import_1', '我的词表', 'IMPORT')],
    );
    expect(all.single.downloaded, isTrue);
    expect(all.single.deletable, isTrue);
  });

  test('folders are unclassified shelves with no progress', () {
    final List<VocabPickerEntry> all = build(
      folders: const <VocabPickerFolder>[
        VocabPickerFolder(path: 'a/b', title: '高中词汇', tag: 'GK'),
      ],
    );
    expect(all.single.isFolder, isTrue);
    expect(all.single.group, kVocabPickerOpenSourceGroup);
    expect(all.single.countLabel, '打开书架');
    expect(all.single.category, SyllabusBookCategory.senior);
  });

  test('category grouping: big tags own shelf, singles merge, 开源 last', () {
    final List<VocabPickerEntry> all = build(
      cloudItems: <ServerSyllabusCatalogItem>[
        cloud('a', '四级A', 'CET-4'),
        cloud('b', '四级B', 'CET-4'),
        cloud('c', '六级C', 'CET-6'),
        cloud('d', '考研D', '考研'),
        cloud('e', '考研E', '考研'),
        cloud('f', '考研F', '考研'),
      ],
      folders: const <VocabPickerFolder>[
        VocabPickerFolder(path: 'x', title: '大学开源', tag: 'CET'),
      ],
    );
    final List<VocabPickerGroup> groups = groupVocabPickerCategory(
      all.where((e) => e.category == SyllabusBookCategory.college).toList(),
    );
    expect(groups.map((g) => g.title).toList(), <String>[
      '考研',
      'CET-4',
      kVocabPickerMoreGroup,
      kVocabPickerOpenSourceGroup,
    ]);
    expect(groups[0].entries.length, 3);
    expect(groups[2].entries.single.id, 'c');
  });

  test('search filters across fields and groups by category', () {
    final List<VocabPickerEntry> all = build(
      cloudItems: <ServerSyllabusCatalogItem>[
        cloud('a', '四级核心', 'CET-4'),
        cloud('b', '雅思核心', 'IELTS'),
        cloud('c', '托福', 'TOEFL'),
      ],
    );
    final List<VocabPickerEntry> hits = filterVocabPickerEntries(all, '核心');
    expect(hits.map((e) => e.id).toSet(), <String>{'a', 'b'});
    expect(filterVocabPickerEntries(all, '  '), all);
    expect(filterVocabPickerEntries(all, 'cet 核心').single.id, 'a');
    final List<VocabPickerGroup> grouped = groupVocabPickerByCategory(hits);
    expect(grouped.map((g) => g.title).toList(), <String>['国际语言测评', '大学']);
  });

  test('mine: active/started first, rest under 已下载; folders excluded', () {
    final List<VocabPickerEntry> all = build(
      books: <SyllabusBook>[
        local('a', 'A', 'X'),
        local('b', 'B', 'X'),
        local('c', 'C', 'X'),
      ],
      active: 'b',
      learned: <String, int>{'c': 3},
      folders: const <VocabPickerFolder>[
        VocabPickerFolder(path: 'p', title: 'F', tag: 'T'),
      ],
    );
    final List<VocabPickerEntry> mine = vocabPickerMineEntries(all);
    expect(mine.length, 3);
    final List<VocabPickerGroup> groups = groupVocabPickerMine(mine);
    expect(groups.map((g) => g.title).toList(), <String>['在背', '已下载']);
    expect(groups[0].entries.map((e) => e.id).toList(), <String>['b', 'c']);
    expect(groups[1].entries.single.id, 'a');
  });
}
