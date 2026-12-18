// ignore: lines_longer_than_80_chars
import 'package:common_learn_english/features/reading/domain/intl_course_catalog.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Power Up and Think sit on the international shelf', () {
    expect(
      kIntlCourseSeries.map((IntlCourseSeries s) => s.title),
      <String>['Power Up', 'Think'],
    );
    final IntlCourseSeries power = intlCourseById('power-up')!;
    final IntlCourseSeries think = intlCourseById('think')!;
    expect(power.levels, hasLength(6));
    expect(power.levels.first.cefr, 'Pre-A1');
    expect(power.levels.last.code, 'Level 6');
    expect(think.levels.first.code, 'Starter');
    expect(think.levels.last.cefr, 'C1');
    expect(intlCourseRoute('think'), '/learn/intl/think');
    expect(intlCourseById('missing'), isNull);
  });
}
