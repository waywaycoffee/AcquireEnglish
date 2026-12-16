import 'companion_dialogue.dart' show companionBookText, usablePageText;

typedef LessonText = ({String en, String zh});
typedef LessonTeaching = ({
  String kind,
  String questionZh,
  String hintZh,
  LessonText explanation,
  LessonText followUp,
});

/// Page indices are always relative to the original book, including empty pages.
/// Questions and examples are built from the supplied pages only.
class BookPrompt {
  const BookPrompt({
    required this.question,
    required this.hint,
    required this.model,
    required this.word,
    required this.sentence,
    required this.pageIndex,
    this.teaching,
    this.shortAnswer,
    this.alternatives = const <String>[],
  });

  final String question;
  final String hint;
  final String model;
  final String word;
  final String sentence;
  final int pageIndex;
  final LessonTeaching? teaching;
  final String? shortAnswer;
  final List<String> alternatives;
}

class BookCheck {
  const BookCheck({
    required this.question,
    required this.options,
    required this.correctIndex,
    this.questionZh,
    this.explanation,
    required this.evidence,
    required this.word,
    required this.pageIndex,
  });

  final String question;
  final List<String> options;
  final int correctIndex;
  final String? questionZh;
  final LessonText? explanation;
  final String evidence;
  final String word;
  final int pageIndex;
}

class BookLessonPlan {
  const BookLessonPlan({
    required this.scenes,
    required this.checks,
    this.review,
    this.reflection,
    this.wordLimit = 2,
  });

