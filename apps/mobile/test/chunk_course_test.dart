import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:common_learn_english/features/phrases/presentation/phrase_book_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:common_learn_english/features/phrases/domain/chunk_course.dart';
import 'package:common_learn_english/features/phrases/domain/chunk_practice.dart';
import 'package:common_learn_english/features/player/presentation/widgets/subtitle_chunk_highlight.dart';

void main() {
  test('pilot covers 30 stable cards and 240 bilingual examples', () {
    expect(chunkCourse.length, 30);
    final ids = <String>{};
    for (final c in chunkCourse) {
      expect(c.skill?.phases.length, 4, reason: c.id);
      expect(c.skill?.examples.length, 8, reason: c.id);
      for (int i = 0; i < 8; i++) {
        final item = c.at(i);
        expect(ids.add(item.example), isTrue, reason: item.example);
        expect(item.cardId, c.cardId);
        expect(item.active!.zh, isNotEmpty);
        expect(item.answer, isNotEmpty);
        expect(item.blank, contains('___'));
      }
      expect(c.at(8).example, c.at(0).example);
    }
  });
  test('split tap targets, antecedent and ambiguous pronouns', () {
    final marks = sceneMarks(
      'Ben dropped his hat. He picked it up.'.split(' '),
      defaultLibrary,
    );
    expect(marks.keys, [5, 7]);
    expect(marks[5]!.senses.single.id, 'pick.lift');
    expect(findChunks('Pick it up.').single.senses.length, 3);
    expect(
      findChunks('Dad picks me up after school.').single.senses.single.id,
      'pick.collect',
    );
  });

  test('walk invitations share one card across eight contexts', () {
    final sense = findChunks("Let's go for a walk.").single.senses.single;
    expect(sense.id, 'walk');
    expect({for (int i = 0; i < 8; i++) sense.at(i).example}, hasLength(8));
    expect(sense.at(8).example, sense.at(0).example);
    for (int i = 0; i < 8; i++) {
      expect(sense.at(i).cardId, sense.cardId);
      expect(sense.at(i).answer, 'take a walk');
    }
    expect(
      sense.skill!.phases.every(
        (p) => p.responses.isNotEmpty && p.action.isNotEmpty,
      ),
      isTrue,
    );
  });
  test(
    'same spelling keeps separate progress; duplicates and archive restore',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final book = container.read(phraseBookProvider.notifier);
      final a = chunkCourse.first, b = chunkCourse[1];
      await book.studySense(
        a,
        result: PhraseReviewResult.needPractice,
        source: 'Pick me up at school.',
      );
      await book.studySense(b, result: PhraseReviewResult.canUse);
      await book.studySense(a);
      book.archivePhrase(a.cardId);
      await book.studySense(a);
      final rows = container.read(phraseBookProvider);
      expect(rows, hasLength(2));
      final first = rows.singleWhere((e) => e.id == a.cardId);
      expect(first.archived, isFalse);
      expect(first.note, 'Pick me up at school.');
      expect(first.lapseCount, 1);
      expect(first.isDue(), isTrue);
      expect(rows.singleWhere((e) => e.id == b.cardId).isDue(), isFalse);
    },
  );
  test('every course example resolves to its own sense and has a cloze', () {
    expect(chunkCourse.length, 30);
    expect(chunkCourse.map((c) => c.cardId).toSet(), hasLength(30));
    for (final c in chunkCourse) {
      expect(contextualLessons(c.example), contains(c), reason: c.example);
      expect(c.blank, contains('___'));
      expect(c.answer, isNotEmpty);
    }
  });
  test('separate meanings, ambiguity, tense and punctuation', () {
    expect(contextualLessons('She picked up Spanish.').single.id, 'pick.learn');
    expect(
      contextualLessons('Pick them up at school.').single.id,
      'pick.collect',
    );
    expect(contextualLessons('I picked the pencil up.').single.id, 'pick.lift');
    expect(contextualLessons("I'll pick it up."), hasLength(3));
    expect(contextualLessons('Take. A break.'), isEmpty);
    expect(contextualLessons('She made a decision.').single.id, 'decision');
    expect(contextualLessons('They picked ten fish up.'), isEmpty);
  });
  test('object of a split verb stays unmarked', () {
    final h = SubtitleChunkHighlighter([], includeCourse: true);
    expect(h.matchLine('Please pick it up.').keys, [1, 3]);
    expect(h.marksForLine('Please pick it up.').map((m) => m.startToken), [
      1,
      3,
    ]);
    expect(SubtitleChunkHighlighter([]).matchLine('pick it up'), isEmpty);
  });
  test('all choices have exactly one keyed answer', () {
    for (final c in chunkCourse) {
      for (final task in ChunkTask.values.take(4)) {
        for (int seed = 0; seed < 10; seed++) {
          final q = challengeFor(c, task, seed);
          expect(q.options.toSet(), hasLength(q.options.length));
          expect(q.options, contains(q.answer));
        }
      }
    }
  });
  test('story uses preferred scenes and deterministic fallback', () {
    final daily = dailyScenes([chunkCourse.first], 123);
    expect(daily.map((c) => c.scene), [home, school, travel]);
    expect(daily, contains(chunkCourse.first));
    expect(storyFor(dailyScenes([chunkCourse.first], 123)), storyFor(daily));
    for (final c in daily) expect(storyFor(daily), contains(c.example));
  });
}
