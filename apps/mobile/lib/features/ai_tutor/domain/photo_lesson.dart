import '../../phrases/domain/chunk_course.dart';
import 'photo_scene.dart';
import 'photo_coach_line.dart';

/// Local plan. Never send the image path or treat an example as visual evidence.
class PhotoLesson {
  PhotoLesson(
    this.path,
    this.words,
    this.corpus, {
    this.sense,
    this.level = 0,
    this.hazard = false,
    this.recognized = const <String>[],
  }) : assert(words.isNotEmpty, 'Missing photo labels');

  final ChunkSense? sense;
  final int level;
  final bool hazard;
  final List<String> recognized;
  final String path;

  static bool mentions(String line, String label) => RegExp(
    r'\b' + RegExp.escape(label.trim()) + r's?\b',
    caseSensitive: false,
  ).hasMatch(line);

  String? get target {
    if (cautious || sense == null) return null;
    final line = practiceLine(sense!, words.first);
    return mentions(line, words.first) ? line : null;
  }

  String get _another => mentions(sense!.example, words.first)
      ? sense!.example
      : 'I can see the ${words.first}.';

  final List<String> words;
  final List<PhotoCoachLine> Function() corpus;

  List<PhotoCoachLine> get examples => corpus()
      .where(
        (PhotoCoachLine line) =>
            words.contains(line.word.toLowerCase()) &&
            mentions(line.en, line.word),
      )
      .take(3)
      .toList();

  bool get cautious => hazard || cautiousPhoto(words);

  String get opening => cautious
      ? "Let's stay back. What can you see in the photo?"
      : target != null
      ? 'Let’s talk about the ${words.first}. Try saying: $target'
      : "Let's look at your photo! Can you find the ${words.first}?";

  String context(int turn) => <String>[
    'Photo labels (possibly inaccurate): ${words.join(", ")}.',
    'Examples for practice only, not image facts:',
    if (!cautious)
      for (final PhotoCoachLine line in examples) line.en,
    if (target != null) ...[
      'Practice only, never claim this happened: $target. Another example: $_another',
      'Level L$level: ${sense!.skill?.phases[level].goal ?? "Respond naturally"}.',
      [
        'Accept pointing or one word.',
        'Invite one echo.',
        'Invite a different object or setting.',
        'Ask for a short personal reply.',
      ][level],
    ],
    'You are Mia. Follow the object the child mentioned, not unrelated labels. Accept corrections to labels. Never invent details. '
        'Respond to what the child just said in simple English, with a gentle recast if needed.',
    if (cautious)
      'Stay back. Talk about words only, no real actions or approaching objects.',
    if (turn < 3)
      'Ask ONE short, new question about ${turn == 1 && !cautious ? "a detail they notice" : "their own experience with the same object, not another comparison"}. '
          'If unsure give a small hint. No drills or repeating questions.'
    else
      'Finish with a natural model sentence based on their answer. No questions.',
  ].join('\n');

  String guide(String reply, int turn) {
    if (turn >= 3) {
      final String statement = reply
          .split(RegExp(r'(?<=[.!。！])\s+'))
          .takeWhile(
            (String part) => !part.contains('?') && !part.contains('？'),
          )
          .join(' ');
      return statement.isEmpty ? fallback(turn) : statement;
    }
    final int question = reply.indexOf(RegExp('[?？]'));
    if (question >= 0) return reply.substring(0, question + 1);
    return turn == 1
        ? '$reply What else do you notice?'
        : '$reply What about you?';
  }

  String scaffold(int turn) => target != null
      ? (turn == 1 ? 'Try saying: $target' : 'Another example: $_another')
      : turn == 1
      ? 'Try just one word: ${words.first}. Can you say it with me?'
      : 'Here’s one way to say it: “I can see the ${words.first}.”';

  String fallback(int turn) => target != null
      ? switch (turn) {
          1 => 'Let’s say it together: $target',
          2 => 'Can you try another example? $_another',
          _ => 'Good work! Today we practiced: $target',
        }
      : switch (turn) {
          1 => 'Try saying, “I can see the ${words.first}.”',
          2 => 'Where do you usually see the ${words.first}?',
          _ => 'Thanks for sharing your photo with me!',
        };
}
