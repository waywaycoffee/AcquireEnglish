import 'package:common_learn_english/features/reading/domain/k12_textbook_catalog.dart';
import 'package:common_learn_english/features/reading/domain/nce_textbook_catalog.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('NCE Books 1–4 are on the curriculum shelf', () {
    expect(kNceTextbookBooks, hasLength(4));
    final List<K12TextbookEntry> shelf = k12TextbooksForGrade('nce');
    expect(shelf, hasLength(4));
    expect(
      shelf.map((K12TextbookEntry e) => e.volume).toList(),
      <String>['第一册', '第二册', '第三册', '第四册'],
    );
    expect(
      k12TextbookStageForGradeId('nce'),
      K12TextbookStage.curriculum,
    );
    expect(k12TextbookStageLabel(K12TextbookStage.curriculum), '新概念');
    expect(
      k12TextbookGradesForStage(K12TextbookStage.curriculum).single.id,
      'nce',
    );
  });

  test('each book exposes unit/lesson placeholders and vocab links', () {
    final NceTextbookBook book1 = nceTextbookByNumber(1)!;
    expect(book1.lessonCount, 144);
    expect(book1.unitCount, 12);
    expect(book1.lessons.first.title, 'Lesson 1');
    expect(book1.syllabusBookId, startsWith('lilinji_'));
    expect(book1.bandId, 'nce1_band');

    final NceTextbookBook book4 = nceTextbookByCatalogId(
      'k12-textbook:nce:nce:book4',
    )!;
    expect(book4.lessonCount, 48);
    expect(book4.level, 'B2');
    expect(isNceTextbookCatalogId(book4.catalogId), isTrue);
    expect(kNceCopyrightNotice, contains('不含'));
  });

  test('shelf intro for NCE mentions copyright-safe metadata', () {
    final K12TextbookEntry entry = k12TextbookById(
      'k12-textbook:nce:nce:book2',
    )!;
    expect(entry.shelfIntro, contains('元数据'));
    expect(entry.stage, K12TextbookStage.curriculum);
  });
}
