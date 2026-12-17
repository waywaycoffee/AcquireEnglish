import 'photo_coach_line.dart';

/// Local plan. Never send the image path or treat an example as visual evidence.
class PhotoLesson {
  PhotoLesson(this.path, this.words, this.corpus)
    : assert(words.isNotEmpty, 'Missing photo labels');

  final String path;
  final List<String> words;
  final List<PhotoCoachLine> Function() corpus;

  List<PhotoCoachLine> get examples => corpus()
      .where((PhotoCoachLine line) => words.contains(line.word.toLowerCase()))
      .take(3)
      .toList();

  bool get cautious => words.any(
    const <String>{
      'snake',
      'wasp',
      'hornet',
      'bee',
      'beehive',
      'hive',
      'fire',
      'flame',
      'cliff',
      'waterfall',
      'knife',
      'scissors',
    }.contains,
  );

  String get opening => cautious
      ? "Let's stay back. What can you see in the photo?"
      : "Let's look at your photo! Can you find the ${words.first}?";

  String context(int turn) => <String>[
    'Photo labels (possibly inaccurate): ${words.join(", ")}.',
    'Examples for practice only, not image facts:',
    for (final PhotoCoachLine line in examples) line.en,
    'You are Mia. Accept corrections to labels. Never invent details. '
        'Respond to what the child just said in simple English, with a gentle recast if needed.',
    if (cautious)
      'Stay back. Talk about words only, no real actions or approaching objects.',
    if (turn < 3)
      'Ask ONE short, new question about ${turn == 1 && !cautious ? "what they notice" : "a personal experience"}. '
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
    if (reply.contains('?') || reply.contains('？')) return reply;
    return turn == 1
        ? '$reply What else do you notice?'
        : '$reply What about you?';
  }

  String scaffold(int turn) => turn == 1
      ? 'Try just one word: ${words.first}. Can you say it with me?'
      : 'Here’s one way to say it: “I can see the ${words.first}.”';

  String fallback(int turn) => switch (turn) {
    1 => 'Try saying, “I can see the ${words.first}.”',
    2 => 'Where do you usually see the ${words.first}?',
    _ => 'Thanks for sharing your photo with me!',
  };
}
