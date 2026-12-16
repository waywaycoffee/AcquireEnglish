import 'package:common_learn_english/features/reading/domain/book_lesson_plan.dart';
import 'package:common_learn_english/features/reading/domain/companion_dialogue.dart';
import 'package:common_learn_english/features/reading/domain/companion_review.dart';
import 'package:common_learn_english/features/reading/domain/reading_guide.dart';
import 'package:common_learn_english/features/reading/domain/tap_picture_book.dart';
import 'package:flutter_test/flutter_test.dart';

const String _body =
    'Barack made a big speech in 2004. '
    'He saw ways to help the United States be a better nation. '
    'He asked all Americans to work together. '
    'He spoke about peaceful ways to solve problems.';
const List<String> _photo = <String>[
  'ORAV LOBAATTN OBAVEA ARAMA',
  'Barack giving an important speech',
  'OROBAMAOBAMA nASOBAMA ERRYA KARDE OBAMA OBAMA BA,',
  _body,
];

const List<String> _credits = <String>[
  'A Clown Face',
  'Illustrated by',
  'Darcy Tom',
  'Correlation',
  'Fountas & Pinnell',
  'DRA',
  'Reading Recovery9-10',
];

TapPicturePage _cached(
  String title,
  int number,
  String line, {
  bool onlyTokens = false,
  String? updatedText,
}) {
  final List<String> words = line.split(' ');
  final List<Map<String, dynamic>> tokens = <Map<String, dynamic>>[
    for (int i = 0; i < words.length; i++)
      <String, dynamic>{
        'text': words[i],
        'start': i.toDouble(),
        'duration': .3,
      },
  ];
  return TapPictureBookMedia.fromJson(<String, dynamic>{
    'title': title,
    'pages': <Map<String, dynamic>>[
      <String, dynamic>{
        'index': number,
        'image_url': 'https://example.test/page.jpg',
        'enText': onlyTokens ? '' : (updatedText ?? line),
        'zhText': '旧缓存翻译',
        'words': tokens,
        'word_timings': tokens,
        'english_audio_url': 'https://example.test/page.mp3',
      },
    ],
  }).pages.single;
}

