import 'package:common_learn_english/features/reading/domain/reading_doc.dart';
import 'package:common_learn_english/features/reading/domain/reading_series_slice.dart';
import 'package:common_learn_english/features/reading/domain/reading_slice_splitter.dart';
import 'package:flutter_test/flutter_test.dart';

String _paragraph(int words, {String seed = 'word'}) {
  final List<String> out = <String>[];
  for (int i = 0; i < words; i++) {
    out.add(i == words - 1 ? '$seed$i.' : '$seed$i');
  }
  return out.join(' ');
}

String _book({int paragraphs = 40, int words = 90}) => <String>[
  for (int i = 0; i < paragraphs; i++) _paragraph(words, seed: 'p$i'),
].join('\n\n');

int _words(String t) =>
    t.split(RegExp(r'\s+')).where((String w) => w.isNotEmpty).length;

void main() {
  group('splitReadingSeries', () {
    test('keeps slices within 400–800 words on paragraph boundaries', () {
      final String text = _book();
      final List<ReadingSeriesSlice> slices = splitReadingSeries(
        seriesId: 'b',
        title: 'B',
        rawText: text,
      );
      expect(slices.length, greaterThan(3));
      for (final ReadingSeriesSlice s in slices) {
        expect(s.wordCount, _words(s.plainText));
        expect(s.wordCount, lessThanOrEqualTo(kReadingSliceHardMaxWords));
        // Every slice but a short tail respects the floor.
        if (s.sliceIndex < slices.length - 1) {
          expect(s.wordCount, greaterThanOrEqualTo(kReadingSliceMinWords));
          expect(s.wordCount, lessThanOrEqualTo(kReadingSliceMaxWords));
        }
        // Boundary == whole paragraphs: ends on a sentence terminator.
        expect(s.plainText.trimRight().endsWith('.'), isTrue);
        expect(s.sliceTotal, slices.length);
      }
    });

    test('slices tile the book in order without losing words', () {
      final String text = _book(paragraphs: 25, words: 70);
      final List<ReadingSeriesSlice> slices = splitReadingSeries(
        seriesId: 'b',
        title: 'B',
        rawText: text,
      );
      final int total = slices.fold<int>(
        0,
        (int sum, ReadingSeriesSlice s) => sum + s.wordCount,
      );
      expect(total, _words(text));
      for (int i = 1; i < slices.length; i++) {
        expect(slices[i].charStart, greaterThanOrEqualTo(slices[i - 1].charEnd));
      }
      expect(slices.map((ReadingSeriesSlice s) => s.sliceIndex), <int>[
        for (int i = 0; i < slices.length; i++) i,
      ]);
    });

    test('splits an oversized paragraph on sentence ends', () {
      final String sentenceBlob = List<String>.generate(
        200,
        (int i) => 'Sentence number $i is here now.',
      ).join(' ');
      expect(_words(sentenceBlob), greaterThan(kReadingSliceMaxWords));
      final List<ReadingSeriesSlice> slices = splitReadingSeries(
        seriesId: 'b',
        title: 'B',
        rawText: sentenceBlob,
      );
      expect(slices.length, greaterThan(1));
      for (final ReadingSeriesSlice s in slices) {
        expect(s.wordCount, lessThanOrEqualTo(kReadingSliceMaxWords));
        expect(s.plainText.endsWith('.'), isTrue);
      }
    });

    test('closes before a chapter heading once the floor is met', () {
      final String text = <String>[
        'Chapter 1',
        for (int i = 0; i < 6; i++) _paragraph(90),
        'Chapter 2',
        for (int i = 0; i < 6; i++) _paragraph(90),
      ].join('\n\n');
      final List<ReadingSeriesSlice> slices = splitReadingSeries(
        seriesId: 'b',
        title: 'B',
        rawText: text,
      );
      final ReadingSeriesSlice second = slices.firstWhere(
        (ReadingSeriesSlice s) => s.plainText.startsWith('Chapter 2'),
      );
      expect(second.chapterRef, startsWith('Chapter 2'));
      expect(slices.first.chapterRef, startsWith('Chapter 1'));
    });

    test('merges a short tail into the previous slice', () {
      final String text = <String>[
        for (int i = 0; i < 7; i++) _paragraph(100),
        _paragraph(60, seed: 'tail'),
      ].join('\n\n');
      final List<ReadingSeriesSlice> slices = splitReadingSeries(
        seriesId: 'b',
        title: 'B',
        rawText: text,
      );
      expect(slices.last.wordCount, greaterThanOrEqualTo(60));
      expect(slices.last.plainText.contains('tail59.'), isTrue);
      expect(
        slices.where((ReadingSeriesSlice s) => s.wordCount < 100),
        isEmpty,
      );
    });

    test('series candidates need a body and ≥ $kReadingSeriesMinWords words', () {
      final ReadingDoc shortDoc = ReadingDoc(
        id: 's',
        title: 'Short',
        sourceType: ReadingSourceType.import,
        plainText: _paragraph(300),
      );
      final ReadingDoc longDoc = ReadingDoc(
        id: 'l',
        title: 'Long',
        sourceType: ReadingSourceType.import,
        plainText: _book(),
      );
      expect(isReadingSeriesCandidate(shortDoc), isFalse);
      expect(readingSeriesSlicesFor(shortDoc), isEmpty);
      expect(isReadingSeriesCandidate(longDoc), isTrue);
      expect(readingSeriesSlicesFor(longDoc).length, greaterThan(1));
      // Memoized.
      expect(
        identical(readingSeriesSlicesFor(longDoc), readingSeriesSlicesFor(longDoc)),
        isTrue,
      );
    });

    test('skips copyright / preface so slice 1 starts at Chapter 1', () {
      final String front = <String>[
        'ISBN 0-590-35340-3',
        _paragraph(120, seed: 'meta'),
        'Printed in U.S.A.',
        _paragraph(80, seed: 'blurb'),
      ].join('\n\n');
      final String body = <String>[
        'Chapter 1',
        for (int i = 0; i < 6; i++) _paragraph(90, seed: 'c1'),
        'Chapter 2',
        for (int i = 0; i < 6; i++) _paragraph(90, seed: 'c2'),
      ].join('\n\n');
      final String text = '$front\n\n$body';
      final List<ReadingSeriesSlice> slices = splitReadingSeries(
        seriesId: 'hp',
        title: 'HP',
        rawText: text,
      );
      expect(slices.first.plainText, startsWith('Chapter 1'));
      expect(slices.first.plainText.contains('ISBN'), isFalse);
      expect(slices.first.chapterRef, startsWith('Chapter 1'));
    });

    test('offset → slice index', () {
      final List<ReadingSeriesSlice> slices = splitReadingSeries(
        seriesId: 'b',
        title: 'B',
        rawText: _book(),
      );
      expect(readingSliceIndexForOffset(slices, 0), 0);
      expect(
        readingSliceIndexForOffset(slices, slices[2].charStart + 5),
        2,
      );
      expect(readingSliceIndexForOffset(slices, 1 << 30), slices.length - 1);
    });
  });

  group('ReadingSeriesProgress unlock', () {
    const String d1 = '2026-11-29';
    const String d2 = '2026-11-30';
    ReadingSeriesProgress fresh() =>
        const ReadingSeriesProgress(seriesId: 'b', total: 5);

    test('sequential unlock: nothing past the frontier opens', () {
      final ReadingSeriesProgress p = fresh();
      expect(p.canOpen(0), isTrue);
      expect(p.canOpen(1), isFalse);
      final ReadingSeriesProgress after = p.completeSlice(0, today: d1);
      expect(after.completed, 1);
      expect(after.canOpen(1), isTrue);
      expect(after.canOpen(2), isFalse);
    });

    test('re-reading a finished slice does not advance', () {
      final ReadingSeriesProgress p = fresh()
          .completeSlice(0, today: d1)
          .completeSlice(0, today: d1, correct: 3, questions: 3);
      expect(p.completed, 1);
      expect(p.scores[0], <int>[3, 3]);
    });

    test('daily gate: next slice waits until tomorrow', () {
      final ReadingSeriesProgress p = fresh().completeSlice(0, today: d1);
      expect(p.isDailyGated(d1), isTrue);
      expect(p.isDailyGated(d2), isFalse);
    });

    test('free 再读一片 once per day, covering only the slice it unlocked', () {
      ReadingSeriesProgress p = fresh().completeSlice(0, today: d1);
      expect(p.canGrantFreeExtra(d1), isTrue);
      p = p.grantExtra(d1);
      expect(p.isExtraOpen(d1), isTrue);
      expect(p.isDailyGated(d1), isFalse);
      expect(p.canGrantFreeExtra(d1), isFalse);

      // Finishing the extra slice gates again today and cannot re-grant.
      p = p.completeSlice(1, today: d1);
      expect(p.completed, 2);
      expect(p.isExtraOpen(d1), isFalse);
      expect(p.isDailyGated(d1), isTrue);
      expect(p.canGrantFreeExtra(d1), isFalse);

      // Tomorrow resets.
      expect(p.isDailyGated(d2), isFalse);
      expect(p.canGrantFreeExtra(d2), isTrue);
    });

    test('finishing the last slice finishes the series', () {
      ReadingSeriesProgress p = fresh();
      for (int i = 0; i < 5; i++) {
        p = p.completeSlice(i, today: 'day$i');
      }
      expect(p.finished, isTrue);
      expect(p.fractionDone, 1.0);
      expect(p.isDailyGated('day4'), isFalse);
      expect(p.canOpen(4), isTrue);
      expect(p.canOpen(5), isFalse);
    });

    test('quota credit is once per slice per day', () {
      ReadingSeriesProgress p = fresh();
      expect(p.wasCredited(d1, 0), isFalse);
      p = p.markCredited(d1, 0);
      expect(p.wasCredited(d1, 0), isTrue);
      expect(p.wasCredited(d1, 1), isFalse);
      // Yesterday's keys are pruned.
      p = p.markCredited(d2, 1);
      expect(p.wasCredited(d1, 0), isFalse);
    });

    test('json round trip', () {
      final ReadingSeriesProgress p = fresh()
          .completeSlice(0, today: d1, correct: 2, questions: 3)
          .markCredited(d1, 0)
          .grantExtra(d1);
      final ReadingSeriesProgress back = ReadingSeriesProgress.fromJson(
        p.toJson().map((String k, Object? v) => MapEntry<String, dynamic>(k, v)),
      );
      expect(back.completed, p.completed);
      expect(back.lastDoneDay, d1);
      expect(back.extraDay, d1);
      expect(back.scores[0], <int>[2, 3]);
      expect(back.wasCredited(d1, 0), isTrue);
    });

    test('practice pass bar is 60%', () {
      expect(readingSlicePracticePassed(2, 3), isTrue);
      expect(readingSlicePracticePassed(1, 3), isFalse);
      expect(readingSlicePracticePassed(0, 0), isFalse);
    });
  });
}
