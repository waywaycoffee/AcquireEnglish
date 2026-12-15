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

Challenge challengeFor(ChunkSense c, ChunkTask task, int seed) {
  final others =
      chunkCourse
          .where(
            (s) =>
                s.phrase != c.phrase &&
                s.meaning != c.meaning &&
                s.answer != c.answer &&
                s.setup != c.setup,
          )
          .toList()
        ..shuffle(Random(seed));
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
          if (c.phrase == 'pick up')
            ...chunkCourse
                .where((s) => s.phrase == c.phrase && s != c)
                .map((s) => s.meaning)
          else
            ...others.take(2).map((s) => s.meaning),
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