  factory BookLessonPlan.build({
    required String title,
    required String level,
    required List<String> pages,
    int variation = 0,
    List<String> reviewWords = const <String>[],
  }) {
    final bool early = RegExp(
      r'^(?:RAZ[- ]*)?(?:LEVEL\s*)?(?:AA|[A-D]|A[12])$',
      caseSensitive: false,
    ).hasMatch(level.trim());
    final List<List<_Line>> groups = <List<_Line>>[];
    final Set<String> seen = <String>{};
    final String bookName = _normalize(title);
    final Set<String> vocabulary = <String>{};
    final Set<String> labels = <String>{};
    final List<_Line> lines = <_Line>[];
    final Set<String> questions = <String>{};
    final Set<String> repeated = <String>{};
    for (int i = 0; i < pages.length; i++) {
      final List<_Line> group = <_Line>[];
      int ordinal = 0;
      for (final String sentence in _sentences(pages[i], title)) {
        final String key = _normalize(sentence);
        if (key == bookName || key == 'the end') continue;
        ordinal++;
        if (!seen.add(key)) continue;
        final List<String> words = _keywords(sentence);
        if (words.isEmpty) continue;
        final _Line line = _Line(i, ordinal, sentence, words);
        if (line.label != null) labels.add(line.label![2]!);
        group.add(line);
        lines.add(line);
        vocabulary.addAll(words.take(3));
      }
      if (group.isNotEmpty) groups.add(group);
    }
    if (groups.isEmpty) {
      return const BookLessonPlan(
        scenes: <BookPrompt>[],
        checks: <BookCheck>[],
      );
    }
    for (final _Line line in lines) {
      line.fact = _fact(line.text) ?? line.labelFact(labels);
      final String? question = line.fact?.question;
      if (question != null && !questions.add(question)) repeated.add(question);
    }

    final List<BookPrompt> scenes = <BookPrompt>[];
    final List<BookCheck> checks = <BookCheck>[];
    final Set<String> asked = <String>{};
    for (final int index in _spread(groups.length, 4, variation)) {
      final _Line line = _choose(groups[index], variation, early);
      final _Fact? fact = line.fact;
      final String word =
          fact?.word ?? line.words[variation % line.words.length];
      final bool familiar = fact != null && repeated.contains(fact.question);
      final int style = (scenes.length + variation) % 4;
      final bool personal = familiar && style == 2 && line.solo;
      final bool revisit =
          (variation.isOdd && scenes.length.isEven) ||
          (familiar && scenes.length.isOdd);
      final String? clue = line.actionClue;
      final String? alternate = !familiar
          ? null
          : personal
          ? 'Listen. ${line.text} What can you do all by yourself?'
          : style == 0 && clue != null
          ? '$clue Which word on this page goes with it?'
          : style == 3 && line.solo
          ? 'Listen. ${line.text} Can you say it too?'
          : null;
      final bool readAloud = alternate == null ? revisit : style == 3;
      final String question = revisit
          ? (early
                ? 'Can you say the line with “$word”?'
                : 'How does the book use “$word” here?')
          : fact?.question ??
                (early
                    ? 'Can you read the part with “$word”?'
                    : 'What do we learn from the line with “$word”?');
      scenes.add(
        BookPrompt(
          pageIndex: line.page,
          question:
              alternate ??
              (revisit || fact == null
                  ? question
                  : line.focus(question, repeated)),
          shortAnswer: readAloud || personal ? null : fact?.answer,
          alternatives: readAloud || personal
              ? const <String>[]
              : fact?.foils ?? const <String>[],
          hint: personal
              ? 'Try “I can…” and name one thing you do on your own.'
              : readAloud
              ? line.starter
              : fact?.hint ?? line.starter,
          model: line.text,
          sentence: line.text,
          word: word,
        ),
      );
    }

    // Prefer one check per page. Dense single-page stories can still support
    // multiple questions. Repeated patterns need a unique prompt or a cloze.
    final List<_Line> pool = groups.length < 3
        ? lines
        : <_Line>[
            for (final _Group g in groups) _choose(g, variation + 1, early),
          ];
    final Set<String> usedStems = <String>{};
    for (final int i in _spread(pool.length, 5, variation)) {
      final _Line line = pool[i];
      final _Fact? candidate = line.fact ?? line.cloze(vocabulary, variation);
      if (candidate == null) continue;
      final int style = (checks.length + variation) % 4;
      final bool repeatedStem = !usedStems.add(candidate.question);
      final String? alternative =
          repeated.contains(candidate.question) && groups.length >= 3
          ? line.practiceQuestion(candidate, style, repeatedStem)
          : null;
      final String question =
          alternative ??
          (line.fact == null && lines.length > 1
              ? line.locate(candidate.question)
              : line.focus(candidate.question, repeated));
      if (!asked.add(question)) continue;
      final List<String> distinct = candidate.foils
          .where(
            (String option) =>
                option.isNotEmpty &&
                option.toLowerCase() != candidate.answer.toLowerCase(),
          )
          .toSet()
          .toList();
      if (distinct.isEmpty) continue;
      final int start = (variation + checks.length) % distinct.length;
      final List<String> options = <String>[
        ...distinct.skip(start),
        ...distinct.take(start),
      ].take(early ? 1 : 3).toList();
      final int slot = (variation + checks.length) % (options.length + 1);
      options.insert(slot, candidate.answer);
      checks.add(
        BookCheck(
          pageIndex: line.page,
          question: question,
          options: List<String>.unmodifiable(options),
          correctIndex: slot,
          evidence: line.text,
          word: candidate.word,
        ),
      );
    }
    // The previous quiz can be from a different page than this round’s scenes.
    // Re-anchor the weak word to its actual sentence before scheduling it.
    BookPrompt? review;
    for (final String word in reviewWords) {
      final _Line? line = lines
          .where((_Line line) => line.words.contains(word))
          .firstOrNull;
      if (line == null) continue;
      review = BookPrompt(
        pageIndex: line.page,
        question: 'How would you use “$word”?',
        hint: line.starter,
        model: line.text,
        sentence: line.text,
        word: word,
      );
      break;
    }
    return BookLessonPlan(
      review: review,
      scenes: List<BookPrompt>.unmodifiable(scenes),
      checks: List<BookCheck>.unmodifiable(checks),
    );
  }

  final LessonText? reflection;
  bool get prepared => reflection != null;
  final int wordLimit;
  final BookPrompt? review;
  final List<BookPrompt> scenes;
  final List<BookCheck> checks;
}

typedef _Group = List<_Line>;

