import 'companion_dialogue.dart' show ReadingIntent, readingIntent, wantsRepeat;

/// Allow a hint on the first retry. If the same prompt would come back a
/// third time, let the child move on without pretending they got it right.
/// Callers provide only the current page's teacher turns, oldest first.
String? companionQuestionExit({
  required String reply,
  required Iterable<String> previousTeacherLines,
  required String child,
  String? example,
}) {
  if (wantsRepeat(child)) return null;
  final String? prompt = _promptKey(reply);
  if (prompt == null) return null;
  final int limit = readingIntent(child) == ReadingIntent.change ? 1 : 2;
  final List<String> history = previousTeacherLines.toList(growable: false);
  int matches = 0;
  for (final String line in history.reversed.take(8)) {
    if (_promptKey(line) != prompt || ++matches < limit) continue;

    // Never guess an answer from the question, the child's transcript or a
    // generated reply. Only use a short declarative line supplied by the book.
    final String model = example?.trim() ?? '';
    if (_modelLine.hasMatch(model) && model.split(' ').length <= 16) {
      final String sentence = model.endsWith('.') ? model : '$model.';
      return 'Here’s one way to say it. “$sentence” Let’s move on.';
    }
    return 'We can leave this one for later. Let’s move on.';
  }
  return null;
}

final RegExp _modelLine = RegExp(r"^[a-zA-Z][a-zA-Z0-9 ,’'-]{1,100}\.?$");
final RegExp _echo = RegExp(
  r"(?:^|[.!?。！？]\s*)(?:say it with me|repeat after me|say it together|let's say it together)[.!,。！]?\s+([^?？]+)$",
);
final RegExp _checkEcho = RegExp(
  r"""did you mean [“"]([^"”]+)[”"]\? let's try together[.!]?$""",
);
final RegExp _locator = RegExp(
  r'\b(?:page \d+, sentence \d+|look on the (?:left|right))\b',
);
final RegExp _gap = RegExp('[“"]([^“”"]*_{2,}[^“”"]*)[”"]');
final RegExp _punctuation = RegExp("[^a-z0-9'一-龥_]+");
final RegExp _question = RegExp(r'\b(?:what|which|who|how|where|why|when)\b');
final RegExp _lead = RegExp(
  '^(?:can you|could you|would you|please) (?:please )?(?:tell me|show me|say) ',
);
final RegExp _contraction = RegExp("^(what|where|who|how|when|why)'s ");
final RegExp _color = RegExp(
  '^(?:(?:what|which) (?:is )?)?(?:the )?colou?r (?:(?:can|do) you see (?:on|in) |(?:is|are|of) )?',
);

String _words(String text) => text.replaceAll(_punctuation, ' ').trim();

String? _promptKey(String text) {
  final String line = text.trim().toLowerCase().replaceAll('’', "'");
  // A read-back cue and its clarification can describe the same task.
  final String? echo =
      _echo.firstMatch(line)?[1] ?? _checkEcho.firstMatch(line)?[1];
  if (echo != null) return 'echo ${_words(echo)}';

  final int mark = line.lastIndexOf(RegExp('[?？]'));
  final String before = mark == -1 ? line : line.substring(0, mark);
  // Keep task identifiers. "Which word fits here?" can introduce entirely
  // different cloze items, even within a page.
  final String locator = _locator.allMatches(before).lastOrNull?[0] ?? '';
  final String gap = _gap.firstMatch(line)?[1] ?? '';
  final String clause =
      before
          .split(RegExp(r'[.!?。？！\n]'))
          .where((String part) => part.trim().isNotEmpty)
          .lastOrNull ??
      '';
  String q = _words(clause);
  if (q.isEmpty) return null;
  if (mark < 0 && !_question.hasMatch(q) && !_lead.hasMatch(q)) return null;

  // Ignore changing praise and polite lead-ins. Keep word order, names,
  // targets, negation and "else" so new details remain genuine questions.
  final RegExpMatch? wh = _question.firstMatch(q);
  if (wh != null) {
    q = q.substring(wh.start);
  } else {
    // A comma can be part of a list of choices, not just a greeting.
    final String trimmed = clause.trim().replaceFirst(
      RegExp(
        r'^.*?[,，]\s*(?=(?:is|are|does|do|can|could|would|did|will|has|have)\b|[一-龥])',
      ),
      '',
    );
    q = _words(trimmed);
  }
  q = q
      .replaceFirst(_lead, '')
      .replaceFirstMapped(_contraction, (Match m) => '${m[1]} is ')
      .replaceFirst(_color, 'what color ')
      .replaceFirst(
        RegExp(r'^what (?:can|do) you (?:see|notice|spot)\b'),
        'what do you see',
      )
      .replaceFirst(
        RegExp(
          r'^(what|which) part (?:of (?:this|the) (?:story|book) )?did you like (?:the )?best$',
        ),
        'favorite part',
      )
      .replaceFirst(
        RegExp(
          r'^what is your favou?rite part(?: of (?:this|the) (?:story|book))?$',
        ),
        'favorite part',
      )
      .replaceFirst(RegExp(r' please$'), '')
      .replaceFirstMapped(
        RegExp(r'^(what color .+) (?:is|are)$'),
        (Match m) => m[1]!,
      )
      .replaceAll(RegExp(r'\b(?:the|an|a) '), '');
  return '$locator|${_words(gap)}|$q';
}
