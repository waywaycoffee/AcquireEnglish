import 'dart:math' show Random;
import 'chunk_course.dart';

enum ChunkTask {
  meaning('选义'),
  blank('挖空'),
  judge('判断'),
  odd('找不同'),
  talk('对话');

  const ChunkTask(this.title);
  final String title;
}

typedef Challenge = ({
  String prompt,
  List<String> options,
  String answer,
  String reason,
});

Challenge challengeFor(
  ChunkSense c,
  ChunkTask task,
  int seed, {
  List<ChunkSense> lessons = chunkCourse,
}) {
  // Keep choices stable for a given question even when the library grows.
  final options = lessons.toList()..shuffle(Random(seed));
  final meanings = {c.meaning};
  final answers = {c.answer.toLowerCase()};
  final setups = {c.setup};
  final others = <ChunkSense>[];
  for (final item in options) {
    if (item.phrase.toLowerCase() == c.phrase.toLowerCase() ||
        meanings.contains(item.meaning) ||
        answers.contains(item.answer.toLowerCase()) ||
        setups.contains(item.setup))
      continue;
    meanings.add(item.meaning);
    answers.add(item.answer.toLowerCase());
    setups.add(item.setup);
    others.add(item);
    if (others.length >= 3 &&
        others.any((s) => s.scene == c.scene) &&
        others.any((s) => s.scene != c.scene))
      break;
  }
  final other = others.first;
  final answerIsTrue = seed.isEven;
  final meaning = answerIsTrue ? c.meaning : other.meaning;
  final related = others.where((s) => s.scene == c.scene).first;
  final outside = others.where((s) => s.scene != c.scene).first;
  final reason = '${c.example}\n${c.phrase} · ${c.meaning}';
  switch (task) {
    case ChunkTask.meaning:
      return (
        prompt: '这句话里的词组是什么意思？',
        options: [
          c.meaning,
          ...<String>{
            for (final candidate in lessons)
              if (candidate.phrase == c.phrase &&
                  candidate.meaning != c.meaning)
                candidate.meaning,
            ...others.map((s) => s.meaning),
          }.take(2),
        ]..shuffle(Random(seed + 1)),
        answer: c.meaning,
        reason: reason,
      );
    case ChunkTask.judge:
      return (
        prompt: '这里的 ${c.phrase} 表示「$meaning」吗？',
        options: ['对', '不对'],
        answer: answerIsTrue ? '对' : '不对',
        reason: reason,
      );
    case ChunkTask.blank:
      return (
        prompt: '补全刚才的表达 · ${c.meaning}',
        options: [c.answer, ...others.take(2).map((s) => s.answer)]
          ..shuffle(Random(seed + 2)),
        answer: c.answer,
        reason: reason,
      );
    case ChunkTask.odd:
      return (
        prompt: '按课程场景归类，哪一幕不属于「${c.scene}」？',
        options: [c.setup, related.setup, outside.setup]
          ..shuffle(Random(seed + 3)),
        answer: outside.setup,
        reason: '「${outside.setup}」来自${outside.scene}课。\n${outside.example}',
      );
    case ChunkTask.talk:
      throw ArgumentError('Open conversation has no fixed answer');
  }
}

List<ChunkSense> dailyScenes(
  List<ChunkSense> priority,
  int day, {
  List<ChunkSense> lessons = chunkCourse,
}) {
  final pool = lessons.toList()..shuffle(Random(day));
  return [
    for (final scene in [home, school, travel])
      [...priority, ...pool].firstWhere((c) => c.scene == scene),
  ];
}

String storyFor(List<ChunkSense> scenes) {
  final [a, b, c] = scenes;
  return 'At breakfast, Mia opens her time capsule. Inside are three notes.\n\n'
      'The first is from home. “${a.setup} ${a.example}”\n\n'
      'A classmate left the next one. “${b.setup} ${b.example}”\n\n'
      'The last one is a postcard. “${c.setup} ${c.example}”\n\n'
      'Mia finds a blank card. What would you write back?';
}

bool coversLessons(
  String story,
  List<ChunkSense> lessons,
  ChunkLibrary library,
) {
  final hits = findChunks(
    story.replaceAll('**', ''),
    library: library,
  ).toList();
  return lessons.every(
    (c) => hits.any((h) => h.senses.any((s) => s.id == c.id)),
  );
}

String tutorPlan(List<ChunkSense> lessons, {required bool support}) {
  final targets = lessons
      .map((c) => '${c.phrase} (${c.meaning}) — ${c.example}')
      .join('\n');
  final instruction = support
      ? 'Start with a short A2 model answer and two choices. Let the learner retry after a hint.'
      : 'Invite an original answer in a different setting. Ask a follow-up based on the actual reply.';
  return 'Practice these meanings in order, one turn per expression.\n$targets\n$instruction Ask one question at a time. Start with: ${lessons.first.question}';
}