/// Sample the whole arc, always including the beginning and ending. On rereads
/// change the interior pages without ever crossing the adjacent sections.
Iterable<int> _spread(int count, int limit, int variation) sync* {
  if (count <= limit) {
    for (int i = 0; i < count; i++) {
      yield i;
    }
    return;
  }
  yield 0;
  for (int i = 0; i < limit - 2; i++) {
    final int from = 1 + i * (count - 2) ~/ (limit - 2);
    final int until = 1 + (i + 1) * (count - 2) ~/ (limit - 2);
    yield from + ((until - from) ~/ 2 + variation) % (until - from);
  }
  yield count - 1;
}

_Line _choose(_Group lines, int variation, bool early) {
  final _Group usable = lines
      .where((_Line l) => l.text.split(' ').length <= (early ? 10 : 18))
      .toList();
  final _Group group = usable.isEmpty ? lines : usable;
  final _Group facts = group.where((_Line l) => l.fact != null).toList();
  final _Group candidates = facts.isEmpty ? group : facts;
  return candidates[variation % candidates.length];
}

final RegExp _word = RegExp(r"[a-zA-Z]+(?:['’\-][a-zA-Z]+)*");
final RegExp _boilerplate = RegExp(
  r'(?:\b(?:a leveled book|table of contents|contents|level [a-z]{1,2}|written by|illustrated by|adapted by|retold by|translated by|photographs? by|photo credits|all rights reserved|copyright|isbn|word count|reading a-z|learning a-z|glossary|index|focus question|words to know)\b|©|https?://|www\.|\.com\b|\.{3,}\s*\d+)',
  caseSensitive: false,
);

String _normalize(String text) => text
    .toLowerCase()
    .replaceAll('’', "'")
    .replaceAll(RegExp('[^a-z0-9]+'), ' ')
    .trim();

Iterable<String> _sentences(String page, String title) sync* {
  final String name = _normalize(title);
  final List<String> lines = <String>[];
  for (final String raw in page.split(RegExp(r'[\n\r一-鿿。，：！？、]+'))) {
    final String line = raw.trim();
    if (line.isEmpty ||
        _normalize(line) == name ||
        RegExp(r'^\d+$').hasMatch(line)) {
      continue;
    }
    final String cleaned = companionBookText(line, title: title);
    if (cleaned.isEmpty || _boilerplate.hasMatch(cleaned)) continue;
    if (RegExp(
      r'^(?:[A-Z][a-zA-Z-]*|and|the|of)(?: (?:[A-Z][a-zA-Z-]*|and|the|of))* \d+$',
    ).hasMatch(cleaned)) {
      continue;
    }
    if (lines.isNotEmpty &&
        !RegExp(r'''[.!?]["'”’]?$''').hasMatch(lines.last) &&
        RegExp('^[a-z]').hasMatch(cleaned)) {
      lines.last = '${lines.last} $cleaned';
    } else {
      lines.add(cleaned);
    }
  }
  for (final String line in lines) {
    for (final String fragment in line.split(
      RegExp(r'''(?<=[.!?])\s+|(?<=[.!?]["”])\s+'''),
    )) {
      final String text = companionBookText(fragment, title: title);
      // A one-word label can anchor a page in a very short reader.
      final bool label = RegExp(r'^[a-zA-Z]{3,}[.!]$').hasMatch(text);
      if (text.length > 190 ||
          !usablePageText(text) ||
          (!label && _word.allMatches(text).length < 2)) {
        continue;
      }
      if (RegExp(r'^\W*[\d]+\s*$|[_{}<>@]').hasMatch(text)) continue;
      if (!RegExp(r'''[.!?]["'”’]?$''').hasMatch(text) &&
          _word
              .allMatches(text)
              .every(
                (RegExpMatch m) =>
                    RegExp('^[A-Z]').hasMatch(m[0]!) ||
                    const <String>{
                      'of',
                      'the',
                      'a',
                      'an',
                      'in',
                      'to',
                      'and',
                      'by',
                      'on',
                    }.contains(m[0]),
              )) {
        continue;
      }
      yield text;
    }
  }
}

final Set<String> _stop =
    'the this that these those there here and but or so for with without '
            'you your they their them we our me my by she her his him its '
            'can cannot cant may might will could would should have had has '
            'was were are been being not very too all some any then when why how '
            'who which what one two where because said did does into from out about '
            'just only also really more such myself yourself himself herself'
        .split(' ')
        .toSet();

