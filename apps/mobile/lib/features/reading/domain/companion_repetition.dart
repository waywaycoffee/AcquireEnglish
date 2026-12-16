import 'companion_dialogue.dart' show ReadingIntent, readingIntent, wantsRepeat;

/// Match an actual navigation or prediction question, including one following
/// the child's own answer. Avoid matching a quoted word or a hypothetical.
bool asksBeyondStory(String text) => _next.hasMatch(
  text
      .trim()
      .toLowerCase()
      .replaceAll('’', "'")
      .replaceAll(RegExp(r'\s+'), ' '),
);

final _next = RegExp(
  r"(?:^|[.!?。！？,，]\s*)(?:(?:so |and )?what(?:'s| is| comes| happens| do you think (?:comes|happens)) next"
  r"|(?:what (?:is|happens) on |is there |(?:can we |let's )?(?:go to |turn to )?)"
  r"(?:the |a )?next page(?:,? please)?|are we (?:done|finished)|is (?:that|this) the end)"
  r"[.!?。！？]*$"
  r"|(?:接下来(?:呢|会发生什么)|然后呢|下一页(?:呢|是什么)?|翻到下一页|读完了吗|还有下一页吗)[?？.!。！]*$",
);

/// A text-only fallback can ask the child for a picture the child has already
/// shared. Stop the exchange instead of turning missing context into a quiz.
bool asksForUnavailablePage(String reply) {
  final line = reply.toLowerCase().replaceAll('’', "'").trim();
  return _missingView.hasMatch(line) &&
      (line.contains('?') ||
          line.contains('？') ||
          RegExp(r'\b(?:describe|tell me|show me)\b').hasMatch(line));
}

final _missingView = RegExp(
  r"\bi (?:can't|cannot|can not|don't|do not|am unable to) "
  r"(?:see|view|access|have)(?: access to)? (?:this|that|the|your|a) "
  r"(?:book|picture|page|illustration|image)\b"
  r"|我(?:现在|暂时)?(?:看不到|看不见|无法看到|没有看到)(?:这|你|图|书|画)",
);

/// Compare reaction questions by event and reaction. Keep the actual actors,
/// negation, and different kinds of question distinct.
String? _reactionKey(String clause) {
  if (RegExp(
    r"\b(?:not|never|why|where|who|how|what|which|or)\b|n't",
  ).hasMatch(clause)) {
    return null;
  }
  final reaction = RegExp(
    r'\b(laugh|smile|cry|giggle|cheer)\b',
  ).firstMatch(clause);
  if (reaction == null || !RegExp(r'\byou\b').hasMatch(clause)) return null;
  final event = clause
      .replaceAll(
        RegExp(r'\b(?:fell|falling|falls|fall)(?: down| over)?\b'),
        'fall',
      )
      .replaceAll(
        RegExp(
          r'\b(?:did|does|do|will|would|when|if|you|make|makes|made|the|a|an|it|to|see|saw|watch|watching)\b',
        ),
        ' ',
      )
      .replaceFirst(reaction[0]!, ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (event.split(' ').length < 2) return null;
  return 'reaction ${reaction[0]} $event';
}

/// Allow a hint on the first retry. If the same prompt would come back a
/// third time, let the child move on without pretending they got it right.
/// Callers provide only the current page's teacher turns, oldest first.
String? companionQuestionExit({
  required String reply,
  required Iterable<String> previousTeacherLines,
  required String child,
  String? example,
  bool freeChat = false,
}) {
  if (wantsRepeat(child)) return null;
  final String? prompt = _promptKey(reply);
  if (prompt == null) return null;
  final ReadingIntent intent = readingIntent(child);
  final int limit =
      intent == ReadingIntent.change ||
          (freeChat && intent != ReadingIntent.help)
      ? 1
      : 2;
  final List<String> history = previousTeacherLines.toList(growable: false);
  int matches = 0;
  for (final String line in history.reversed.take(freeChat ? 40 : 8)) {
    if (_promptKey(line) != prompt || ++matches < limit) continue;

    if (freeChat) return "We’ve covered this part. Let’s pause here.";
    // Never guess an answer from the question, the child's transcript or a
    // generated reply. Only use a short declarative line supplied by the book.
    final String model = example?.trim() ?? '';
    if (_modelLine.hasMatch(model) && model.split(' ').length <= 16) {
      final String sentence = model.endsWith('.') ? model : '$model.';
      return 'Here’s one way to say it. “$sentence” Let’s move on.';
    }
    return 'We can leave this one for later. Let’s move on.';
  }
  // Free talk can turn into an interrogation even if every question is
  // different. Answer the learner, then leave room for a page turn or a
  // child-led question. This never changes progress or marks a book read.
  if (freeChat &&
      history.where((line) => _promptKey(line) != null).length >= 4) {
    final question = reply.lastIndexOf(RegExp('[?？]'));
    final before = question < 0 ? '' : reply.substring(0, question);
    final stop = before.lastIndexOf(RegExp(r'[.!。！]'));
    final answer = stop < 0 ? '' : before.substring(0, stop + 1).trim();
    if (answer.isNotEmpty && !answer.contains(RegExp('[?？]'))) return answer;
    return 'Let’s pause here. You can lead the way.';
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
  final reaction = _reactionKey(q);
  if (reaction != null && mark >= 0) return '$locator|$gap|$reaction';
  if (mark < 0 &&
      !_question.hasMatch(q) &&
      !_lead.hasMatch(q) &&
      !RegExp(
        r'^(?:tell me|describe|does|did|do you|can you|could you|would you)\b',
      ).hasMatch(q))
    return null;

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
