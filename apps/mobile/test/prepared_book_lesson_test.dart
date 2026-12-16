import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:common_learn_english/features/reading/domain/tap_picture_book.dart';
import 'package:common_learn_english/features/reading/domain/tap_picture_book_export.dart';
import 'package:common_learn_english/features/reading/domain/book_lesson.dart';
import 'package:common_learn_english/features/reading/domain/book_lesson_plan.dart';
import 'package:common_learn_english/features/reading/domain/prepared_book_lesson.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Data = Map<String, Object?>;

const List<String> _words = <String>[
  'hungry',
  'cold',
  'happy',
  'hot',
  'wet',
  'dry',
  'small',
  'lonely',
];
final List<String> _pages = <String>[
  'Illustrated by Darcy.',
  for (final String word in _words) 'Fox  was  $word!',
];
_Data _pack() => <String, Object?>{
  'version': 1,
  'fingerprint': 'd' * 64,
  'book_id': 'fox',
  'page_count': _pages.length,
  'genre': 'story',
  'goals': <Map<String, String>>[
    <String, String>{'en': 'Name feelings.', 'zh': '说出感受。'},
  ],
  'reflection': <String, String>{
    'en': 'How did you feel today?',
    'zh': '你今天感觉如何？',
  },
  'scenes': <Map<String, Object?>>[
    for (int i = 0; i < _words.length; i++)
      <String, Object?>{
        'kind': 'feeling',
        'page': i + 1,
        'word': _words[i],
        'sentence': 'Fox was ${_words[i]}.',
        'question': 'How did Fox feel on page ${i + 2}?',
        'question_zh': '第${i + 2}页，小狐狸感觉怎样？',
        'answer': _words[i],
        'hint': 'Look after was.',
        'hint_zh': '看看 was 后面的词。',
        'model': 'Fox was ${_words[i]}.',
        'explain': 'This word describes a feeling.',
        'explain_zh': '这里用 ${_words[i]} 描述感受。',
        'follow_up': 'What caused that feeling?',
        'follow_up_zh': '为什么会有这种感受？',
      },
  ],
  'checks': <Map<String, Object?>>[
    for (int i = 0; i < _words.length; i++)
      <String, Object?>{
        'page': i + 1,
        'word': _words[i],
        'evidence': 'Fox was ${_words[i]}.',
        'question': 'Which word fits page ${i + 2}?',
        'question_zh': '第${i + 2}页缺了哪个词？',
        'options': <String>[_words[i], 'sad', 'tall'],
        'correct_index': 0,
        'explain': 'The clue follows was.',
        'explain_zh': '依据是 was 后面的词。',
      },
  ],
};
PreparedBookLesson? _parse(_Data data) =>
    PreparedBookLesson.tryParse(data, bookId: 'fox', pages: _pages);
