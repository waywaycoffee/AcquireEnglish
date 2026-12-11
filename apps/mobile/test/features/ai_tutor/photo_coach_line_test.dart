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