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
    expect(live.vocab.map((LiveclassVocabItem v) => v.word), contains('latte'));
    expect(live.notes, isNotEmpty);
    expect(live.focusSentenceEn, contains('latte'));
  });

  test('tryFromGeneratedPayload prefers ECS replay vocab/notes', () {
    final LiveclassLesson? live = LiveclassLesson.tryFromGeneratedPayload(
      <String, dynamic>{
        'lesson_id': 'basic_replay',
        'title': '咖啡店点单',
        'source': 'deeptutor',
        'words': <String>['order'],
        'replay': <String, dynamic>{
          'unit_label': 'Unit 3 Cafe',
          'focus_sentence_en': "I'd like a latte, please.",
          'focus_board': <String>['coffee', 'milk', 'apple'],
          'vocab': <Map<String, String>>[
            <String, String>{
              'word': 'latte',
              'gloss': '拿铁咖啡',
              'phonetic': "/ˈlɑːteɪ/",
            },
          ],
          'notes': <Map<String, String>>[
            <String, String>{
              'timestamp': '12:08',
              'text': "点单句型：I'd like a ..., please.",
            },
          ],
          'duration_hint_sec': 1680,
        },
        'scene_list': <Map<String, dynamic>>[
          <String, dynamic>{
            'type': 'lecture',
            'title': '点单',
            'narration': '先学点单。',
            'demo_text': "I'd like a latte, please.",
          },
          <String, dynamic>{
            'type': 'quiz_spoken',
            'title': '跟读',
            'narration': '跟读。',
            'demo_text': "I'd like a latte, please.",
          },
          <String, dynamic>{
            'type': 'summary',
            'title': '小结',
            'narration': '完成。',
          },
        ],
      },
    );
    expect(live, isNotNull);
    expect(live!.unitLabel, 'Unit 3 Cafe');
    expect(live.vocab.first.word, 'latte');
    expect(live.vocab.first.gloss, '拿铁咖啡');
    expect(live.notes.first.timestamp, '12:08');
    expect(live.durationSec, 1680);
    expect(live.tokenizeSentence(live.focusSentenceEn), contains('latte'));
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
