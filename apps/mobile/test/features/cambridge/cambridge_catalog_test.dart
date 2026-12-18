// ignore: lines_longer_than_80_chars
import 'package:common_learn_english/features/cambridge/domain/cambridge_catalog.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('three levels and six skills', () {
    expect(kCambridgeLevels.map((CambridgeLevel l) => l.code), <String>[
      'KET',
      'PET',
      'FCE',
    ]);
    expect(kCambridgeSkills, hasLength(6));
    expect(cambridgeLevelById('fce')?.cefr, 'B2');
    expect(cambridgeLevelById('A2 Key'), isNull);
    expect(cambridgeSkillById('listening')?.title, '听力');
  });

  test('counted questions match the published paper totals', () {
    final Map<String, int> expected = <String, int>{
      'ket:阅读与写作': 32,
      'ket:听力': 25,
      'pet:阅读': 32,
      'pet:写作': 2,
      'pet:听力': 25,
      'fce:阅读与语言运用': 52,
      'fce:写作': 2,
      'fce:听力': 30,
    };
    for (final CambridgeLevel level in kCambridgeLevels) {
      for (final CambridgePaper paper in level.papers) {
        if (paper.questionCount == 0) continue;
        expect(
          paper.countedQuestions,
          paper.questionCount,
          reason: '${level.code} ${paper.title}',
        );
        expect(
          expected['${level.id.name}:${paper.title}'],
          paper.questionCount,
        );
      }
      expect(
        level.packs.where((CambridgePack pack) => pack.ready),
        isNotEmpty,
        reason: '${level.code} should open at least one word book',
      );
    }
  });

  test('skill filters stay inside one kind', () {
    final CambridgeLevel ket = cambridgeLevelById('ket')!;
    expect(
      cambridgePartsForSkill(ket, CambridgeSkillId.writing),
      hasLength(2),
    );
    expect(
      cambridgePartsForSkill(ket, CambridgeSkillId.listening),
      hasLength(5),
    );
    expect(
      cambridgePacksForSkill(ket, CambridgeSkillId.vocab)
          .every((CambridgePack pack) => pack.kind == CambridgePackKind.vocab),
      isTrue,
    );
    final String writing = cambridgeWritingRoute(ket.writingTasks.first);
    expect(writing, contains('/writing'));
    expect(cambridgeVocabCatalogRoute(), contains('__curated__'));
  });
}