List<String> _keywords(String text) {
  final Set<String> result = <String>{};
  for (final RegExpMatch m in _word.allMatches(text)) {
    final String word = m[0]!.toLowerCase();
    if ((word.length < 3 && word != 'go' && word != 'up') ||
        _stop.contains(word) ||
        word.contains("'") ||
        word.contains('’')) {
      continue;
    }
    result.add(word);
  }
  return result.toList();
}

class _Fact {
  const _Fact(this.question, this.hint, this.word, this.answer, this.foils);
  final String question;
  final String hint;
  final String word;
  final String answer;
  final List<String> foils;
}

final RegExp _label = RegExp(
  r'^(?:(i see|we see|i have|i like|this is|look at|here is) )?(?:(?:a|an|the|my) )?([a-z]+)[.!]?$',
);

class _Line {
  _Line(this.page, this.ordinal, this.text, this.words);
  final int page;
  final int ordinal;
  final String text;
  final List<String> words;
  _Fact? fact;
  late final RegExpMatch? label = _label.firstMatch(text.toLowerCase());

  // Reuse other things named in the book as choices for simple list books.
  _Fact? labelFact(Set<String> labels) {
    final RegExpMatch? match = label;
    if (match == null || labels.length < 2) return null;
    final String item = match[2]!;
    final String question = switch (match[1]) {
      'i see' => 'What do I see?',
      'we see' => 'What do we see?',
      'i have' => 'What do I have?',
      'i like' => 'What do I like?',
      'this is' => 'What is this?',
      'look at' => 'What should we look at?',
      _ => 'What is named here?',
    };
    return _Fact(
      question,
      'Look at the last word.',
      item,
      item,
      labels.take(4).toList(),
    );
  }

  bool get solo => _solo.hasMatch(_normalize(text));
  String? get actionClue => solo ? _actionClues[fact?.word] : null;

  /// Give repeated patterns different purposes. A new situation is a clue
  /// about the word, never a claim about what the illustration contains.
  String? practiceQuestion(_Fact candidate, int style, bool repeatedStem) {
    final String? clue = actionClue;
    if (clue != null) {
      final String gap = text.replaceFirst(
        RegExp(
          '\\b${RegExp.escape(candidate.answer)}\\b',
          caseSensitive: false,
        ),
        '___',
      );
      return switch (style) {
        0 => '$clue Which action fits?',
        1 => '$clue Fill in the missing word. “$gap”',
        2 => 'Guess the word. $clue What do I do?',
        _ => '$clue Can you finish the line? “$gap”',
      };
    }
    if (!repeatedStem ||
        style.isEven ||
        label != null ||
        candidate.answer.length < 2) {
      return null;
    }
    final RegExp slot = RegExp(
      '\\b${RegExp.escape(candidate.answer)}\\b',
      caseSensitive: false,
    );
    if (slot.allMatches(text).length != 1) return null;
    final String gap = text.replaceFirst(slot, '___');
    return locate('Which word fits here? “$gap”');
  }

  String locate(String question) =>
      'Page ${page + 1}, sentence $ordinal. $question';

  String focus(String question, Set<String> repeated) =>
      repeated.contains(question) ? locate(question) : question;

  String get starter {
    final List<String> parts = text.split(' ');
    if (parts.length == 1) return 'It starts with “${text[0].toUpperCase()}”.';
    final String start = parts.take(parts.length > 4 ? 3 : 1).join(' ');
    return 'Start with “$start…”';
  }

  _Fact? cloze(Set<String> vocabulary, int variation) {
    if (!text.contains(' ')) return null;
    final String lower = text.toLowerCase();
    for (int i = 0; i < words.length; i++) {
      final String word = words[(i + variation) % words.length];
      final RegExp slot = RegExp(
        '\\b${RegExp.escape(word)}\\b',
        caseSensitive: false,
      );
      if (slot.allMatches(lower).length != 1) continue;
      final List<String> foils = vocabulary
          .where((String w) => !lower.contains(w))
          .take(3)
          .toList();
      if (foils.isEmpty) continue;
      final String prompt = text.replaceFirst(slot, '___');
      return _Fact(
        'Which word is missing? “$prompt”',
        starter,
        word,
        word,
        foils,
      );
    }
    return null;
  }
}

