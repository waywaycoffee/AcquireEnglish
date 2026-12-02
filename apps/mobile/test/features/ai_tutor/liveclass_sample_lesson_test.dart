import 'package:common_learn_english/features/ai_tutor/domain/liveclass_sample_lesson.dart';
import 'package:common_learn_english/features/ai_tutor/domain/private_tutor_daily_theme.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('tryFromGeneratedPayload returns null on empty scenes (no borrow swap)',
      () {
    final LiveclassLesson? live = LiveclassLesson.tryFromGeneratedPayload(
      <String, dynamic>{
        'lesson_id': 'basic_empty',
        'title': '空课',
        'source': 'deepseek',
        'papermorph': <String, dynamic>{'scenes': <dynamic>[]},
        'scene_list': <dynamic>[],
      },
    );
    expect(live, isNull);
  });

  test('tryFromGeneratedPayload maps papermorph scenes', () {
    final LiveclassLesson? live = LiveclassLesson.tryFromGeneratedPayload(
      <String, dynamic>{
        'lesson_id': 'basic_cafe',
        'title': '咖啡店点单',
        'source': 'deepseek',
        'words': <String>['order', 'latte'],
        'papermorph': <String, dynamic>{
          'scenes': <Map<String, dynamic>>[
            <String, dynamic>{
              'kind': 'explain',
              'title': '认识 order',
              'narration': '点单先说 I’d like to order…',
              'demo_text': "I'd like to order a latte.",
            },
            <String, dynamic>{
              'kind': 'shadow',
              'title': '跟读',
              'narration': '跟我读。',
              'demo_text': "I'd like to order a latte.",
            },
            <String, dynamic>{
              'kind': 'summary',
              'title': '小结',
              'narration': '带走 order / latte。',
            },
          ],
        },
      },
    );
    expect(live, isNotNull);
    expect(live!.id, 'basic_cafe');
    expect(live.title, '咖啡店点单');
    expect(live.id, isNot(sampleFilmBorrowLesson.id));
    expect(live.scenes.length, greaterThanOrEqualTo(3));
  });

  test('fromGeneratedPayload throws when scenes empty', () {
    expect(
      () => LiveclassLesson.fromGeneratedPayload(
        <String, dynamic>{'scene_list': <dynamic>[]},
      ),
      throwsStateError,
    );
  });

  test('daily theme rotates and never hardcodes borrow-only', () {
    final PrivateTutorDailyTheme a =
        PrivateTutorDailyTheme.forDay(DateTime(2026, 3, 2));
    final PrivateTutorDailyTheme b =
        PrivateTutorDailyTheme.forDay(DateTime(2026, 3, 3));
    expect(a.slug, isNot(b.slug));
    expect(a.words, isNot(contains('borrow')));
    expect(PrivateTutorDailyTheme.dayKey(DateTime(2026, 3, 2)), '20260302');
  });
}
