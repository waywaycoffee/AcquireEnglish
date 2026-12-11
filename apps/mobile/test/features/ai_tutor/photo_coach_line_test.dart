import 'package:common_learn_english/features/ai_tutor/domain/corpus_teach_pack.dart';
import 'package:common_learn_english/features/ai_tutor/domain/photo_coach_line.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('photo coach keeps corpus lines and drops unreviewed model lines', () {
    final List<PhotoCoachLine> lines = PhotoCoachLine.parseList(<String, dynamic>{
      'items': <Map<String, dynamic>>[
        <String, dynamic>{
          'word': 'cat',
          'en': 'Look, a cat.',
          'zh': '看，一只猫。',
          'ask': 'What colour is it?',
          'origin': 'corpus',
          'quality_status': 'reviewed',
        },
        <String, dynamic>{
          'word': 'lamp',
          'en': 'I see a lamp.',
          'origin': 'llm',
          'quality_status': 'draft',
        },
      ],
    });
    expect(lines, hasLength(1));
    expect(lines.single.word, 'cat');
    expect(
      PhotoCoachLine.spokenLine(lines, speaksChinese: true),
      '看，一只猫。 Look, a cat.',
    );
  });

  test('corpus script shows the cloze and not a made-up question', () {
    final String? text = formatCompanionScripts(<Map<String, dynamic>>[
      <String, dynamic>{
        'lemma': 'cup',
        'gloss': '这是一个杯子。',
        'why': 'This is a [NP].',
        'example': 'This is a cup.',
        'questions': <Map<String, String>>[
          <String, String>{'step': 'start', 'en': 'This is a ____.'},
          <String, String>{'step': 'stuck', 'en': 'Say: This is a cup.'},
        ],
      },
    ]);
    expect(text, contains('预置伴读稿'));
    expect(text, contains('先问：This is a ____.'));
    expect(text, contains('答不上：Say: This is a cup.'));
  });

  test('discussion questions become the book teach pack', () {
    final String? pack = formatDiscussionTeachPack(<Map<String, String>>[
      <String, String>{'tier': 'fact', 'en': 'Who is at the door?', 'zh': '谁在门口'},
      <String, String>{'tier': 'opinion', 'en': '', 'zh': '空题丢掉'},
    ]);
    expect(pack, contains('读后讨论'));
    expect(pack, contains('事实：Who is at the door?'));
    expect(pack, isNot(contains('空题丢掉')));
  });
}