const List<String> _colors = <String>[
  'red',
  'green',
  'blue',
  'yellow',
  'purple',
  'orange',
  'black',
  'white',
  'pink',
  'brown',
];
const List<String> _feelings = <String>[
  'thirsty',
  'hungry',
  'happy',
  'sad',
  'angry',
  'lonely',
  'tired',
  'afraid',
  'jealous',
  'proud',
  'surprised',
  'scared',
  'excited',
];
const List<List<String>> _descriptions = <List<String>>[
  _colors,
  _feelings,
  <String>['big', 'small'],
  <String>['heavy', 'light'],
  <String>['cold', 'hot'],
  <String>['tall', 'short', 'long'],
  <String>['high', 'low'],
  <String>['fast', 'slow'],
  <String>['empty', 'full'],
  <String>['hard', 'soft'],
  <String>['dry', 'wet'],
  <String>['new', 'old'],
  <String>['open', 'closed'],
  <String>['clean', 'dirty'],
];
const List<String> _counts = <String>[
  'zero',
  'one',
  'two',
  'three',
  'four',
  'five',
  'six',
  'seven',
  'eight',
  'nine',
  'ten',
  'eleven',
  'twelve',
];

final RegExp _description = RegExp(
  r'^((?:the|this|that|my|a|an) [a-z]+|it|she|he) (is|was) (?:very |so |really )?([a-z]+)$',
);
final RegExp _place = RegExp(
  r'^((?:the|this|that|my|a|an) [a-z]+|it|she|he) (is|was) (under|on|behind|beside|in|above|inside|outside) ((?:a|an|the|my) [a-z]+)$',
);
final RegExp _number = RegExp(
  r'^(i see|i have|we see|we have|there are) ([a-z]+|\d{1,2}) ([a-z]+s)$',
);
final RegExp _ability = RegExp(
  r"^(i|we|they|it|he|she|the [a-z]+) (can|cannot|can't) ([a-z]+(?: [a-z]+){0,4})$",
);
// Keep the clues tied to the verb sense in "I <verb> (all) by myself".
const Map<String, String> _actionClues = <String, String>{
  'read': 'I look at the words in a book to find out what they say.',
  'think': 'I use my mind to work out an answer.',
  'dress': 'I put on my shirt and pants.',
  'listen': 'I use my ears to hear a sound.',
  'ride': 'I sit on a bike and pedal.',
  'color': 'I fill a picture with red and blue.',
  'colour': 'I fill a picture with red and blue.',
  'draw': 'I make a picture with a pencil.',
  'write': 'I put words on paper with my pen.',
  'build': 'I put blocks together to make a tower.',
  'play': 'I have fun with my toys.',
  'sing': 'I use my voice to make music.',
  'dance': 'I move my body to music.',
  'cook': 'I make a hot meal in the kitchen.',
  'swim': 'I move through water using my arms and legs.',
  'jump': 'I push off the ground with both feet.',
  'eat': 'I take a bite, chew and swallow.',
  'brush': 'I use a small tool with bristles to clean my teeth.',
  'sleep': 'I close my eyes and rest all night.',
};

final RegExp _solo = RegExp(r'^i ([a-z]+) (?:all )?by myself$');
final RegExp _subject = RegExp(
  r'^((?:a|an|the|my) [a-z]+) ((?:saw|found|sang|went|walked|flew|ran|jumped|picked|put|lost|looked|wanted|gave|tried|tricked|dropped|ate|took|fell|made|used|brought|built|swam|drank|helped|carried|played|lived|needed|asked|came|stood|sat|grew|opened|closed|got|climbed|learned|thought)(?: .+)?)$',
);
final RegExp _otherNoun = RegExp(
  r'\b(?:a|an|the|my|his|her|its) ([a-z]+)(?=$| (?:to|into|from|on|in|under|with|for|by) )',
);