void main() {
  test(
    'misspelled and wrapped bylines are not tasks, even without a level table',
    () {
      for (final label in [
        'llustrated by',
        'IIlustrated by',
        '1llustrated by',
        'Illustrations by',
        'Illustrated\nby',
        'Written\nby',
        'Photos by',
      ]) {
        final text = 'Our Road\n$label\nSam Grey';
        expect(
          companionIsCreditsPage(text, title: 'Our Road'),
          isTrue,
          reason: label,
        );
        expect(
          bookCaption(text.split('\n'), title: 'Our Road'),
          isEmpty,
          reason: label,
        );
      }
      const seen =
          'A Clown Face llustrated by Darcy Tom Correlation Fountas & Pinnell DRA Reading Recovery9-10';
      final page = _cached('A Clown Face', 13, seen);
      expect(page.isCreditsPage, isTrue);
      expect(companionWords(page.enText), isEmpty);
      expect(page.wordTimings, isEmpty);
      const realSentence = 'That story was illustrated by my aunt.';
      expect(companionBookText(realSentence, title: 'Our Road'), realSentence);
    },
  );

  test(
    'page 13/17 removes both photo bands and their caption before reading',
    () {
      final String merged = _photo.join(' ');
      final String text = companionBookText(merged, title: 'Barack Obama');
      expect(text, _body);
      expect(bookCaption(_photo, title: 'Barack Obama'), text);
      expect(
        bookCaption(<String>[_photo[1], _body], title: 'Barack Obama'),
        text,
      );
      expect(usablePageText(merged), isFalse);
      expect(companionIsCreditsPage(merged, title: 'Barack Obama'), isFalse);
      expect(companionBookText(text, title: 'Barack Obama'), text);
      expect(
        ReadingGuide(text).opening,
        contains('Barack made a big speech in 2004.'),
      );
      expect(companionWords(text), isNot(contains('giving')));
      expect(companionWords(text), contains('Americans'));
      expect(
        companionPageText('$merged\n他发表了演讲。', title: 'Barack Obama'),
        '$_body\n他发表了演讲。',
      );
    },
  );

  test('picture-only covers and illustrations remain available for chat', () {
    for (final int pageIndex in <int>[1, 7]) {
      final TapPicturePage page = TapPicturePage.fromJson(<String, dynamic>{
        'index': pageIndex,
        'image_url': 'https://example.test/blank.jpg',
        'zhText': '旧缓存翻译',
      }, title: 'A Clown Face');
      expect(page.imageUrl, isNotEmpty);
      expect(page.isCreditsPage, isFalse);
      expect(page.enText, isEmpty);
      expect(companionIsCreditsPage('   \n', title: 'A Clown Face'), isFalse);
      expect(
        companionIsCreditsPage('x k z l y', title: 'A Clown Face'),
        isFalse,
      );
      expect(companionPageText(page.zhText, title: 'A Clown Face'), isEmpty);
    }
  });

  test('an updated caption cannot bring back stale photo tokens', () {
    final TapPicturePage page = _cached(
      'Barack Obama',
      13,
      _photo.join(' '),
      updatedText: _body,
    );
    expect(page.enText, _body);
    expect(TapKaraokeClock.captionTokens(page).join(' '), _body);
    expect(page.words.map((TapPictureWord w) => w.text).join(' '), _body);
    expect(
      page.wordTimings.first.start,
      _photo.take(3).join(' ').split(' ').length,
    );
  });

  test('already clean narration keeps its original start and sparse taps', () {
    final TapPicturePage page = TapPicturePage.fromJson(<String, dynamic>{
      'enText': _body,
      'words': <Map<String, dynamic>>[
        <String, dynamic>{'text': 'speech'},
      ],
      'wordTimings': <Map<String, dynamic>>[
        <String, dynamic>{'text': 'Barack', 'start': .4},
        <String, dynamic>{'text': 'made', 'start': .8},
      ],
    }, title: 'Barack Obama');
    expect(page.words.single.text, 'speech');
    expect(page.wordTimings.first.start, .4);
  });

  for (final bool onlyTokens in <bool>[false, true]) {
    test(
      'cached page retains narration clock, first real name and page number (tokens only $onlyTokens)',
      () {
        final TapPicturePage page = _cached(
          'Barack Obama',
          13,
          _photo.join(' '),
          onlyTokens: onlyTokens,
        );
        expect(page.enText, _body);
        expect(page.index, 13);
        expect(page.imageUrl, 'https://example.test/page.jpg');
        expect(page.englishAudioUrl, isNotEmpty);
        expect(
          page.wordTimings.first.start,
          _photo.take(3).join(' ').split(' ').length,
        );
        expect(page.words.map((TapPictureWord w) => w.text).join(' '), _body);
        expect(TapKaraokeClock.captionTokens(page).join(' '), _body);
      },
    );

    test(
      'page 13/13 discards names and leveling tables across cached fields (tokens only $onlyTokens)',
      () {
        final TapPicturePage page = _cached(
          'A Clown Face',
          13,
          _credits.join(' '),
          onlyTokens: onlyTokens,
        );
        expect(page.isCreditsPage, isTrue);
        expect(page.index, 13);
        expect(page.enText, isEmpty);
        expect(page.zhText, isEmpty);
        expect(page.englishAudioUrl, 'https://example.test/page.mp3');
        expect(page.words, isEmpty);
        expect(TapKaraokeClock.captionTokens(page), isEmpty);
        expect(ReadingGuide(page.enText).opening, isNull);
      },
    );
  }

  test(
    'classifies the entire credits block before throwing away any individual OCR lines',
    () {
      for (final String separator in <String>[' ', '\n']) {
        final String credits = _credits.join(separator);
        expect(companionIsCreditsPage(credits, title: 'A Clown Face'), isTrue);
        expect(
          companionPageText('$credits\n小丑的脸', title: 'A Clown Face'),
          isEmpty,
        );
        expect(canTeachBookText(credits), isFalse);
        expect(bookCaption(credits.split('\n')), isEmpty);
      }
      expect(companionIsCreditsPage('', title: 'A Clown Face'), isFalse);
      expect(
        companionIsCreditsPage('My Dog\nLevel A\n9', title: 'My Dog'),
        isTrue,
      );
      expect(companionIsCreditsPage('My Dog Level A', title: 'My Dog'), isTrue);
      expect(companionPageText('仅有译文', title: 'My Dog'), isEmpty);
      expect(
        companionIsCreditsPage('A Clown Face', title: 'A Clown Face'),
        isTrue,
      );
    },
  );

  test(
    'retains mixed-page stories, dialogue, labels and years across other books',
    () {
      expect(
        bookCaption(<String>[
          'A Quiet Town',
          'Written by Chris Lane',
          'Illustrated by D. Stone',
          'Our town opened a library in 1984.',
          'A Quiet Town • Level G',
          '8',
        ], title: 'A Quiet Town'),
        'Our town opened a library in 1984.',
      );
      const String ordinary =
          '“STOP!” shouted Sam. I saw NASA in 2004. Red. '
          'The letter was written by my friend. DO IT NOW! GO GO GO!';
      expect(companionBookText(ordinary, title: 'Travel'), ordinary);
      expect(
        companionBookText('3 cats sleep. 10 dogs play.', title: 'Pets'),
        '3 cats sleep. 10 dogs play.',
      );
    },
  );

  test(
    'whole-book questions use only story text and the original page index',
    () {
      final BookLessonPlan plan = BookLessonPlan.build(
        level: 'E',
        title: 'A Clown Face',
        pages: <String>['A Clown Face', _photo.join(' '), _credits.join(' ')],
      );
      expect(plan.scenes, isNotEmpty);
      for (final BookPrompt scene in plan.scenes) {
        expect(scene.pageIndex, 1);
        expect(_body, contains(scene.sentence));
      }
      for (final BookCheck check in plan.checks) {
        expect(check.pageIndex, 1);
        expect(_body, contains(check.evidence));
      }
    },
  );
}
