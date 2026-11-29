import 'k12_textbook_catalog.dart';

/// New Concept English Books 1–4 — shelf metadata + lesson outline only.
///
/// Copyright: this module does **not** ship Alexander / Longman lesson bodies,
/// audio, or official lesson titles. Lesson rows are numbered placeholders so
/// the curriculum shelf can navigate units the same way as K12 textbooks.
/// Vocabulary links point at already-licensed lilinji syllabus packs
/// (CC BY-NC-SA). Full text/audio require a school license, personal purchase,
/// or ECS-hosted licensed media package.
class NceTextbookBook {
  const NceTextbookBook({
    required this.bookNumber,
    required this.catalogId,
    required this.titleEn,
    required this.titleZh,
    required this.level,
    required this.lessonCount,
    required this.lessonsPerUnit,
    required this.syllabusBookId,
    required this.lilinjiPath,
    required this.bandId,
    this.cefrHint = '',
  });

  final int bookNumber;
  final String catalogId;
  final String titleEn;
  final String titleZh;
  final String level;
  final int lessonCount;
  final int lessonsPerUnit;

  /// Existing server syllabus id (lilinji vault word list).
  final String syllabusBookId;

  /// Vault relative path for catalog download / browse.
  final String lilinjiPath;

  /// Frequency-band syllabus id (`nce1_band` …).
  final String bandId;

  final String cefrHint;

  int get unitCount => (lessonCount + lessonsPerUnit - 1) ~/ lessonsPerUnit;

  String get volumeLabel => '第$bookNumber册';

  List<NceTextbookUnit> get units {
    final List<NceTextbookUnit> out = <NceTextbookUnit>[];
    for (int u = 0; u < unitCount; u++) {
      final int start = u * lessonsPerUnit + 1;
      final int end = (start + lessonsPerUnit - 1).clamp(1, lessonCount);
      out.add(
        NceTextbookUnit(
          bookNumber: bookNumber,
          unitIndex: u + 1,
          lessonStart: start,
          lessonEnd: end,
        ),
      );
    }
    return out;
  }

  List<NceTextbookLessonMeta> get lessons {
    return <NceTextbookLessonMeta>[
      for (int i = 1; i <= lessonCount; i++)
        NceTextbookLessonMeta(
          bookNumber: bookNumber,
          lesson: i,
          unitIndex: ((i - 1) ~/ lessonsPerUnit) + 1,
        ),
    ];
  }
}

class NceTextbookUnit {
  const NceTextbookUnit({
    required this.bookNumber,
    required this.unitIndex,
    required this.lessonStart,
    required this.lessonEnd,
  });

  final int bookNumber;
  final int unitIndex;
  final int lessonStart;
  final int lessonEnd;

  String get label => 'Unit $unitIndex';

  String get rangeLabel => 'Lesson $lessonStart–$lessonEnd';

  int get lessonCount => lessonEnd - lessonStart + 1;
}

class NceTextbookLessonMeta {
  const NceTextbookLessonMeta({
    required this.bookNumber,
    required this.lesson,
    required this.unitIndex,
  });

  final int bookNumber;
  final int lesson;
  final int unitIndex;

  /// Placeholder title only — not an official NCE lesson name.
  String get title => 'Lesson $lesson';

  String get id => 'nce-b$bookNumber-l$lesson';
}

/// Bundled curriculum catalog for 新概念英语 Book 1–4.
const List<NceTextbookBook> kNceTextbookBooks = <NceTextbookBook>[
  NceTextbookBook(
    bookNumber: 1,
    catalogId: 'k12-textbook:nce:nce:book1',
    titleEn: 'New Concept English Book 1',
    titleZh: '新概念英语 第一册',
    level: 'A1',
    lessonCount: 144,
    lessonsPerUnit: 12,
    syllabusBookId: 'lilinji_87f7900cd51e65c9',
    lilinjiPath: '8.新概念英语/新概念英语第一册（新版）.xlsx',
    bandId: 'nce1_band',
    cefrHint: '入门 · First Things First',
  ),
  NceTextbookBook(
    bookNumber: 2,
    catalogId: 'k12-textbook:nce:nce:book2',
    titleEn: 'New Concept English Book 2',
    titleZh: '新概念英语 第二册',
    level: 'A2',
    lessonCount: 96,
    lessonsPerUnit: 8,
    syllabusBookId: 'lilinji_ecb878e475af979a',
    lilinjiPath: '8.新概念英语/新概念英语第二册（新版）.xlsx',
    bandId: 'nce2_band',
    cefrHint: '实践与进步 · Practice & Progress',
  ),
  NceTextbookBook(
    bookNumber: 3,
    catalogId: 'k12-textbook:nce:nce:book3',
    titleEn: 'New Concept English Book 3',
    titleZh: '新概念英语 第三册',
    level: 'B1',
    lessonCount: 60,
    lessonsPerUnit: 6,
    syllabusBookId: 'lilinji_a6312006bdf55e5e',
    lilinjiPath: '8.新概念英语/新概念英语第三册（新版）.xlsx',
    bandId: 'nce3_band',
    cefrHint: '培养技能 · Developing Skills',
  ),
  NceTextbookBook(
    bookNumber: 4,
    catalogId: 'k12-textbook:nce:nce:book4',
    titleEn: 'New Concept English Book 4',
    titleZh: '新概念英语 第四册',
    level: 'B2',
    lessonCount: 48,
    lessonsPerUnit: 6,
    syllabusBookId: 'lilinji_5e1a2323de65ffc9',
    lilinjiPath: '8.新概念英语/新概念英语第四册（新版）.xlsx',
    bandId: 'nce4_band',
    cefrHint: '流利英语 · Fluency in English',
  ),
];

const String kNceCopyrightNotice =
    '本目录仅为新概念英语全四册课程结构元数据（册次 / 课次编号），不含朗文/外研社受版权保护的课文正文与音频。'
    '配套词表来自项目已接入的 English Vocabulary Vault（lilinji，CC BY-NC-SA 4.0）。'
    '完整课文请导入你有权使用的文本/PDF/音频，或等待运营侧上线已授权媒体包。';

NceTextbookBook? nceTextbookByCatalogId(String id) {
  for (final NceTextbookBook book in kNceTextbookBooks) {
    if (book.catalogId == id) return book;
  }
  return null;
}

NceTextbookBook? nceTextbookByNumber(int bookNumber) {
  for (final NceTextbookBook book in kNceTextbookBooks) {
    if (book.bookNumber == bookNumber) return book;
  }
  return null;
}

bool isNceTextbookCatalogId(String id) =>
    id.startsWith('k12-textbook:nce:') || nceTextbookByCatalogId(id) != null;

/// Map NCE books onto the shared [K12TextbookEntry] shelf model.
List<K12TextbookEntry> kNceTextbookShelfEntries() {
  return <K12TextbookEntry>[
    for (final NceTextbookBook book in kNceTextbookBooks)
      K12TextbookEntry(
        id: book.catalogId,
        gradeId: 'nce',
        stage: K12TextbookStage.curriculum,
        title: book.titleEn,
        titleZh: book.titleZh,
        edition: '新概念英语（新版）',
        volume: book.volumeLabel,
        publisher: '外语教学与研究出版社 / Longman',
        level: book.level,
      ),
  ];
}