/// A fact must match an entire affirmative statement. Unknown constructions,
/// negation and mixed clauses get a text-only task rather than a guessed fact.
_Fact? _fact(String text) {
  if (text.contains('?')) return null;
  final String value = text
      .toLowerCase()
      .replaceAll('’', "'")
      .replaceFirst(RegExp(r'[.!]$'), '');
  final RegExpMatch? desc = _description.firstMatch(value);
  if (desc != null) {
    final String subject = desc[1]!;
    final String verb = desc[2]!;
    final String word = desc[3]!;
    final List<String>? related = _descriptions
        .where((List<String> names) => names.contains(word))
        .firstOrNull;
    if (related != null) {
      final String question = _colors.contains(word)
          ? 'What color $verb $subject?'
          : _feelings.contains(word)
          ? 'How ${verb == 'was' ? 'did' : 'does'} $subject feel?'
          : 'Which word describes $subject?';
      return _Fact(
        question,
        'Look for a describing word after “$verb”.',
        word,
        word,
        related,
      );
    }
  }
  final RegExpMatch? place = _place.firstMatch(value);
  if (place != null) {
    final String at = place[3]!;
    final String item = place[4]!;
    final List<String> choices = at == 'in' || at == 'inside' || at == 'outside'
        ? <String>['inside', 'outside']
        : <String>['on', 'under', 'behind', 'beside'];
    final List<String> foils = <String>[
      for (final String p in choices)
        if (p != at && !(p == 'inside' && at == 'in')) '$p $item',
    ];
    return _Fact(
      'Where ${place[2]} ${place[1]}?',
      'Find “$item”. What word comes before it?',
      at,
      '$at $item',
      foils,
    );
  }
  final RegExpMatch? number = _number.firstMatch(value);
  if (number != null) {
    final String word = number[2]!;
    final String item = number[3]!;
    final int? n = int.tryParse(word);
    final int count = n ?? _counts.indexOf(word);
    if (count >= 2) {
      final String verb = switch (number[1]) {
        'i have' => 'do I have',
        'i see' => 'do I see',
        'we see' => 'do we see',
        'we have' => 'do we have',
        _ => 'are there',
      };
      final List<String> foils = <String>[
        for (int i = count - 1; i <= count + 2; i++)
          if (i != count && (n != null || i < _counts.length))
            if (n != null) i.toString() else _counts[i],
      ];
      return _Fact(
        'How many $item $verb?',
        'Find the number just before “$item”.',
        item,
        word,
        foils,
      );
    }
  }
  final RegExpMatch? solo = _solo.firstMatch(value);
  if (solo != null && solo[1] != 'am' && !_stop.contains(solo[1])) {
    final String act = solo[1]!;
    return _Fact(
      'What can I do without help?',
      '“By myself” means without help. What comes after “I”?',
      act,
      act,
      const <String>['read', 'draw', 'sing', 'play'],
    );
  }
  final RegExpMatch? ability = _ability.firstMatch(value);
  if (ability != null) {
    final String action = ability[3]!;
    final String subject = ability[1] == 'i' ? 'I' : ability[1]!;
    if (!RegExp(
      r'\b(?:not|never|and|or|but|if|unless|only|no)\b',
    ).hasMatch(action)) {
      final bool yes = ability[2] == 'can';
      return _Fact(
        'Can $subject $action?',
        'Look for a word that tells you if it is possible.',
        _keywords(action).firstOrNull ?? action.split(' ').first,
        yes ? 'Yes' : 'No',
        const <String>['Yes', 'No'],
      );
    }
  }
  final RegExpMatch? actor = _subject.firstMatch(value);
  if (actor != null &&
      value.split(' ').length <= 15 &&
      !RegExp(
        r'[,;:]|\b(?:not|never|and|or|but|if|unless|no|without)\b',
      ).hasMatch(value)) {
    final String who = actor[1]!;
    final String action = actor[2]!;
    final String noun = who.split(' ').last;
    final List<String> foils = _otherNoun
        .allMatches(action)
        .map((RegExpMatch m) => m[1]!)
        .where((String w) => w != noun && w.length >= 3 && !_stop.contains(w))
        .toSet()
        .toList();
    if (foils.isNotEmpty) {
      return _Fact(
        'Who or what $action?',
        'Find the words before “${action.split(' ').first}”.',
        noun,
        noun,
        foils,
      );
    }
  }
  return null;
}
