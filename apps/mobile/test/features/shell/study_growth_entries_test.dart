import 'package:common_learn_english/features/growth/presentation/six_skill_card.dart';
import 'package:common_learn_english/features/shell/presentation/door_screens.dart';
import 'package:common_learn_english/features/words/domain/syllabus_book.dart';
import 'package:common_learn_english/features/words/presentation/syllabus_book_browse_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('study hub leads with vocabulary', () {
    expect(kStudyHubTabs, <String>[
      '背单词',
      '语法闯关',
      'K12教育',
      '国际教材',
      '大学',
      '出国留学',
      '剑桥英语',
    ]);
  });

  test('study courses keep today learning and the phoneme lab', () {
    final List<String> routes = <String>[
      for (final item in kStudyCourses) item.route,
    ];
    expect(routes, contains('/courses/british-ipa'));
    expect(routes, contains('/courses/american-ipa'));
    expect(routes, contains('/courses/phonics'));
    expect(routes, contains('/learn/chunks'));
    expect(routes, contains('/learn/dialogue'));
    expect(routes, contains('/phoneme-lab'));
  });

  test('word lists split learned and unlearned', () {
    final List<SyllabusWord> words = <SyllabusWord>[
      const SyllabusWord(word: 'cat'),
      const SyllabusWord(word: 'dog'),
      const SyllabusWord(word: 'bird'),
    ];
    expect(
      syllabusWordsInList(
        words: words,
        learned: const <bool>[true, false, true],
        wantLearned: false,
      ).map((SyllabusWord word) => word.word),
      <String>['dog'],
    );
    expect(
      syllabusWordIsLearned(
        bookMarked: false,
        inLearnedSet: false,
        knownLemma: true,
        deepMaster: false,
      ),
      isTrue,
    );
  });

  test('empty cloud samples are not shown as a mid score', () {
    final List<SixSkillPoint> points = parseSixSkills(<String, dynamic>{
      'dimensions': <Map<String, Object?>>[
        <String, Object?>{'dimension': 'vocab', 'score': 50, 'sample_count': 0},
        <String, Object?>{
          'dimension': 'listening',
          'score': 72,
          'sample_count': 4,
        },
      ],
    });
    expect(
      points.firstWhere((SixSkillPoint p) => p.id == 'vocab').practiced,
      isFalse,
    );
    expect(points.firstWhere((SixSkillPoint p) => p.id == 'vocab').score, 0);
    expect(
      points.firstWhere((SixSkillPoint p) => p.id == 'listening').score,
      72,
    );
    expect(
      points.firstWhere((SixSkillPoint p) => p.id == 'writing').practiced,
      isFalse,
    );
  });

  test('local estimate fills a skill only after practice', () {
    final List<SixSkillPoint> points = estimateSixSkills(
      vocabWords: 200,
      listenMinutes: 0,
      readMinutes: 150,
      speakingCount: 0,
    );
    expect(points.firstWhere((SixSkillPoint p) => p.id == 'vocab').score, 50);
    expect(
      points.firstWhere((SixSkillPoint p) => p.id == 'listening').practiced,
      isFalse,
    );
    expect(points.firstWhere((SixSkillPoint p) => p.id == 'reading').score, 50);
  });
}
