import 'package:common_learn_english/features/words/domain/scene_memory_rules.dart';
import 'package:common_learn_english/features/words/domain/sm2_scheduler.dart';
import 'package:common_learn_english/features/words/domain/syllabus_book.dart';
import 'package:common_learn_english/features/words/domain/vocab_entry.dart';
import 'package:common_learn_english/features/words/presentation/word_book_provider.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  WordOccurrence scene({
    String episodeId = 'ep-1',
    String course = 'Friends',
    int count = 2,
  }) =>
      WordOccurrence(
        episodeId: episodeId,
        course: course,
        episode: 'S01E01',
        time: '00:12',
        sentence: 'How you doing?',
        chinese: '',
        count: count,
        lineKeys: const <String>['12000'],
        contexts: const <WordContext>[
          WordContext(
            lineKey: '12000',
            time: '00:12',
            sentence: 'How you doing?',
            chinese: '',
            count: 1,
          ),
        ],
      );

  test('rejects remote cloud stubs as real scenes', () {
    expect(
      isRealSceneOccurrence(
        scene(episodeId: kRemoteCloudEpisodeId, course: '云同步'),
      ),
      isFalse,
    );
    expect(isRealSceneOccurrence(scene()), isTrue);
  });

  test('active scene memory requires favorite + real scene + not learned', () {
    final WordEntry active = WordEntry(
      word: 'ambition',
      favorite: true,
      occurrences: <WordOccurrence>[scene()],
    );
    expect(isActiveSceneMemoryWord(active), isTrue);
    expect(
      isActiveSceneMemoryWord(
        active.copyWith(scheduleStatus: VocabScheduleStatus.archived),
      ),
      isFalse,
    );
    expect(
      isActiveSceneMemoryWord(
        WordEntry(
          word: 'ghost',
          favorite: true,
          occurrences: const <WordOccurrence>[],
        ),
      ),
      isFalse,
    );
  });

  test('learned favorites stop highlighting', () {
    final WordEntry learned = WordEntry(
      word: 'settle',
      favorite: true,
      mastery: WordMastery.known,
      scheduleStatus: VocabScheduleStatus.archived,
      occurrences: <WordOccurrence>[scene()],
    );
    expect(isSceneMemoryLearned(learned), isTrue);
    expect(shouldHighlightSceneFavorite(learned), isFalse);
    expect(
      shouldHighlightSceneFavorite(
        WordEntry(
          word: 'settle',
          favorite: true,
          occurrences: <WordOccurrence>[scene()],
        ),
      ),
      isTrue,
    );
  });

  test('encounter totals and book titles', () {
    final WordEntry entry = WordEntry(
      word: 'ambition',
      favorite: true,
      occurrences: <WordOccurrence>[
        scene(episodeId: 'ep-1', count: 3),
        scene(episodeId: 'ep-2', count: 4),
        scene(episodeId: kRemoteCloudEpisodeId, course: '云同步', count: 9),
      ],
    );
    expect(realSceneCount(entry), 2);
    expect(realEncounterTimes(entry), 7);
    expect(
      wordBookTitlesForLemma('ambition', <SyllabusBook>[
        const SyllabusBook(
          id: 'cet4',
          title: '四级核心',
          examTag: 'CET4',
          words: <SyllabusWord>[SyllabusWord(word: 'ambition')],
        ),
        const SyllabusBook(
          id: kSceneMemoryBookId,
          title: kSceneMemoryBookTitle,
          examTag: 'SCENE',
          words: <SyllabusWord>[SyllabusWord(word: 'ambition')],
          builtin: false,
        ),
      ]),
      <String>['四级核心'],
    );
  });

  test('cloud vocab with lesson id rebuilds a real occurrence', () {
    final WordOccurrence? o = occurrenceFromCloudVocab(
      courseId: 'Friends',
      lessonId: 'ep-99',
      contextSentence: 'We were on a break!',
    );
    expect(o, isNotNull);
    expect(isRealSceneOccurrence(o!), isTrue);
    expect(
      occurrenceFromCloudVocab(
        courseId: null,
        lessonId: kRemoteCloudEpisodeId,
        contextSentence: 'x',
      ),
      isNull,
    );
  });

  test('encounter progress / due / letter helpers', () {
    final WordEntry due = WordEntry(
      word: 'ambition',
      favorite: true,
      dueAtMs: DateTime.now().millisecondsSinceEpoch - 1000,
      occurrences: <WordOccurrence>[
        scene(episodeId: 'ep-1', count: 4),
        scene(episodeId: 'ep-2', count: 4),
      ],
    );
    expect(sceneEncounterProgress(due), kSceneMemoryEncounterGoal);
    expect(isSceneMemoryDue(due), isTrue);
    expect(sceneMemoryLetter('ambition'), 'A');
    expect(sceneMemoryLetter('7-up'), '#');
    expect(sceneMemorySourceKind(scene()), '视频');
  });
}
