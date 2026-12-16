/// Start synthesis of a short opening sentence while the rest is prepared.
/// On nonempty speech the pieces concatenate to the exact source, including
/// spaces and newlines. Never skip a weak first boundary to find a later one.
List<String> coachSpeechChunks(String text) {
  final String spoken = text.trim();
  if (spoken.isEmpty) return const <String>[];
  final List<String> whole = <String>[text];
  final Match? stop = _end.firstMatch(text);
  if (stop == null ||
      !_end.hasMatch(spoken[spoken.length - 1]) ||
      !_english.hasMatch(spoken) ||
      _ambiguous.hasMatch(spoken) ||
      _modelLine.hasMatch(spoken)) {
    return whole;
  }
  final String opening = text.substring(0, stop.end);
  final String rest = text.substring(stop.end);
  final String continuation = rest.trimLeft();
  if (!_sentenceStart.hasMatch(continuation) ||
      continuation.startsWith(opening.trim())) {
    return whole;
  }

  // Use two Han characters per English word as a duration heuristic. For
  // English, keep openings of 4–14 words in a turn of at least 15 words.
  final int lead = _weight(opening);
  if (lead < 8 || lead > 28) return whole;
  final int tail = _weight(rest);
  if (tail < 12 || lead + tail < 30) return whole;
  return <String>[opening, rest];
}

final RegExp _end = RegExp('[.!?。！？]');
final RegExp _english = RegExp('[a-zA-Z]{2}');
final RegExp _sentenceStart = RegExp(r'^[A-Z\u3400-\u9fff]');
final RegExp _unit = RegExp(
  r"[A-Za-z0-9]+(?:['’-][A-Za-z0-9]+)*|[\u3400-\u9fff]",
);

int _weight(String text) => _unit
    .allMatches(text)
    .fold<int>(
      0,
      (int score, Match match) =>
          score + (text.codeUnitAt(match.start) >= 0x3400 ? 1 : 2),
    );

// Allow only simple prose. Quotes, titles, closing delimiters, web links,
// numbered lists and ellipses need context for a reliable boundary. An
// apostrophe inside an English contraction is safe.
final RegExp _ambiguous = RegExp(
  r"[^a-z0-9\u3400-\u9fff\s,，、.!?。！？'’-]"
  r"|(?:^|[^a-z])['’]|['’](?:[^a-z]|$)"
  r'|[.!?。！？]\s*[.!?。！？]|[.!?][a-z0-9]'
  r'|\b(?:[a-z]|\d+|mr|mrs|ms|dr|prof|sr|jr|st|mt|vs|etc|fig|no|rev|inc|ltd|co|corp|phd|'
  r'jan|feb|mar|apr|jun|jul|aug|sep|sept|oct|nov|dec)\.',
  caseSensitive: false,
);

// Keep modelling and the learner's repeat cue in one utterance.
final RegExp _modelLine = RegExp(
  r'\b(?:repeat|shadow|read aloud|read after|read it|say it|say this|say that|'
  'say after|say together|say with me|now say|you can say|read together|'
  r'read the sentence|try saying|listen and|for example|example sentence)\b'
  '|跟读|跟我|跟着我|跟着老师|例句|示范|朗读|复述|重复|再[读说]一遍|试着说|你可以说|例如|比如',
  caseSensitive: false,
);

/// Keep one recording ahead at most. A stale result is never played, even
/// if playback was interrupted while the next synthesis was on the wire.
Future<bool> playCoachSpeech(
  String text, {
  required bool splitReply,
  required bool Function() current,
  required Future<String> Function(String sentence) resolve,
  required Future<bool> Function(String sentence, String url, bool last) play,
}) async {
  final List<String> chunks = splitReply
      ? coachSpeechChunks(text)
      : <String>[text];
  if (chunks.isEmpty || text.trim().isEmpty) return false;
  final String first = await resolve(chunks.first.trim());
  if (!current()) return false;
  final Future<bool> started = play(
    chunks.first.trim(),
    first,
    chunks.length == 1,
  );
  if (chunks.length == 1) return await started && current();

  // Attach an error handler immediately, including when the first recording
  // is stopped. Only surface the error if we still need the second clip.
  final String rest = chunks.last.trim();
  final Future<String?> next = current()
      ? Future<String>.sync(
          () => resolve(rest),
        ).then<String?>((String result) => result, onError: (Object _) => null)
      : Future<String?>.value();
  if (!await started || !current()) return false;
  final String? url = await next;
  if (!current()) return false;
  if (url == null) throw StateError('Teacher continuation unavailable');
  return await play(rest, url, true) && current();
}