void main() {
  test('wrong facts, help and a timed nudge share one story hint', () {
    final plan = _parse(
      _pack(),
    )!.build(minutes: 5, variation: 0, reviewWords: const <String>[]);
    BookLesson start([BookLesson? previous]) => BookLesson(
      title: 'Fox',
      level: 'B',
      plan: plan,
      previous: previous?.snapshot(),
      resume: previous != null,
    );
    for (final pair in [('sad', 'I do not know'), ('I do not know', 'tall')]) {
      final first = start();
      expect(first.answer(pair.$1), 'Look after was.');
      final next = start(first);
      expect(next.offerStoryHint(), isNull);
      expect(next.answer(pair.$2), contains('Fox was hungry.'));
      expect(next.echoing, isTrue);
      expect(next.attempts, 0);
    }
    final nudged = start();
    expect(nudged.offerStoryHint(), 'Look after was.');
    expect(nudged.offerStoryHint(), isNull);
    expect(nudged.answer('I do not know'), contains('Fox was hungry.'));
  });

  test(
    'supplemental OCR is bound to the original edition and exported separately',
    () {
      final rows = <Map<String, Object?>>[
        for (int i = 0; i < _pages.length; i++)
          <String, Object?>{'index': i + 1, 'image': 'p$i.jpg', 'enText': ''},
      ];
      final digest = sha256
          .convert(
            utf8.encode(
              jsonEncode([
                for (final row in rows)
                  [row['index'], row['image'], row['enText']],
              ]),
            ),
          )
          .toString();
      final raw = <String, dynamic>{
        'book_id': 'fox',
        'pages': rows,
        'title': 'The Fox',
        'prepared_course': <String, Object?>{
          ..._pack(),
          'page_digest': digest,
          'source_pages': _pages,
        },
      };
      final book = TapPictureBookMedia.fromJson(raw);
      expect(book.coursePages.first, isEmpty);
      expect(book.missingCaption(0), isNull);
      expect(book.missingCaption(1), 'Fox was hungry!');
      expect(book.missingCaption(-1), isNull);
      expect(book.pages[1].enText, isEmpty);
      expect(book.coursePages[1], 'Fox was hungry!');
      expect(TapPictureBookExportBuilder.knowledgeText(book), contains('说出感受'));
      expect(
        TapPictureBookExportBuilder.quizItems(book).first.evidence,
        'Fox was hungry.',
      );
      rows[1]['image'] = 'another-edition.jpg';
      final revised = TapPictureBookMedia.fromJson(raw);
      expect(revised.preparedCourse, isNull);
      expect(revised.coursePages, isEmpty);
    },
  );
  test(
    'reject corrupt, ungrounded, ambiguous or repeated questions as a unit',
    () {
      for (final Map<String, Object?> patch in <_Data>[
        <String, Object?>{'page': 0},
        <String, Object?>{'evidence': 'Fox fell down.'},
        <String, Object?>{'correct_index': 1},
        <String, Object?>{
          'options': <String>['hungry', 'Hungry'],
        },
        <String, Object?>{'question': 'x' * 500},
        <String, Object?>{'question': 'How did Fox feel on page 2?'},
      ]) {
        final Map<String, Object?> pack = _pack();
        (pack['checks']! as List<_Data>).first.addAll(patch);
        expect(_parse(pack), isNull);
      }
      expect(_parse(_pack()..['book_id'] = 'other'), isNull);
      expect(_parse(_pack()..['fingerprint'] = 'oops'), isNull);
    },
  );
  test('time budget, stable rereads, page spread and prior weak word', () {
    final PreparedBookLesson prepared = _parse(_pack())!;
    expect(prepared.goals(chineseTeacher: true), <String>['说出感受。']);
    expect(prepared.keywords, _words);
    for (final int minutes in <int>[5, 10, 15, 20]) {
      final BookLessonPlan plan = prepared.build(
        minutes: minutes,
        variation: 1,
        reviewWords: <String>['wet'],
      );
      expect(plan.scenes.length, minutes * 2 ~/ 5);
      final pages = plan.scenes.map((BookPrompt s) => s.pageIndex);
      expect(
        plan.checks.every(
          (BookCheck c) => c.word == 'wet' || pages.contains(c.pageIndex),
        ),
        isTrue,
      );
      expect(plan.scenes.first.pageIndex, 1);
      expect(plan.scenes.last.pageIndex, 8);
      expect(plan.checks.first.word, 'wet');
      expect(plan.review!.pageIndex, 5);
    }
  });
  test(
    'one cursor, English echo, Chinese scaffolding, evidence and finite finish',
    () {
      final BookLessonPlan plan = _parse(
        _pack(),
      )!.build(minutes: 5, variation: 0, reviewWords: <String>[]);
      BookLesson start({bool zh = false, BookLesson? previous}) => BookLesson(
        title: 'Fox',
        level: 'B',
        plan: plan,
        chineseTeacher: zh,
        previous: previous?.snapshot(),
        resume: previous != null,
      );
      final BookLesson en = start();
      expect(en.opening, contains('How did Fox feel'));
      expect(en.opening, isNot(contains('hungry')));
      expect(en.answer('sad'), 'Look after was.');
      final BookLesson zh = start(zh: true, previous: en);
      expect(zh.question, contains('小狐狸'));
      expect(zh.answer('tall'), contains('跟我读。Fox was hungry.'));
      zh.answer('Fox was hungry.');
      expect(zh.pageIndex, 8);
      expect(zh.answer('lonely'), contains('自己的话'));
      expect(zh.answer('他很孤单'), contains('为什么会有这种感受'));
      expect(zh.answer('他自己一个人'), contains('描述感受'));
      zh.skip();
      expect(zh.checkQuestion, contains('缺了哪个词'));
      expect(zh.tutorPrompt('What does hungry mean?'), isNull);
      expect(zh.answer('What does hungry mean?'), isNot(contains('依据是')));
      expect(zh.answer('B'), contains('Fox was hungry.'));
      expect(zh.weak, <String>['hungry']);
      expect(zh.answer('A'), contains('依据是'));
      expect(zh.correct, 0);
      expect(zh.question, '你今天感觉如何？');
      zh.answer('开心');
      expect(zh.finished, isTrue);
      expect(zh.answer('next'), zh.summary);
    },
  );
}
