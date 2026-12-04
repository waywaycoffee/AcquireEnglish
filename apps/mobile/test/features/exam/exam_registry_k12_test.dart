import 'package:common_learn_english/features/exam/domain/exam_registry.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('K12 track label and entrance exams exist', () {
    expect(examTrackLabel(ExamTrack.k12), contains('小学'));
    expect(examTrackLabel(ExamTrack.cambridge), contains('KET'));
    expect(examTrackLabel(ExamTrack.cambridge), contains('FCE'));
    expect(examTrackLabel(ExamTrack.us), contains('SAT'));
    expect(examTrackByName('toefl'), ExamTrack.toefl);
    expect(examTrackByName('ielts'), ExamTrack.ielts);
    expect(examFamilyById('zhongkao')?.label, '中考');
    expect(examFamilyById('gaokao')?.label, '高考');
    expect(kK12EntranceExamIds, containsAll(<String>['zhongkao', 'gaokao']));
  });

  test('K12 sections split primary / junior / senior without research', () {
    expect(
      k12FamiliesPrimary().every((ExamFamily f) => f.id.startsWith('k12_g')),
      isTrue,
    );
    expect(
      k12FamiliesJunior().any((ExamFamily f) => f.id == 'zhongkao'),
      isTrue,
    );
    expect(
      k12FamiliesSenior().any((ExamFamily f) => f.id == 'gaokao'),
      isTrue,
    );
    expect(
      k12FamiliesResearch().every(examFamilyIsResearch),
      isTrue,
    );
  });

  test('FCE under cambridge; SAT/GRE under us', () {
    final ExamFamily? fce = examFamilyById('fce');
    expect(fce, isNotNull);
    expect(fce!.track, ExamTrack.cambridge);
    expect(
      examFamiliesForTrack(ExamTrack.cambridge, includeResearch: false)
          .map((ExamFamily f) => f.id),
      containsAll(<String>['ket', 'pet', 'fce']),
    );

    final ExamFamily? sat = examFamilyById('sat');
    final ExamFamily? gre = examFamilyById('gre');
    expect(sat?.track, ExamTrack.us);
    expect(gre?.track, ExamTrack.us);
    expect(
      examFamiliesForTrack(ExamTrack.us, includeResearch: false)
          .map((ExamFamily f) => f.id),
      containsAll(<String>['sat', 'gre']),
    );
  });

  test('select categories map primary/junior/senior/cambridge/us', () {
    expect(
      examSelectCategoryForFamily(examFamilyById('k12_g3')),
      ExamSelectCategory.primary,
    );
    expect(
      examSelectCategoryForFamily(examFamilyById('zhongkao')),
      ExamSelectCategory.junior,
    );
    expect(
      examSelectCategoryForFamily(examFamilyById('gaokao')),
      ExamSelectCategory.senior,
    );
    expect(
      examSelectCategoryForFamily(examFamilyById('fce')),
      ExamSelectCategory.cambridge,
    );
    expect(
      examSelectCategoryForFamily(examFamilyById('sat')),
      ExamSelectCategory.us,
    );
    expect(
      examSelectCategoryForFamily(examFamilyById('gre')),
      ExamSelectCategory.us,
    );

    expect(
      examFamiliesForSelectCategory(ExamSelectCategory.primary)
          .every((ExamFamily f) => f.id.startsWith('k12_g')),
      isTrue,
    );
    expect(
      examFamiliesForSelectCategory(ExamSelectCategory.junior)
          .any((ExamFamily f) => f.id == 'zhongkao'),
      isTrue,
    );
    expect(
      examFamiliesForSelectCategory(ExamSelectCategory.senior)
          .any((ExamFamily f) => f.id == 'gaokao'),
      isTrue,
    );
    expect(
      examFamiliesForSelectCategory(ExamSelectCategory.cambridge)
          .map((ExamFamily f) => f.id),
      containsAll(<String>['ket', 'pet', 'fce']),
    );
    expect(
      examFamiliesForSelectCategory(ExamSelectCategory.us)
          .map((ExamFamily f) => f.id),
      containsAll(<String>['sat', 'gre']),
    );
  });

  test('aliases fce/sat/gre resolve to correct tracks', () {
    expect(examTrackByName('fce'), ExamTrack.cambridge);
    expect(examTrackByName('sat'), ExamTrack.us);
    expect(examTrackByName('gre'), ExamTrack.us);
    expect(examTrackByName('us'), ExamTrack.us);
  });

  test('warm-up subtitle follows track', () {
    expect(
      examWarmUpSubtitle(examFamilyById('zhongkao')),
      '中考听读配速',
    );
    expect(
      examWarmUpSubtitle(examFamilyById('k12_s2')),
      '高考听读配速',
    );
    expect(
      examWarmUpSubtitle(examFamilyById('cet4')),
      '四六级听读配速',
    );
    expect(
      examWarmUpSubtitle(examFamilyById('sat')),
      'SAT 阅读配速',
    );
    expect(
      examWarmUpSubtitle(examFamilyById('gre')),
      'GRE 阅读配速',
    );
    expect(
      examWarmUpSubtitle(examFamilyById('fce')),
      '剑桥听读配速',
    );
  });
}
