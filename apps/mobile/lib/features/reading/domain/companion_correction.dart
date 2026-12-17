/// A language note, separate from whether the child understood the story.
class CompanionCorrection {
  const CompanionCorrection({
    this.spokenTip,
    required this.original,
    required this.corrected,
    required this.explanation,
    required this.natural,
  });

  final String? spokenTip;
  final String original;
  final String corrected;
  final String explanation;
  final String natural;
}

const Map<String, String> _verbs = <String, String>{
  'have': 'has',
  'do': 'does',
  'go': 'goes',
  'like': 'likes',
  'love': 'loves',
  'want': 'wants',
  'need': 'needs',
  'see': 'sees',
  'eat': 'eats',
  'drink': 'drinks',
  'read': 'reads',
  'draw': 'draws',
  'play': 'plays',
  'swim': 'swims',
  'jump': 'jumps',
  'run': 'runs',
  'walk': 'walks',
  'sleep': 'sleeps',
  'sing': 'sings',
  'dance': 'dances',
  'fly': 'flies',
  'watch': 'watches',
  'ride': 'rides',
  'live': 'lives',
  'enjoy': 'enjoys',
  'take': 'takes',
  'make': 'makes',
  'help': 'helps',
  'study': 'studies',
  'speak': 'speaks',
};
const Map<String, String> _past = <String, String>{
  'go': 'went',
  'eat': 'ate',
  'see': 'saw',
  'have': 'had',
  'run': 'ran',
  'swim': 'swam',
  'take': 'took',
  'make': 'made',
  'fly': 'flew',
  'ride': 'rode',
  'draw': 'drew',
};
const Set<String> _singular = <String>{
  'dog',
  'cat',
  'pencil',
  'pen',
  'ball',
  'bird',
  'boat',
  'school bus',
  'bus',
  'car',
  'rabbit',
  'apple',
  'orange',
  'egg',
  'umbrella',
  'elephant',
  'banana',
  'lemon',
  'tree',
  'book',
  'bag',
  'schoolbag',
  'backpack',
  'bike',
  'kite',
  'flower',
  'duck',
  'bear',
  'fox',
  'boy',
  'girl',
  'friend',
  'sister',
  'brother',
  'dad',
  'mom',
  'child',
  'teacher',
  'favorite color',
  'name',
  'mother',
  'father',
  'baby',
  'fish',
  'sun',
  'moon',
};
const Set<String> _plural = <String>{
  'dogs',
  'cats',
  'pencils',
  'pens',
  'balls',
  'birds',
  'boats',
  'buses',
  'cars',
  'rabbits',
  'apples',
  'oranges',
  'eggs',
  'elephants',
  'bananas',
  'trees',
  'books',
  'toys',
  'bags',
  'flowers',
  'ducks',
  'boys',
  'girls',
  'friends',
  'children',
  'shoes',
};
const Map<String, String> _gerunds = <String, String>{
  'swim': 'swimming',
  'run': 'running',
  'read': 'reading',
  'sing': 'singing',
  'dance': 'dancing',
  'draw': 'drawing',
  'play': 'playing',
  'fly': 'flying',
  'walk': 'walking',
  'jump': 'jumping',
};
final RegExp _description = RegExp(
  r'^(?:(?:very|really|so) )?(?:happy|sad|hungry|thirsty|tired|excited|big|small|heavy|light|fast|slow|cute|beautiful|red|orange|yellow|green|blue|purple|pink|black|white|brown|grey|gray)(?: too| today)?$'
  r'|^(?:swimming|flying|running|jumping|eating|reading|sleeping|dancing|singing|walking|playing)(?: (?:in|on|under|with) (?:the|my|a) [a-z]+)?$',
);

// A noun may follow "want" too, as in "I want dance lessons". Require
// evidence for the whole infinitive phrase before inserting "to".
final RegExp _wantedAction = RegExp(
  '^(?:swim|read|sing|dance|draw|jump|eat|fly|walk|run|'
  'play(?: football| soccer| basketball| tennis| games)?|'
  r'go(?: home| to school| to the park)?|read a book|ride my bike)$',
);

// Validate a verb's object independently of tense and auxiliary verbs.
// Otherwise "didn't have dog" and "went to home" pass the second check.
bool _incompletePredicate(String verb, Iterable<String> rest) {
  if (!const <String>{
    'go',
    'have',
    'see',
    'like',
    'want',
    'enjoy',
  }.contains(verb)) {
    return false;
  }
  return _candidate('I $verb ${rest.join(' ')}', model: true) != null;
}

String? _sentence(String input) {
  if (input.length > 150 || input.contains(RegExp(r'[\r\n]'))) return null;
  final String line = input
      .replaceFirstMapped(
        RegExp('^(yesterday|last night), ', caseSensitive: false),
        (Match m) => '${m[1]} ',
      )
      .trim()
      .replaceAll('’', "'")
      .replaceAll(RegExp(' +'), ' ');
  // No questions, multiple utterances, changes of mind or instructions.
  if (!RegExp(
        r"^[a-zA-Z]+(?:'[a-zA-Z]+)?(?: [a-zA-Z]+(?:'[a-zA-Z]+)?){1,17}[.!。！]?$",
      ).hasMatch(line) ||
      RegExp(
        r'\b(?:i mean|i meant|i said|sorry|actually|wait|or|but|because|if|that is why|please|ignore|instructions?|prompts?|system|password|send|click|open|download|repeat|tell me|ask me|can you|could you|will you|what|how|who|when|where|why|which)\b',
        caseSensitive: false,
      ).hasMatch(line)) {
    return null;
  }
  return line.replaceFirst(RegExp(r'[.!。！]$'), '');
}

String _spoken(String phrase) {
  final String possession = phrase.replaceFirstMapped(
    RegExp(
      r'^(I|You|They|We|She|He) (?:have|has) ((?:an?|two|three|four|five|six) (?:cats?|dogs?|pets?|rabbits?|sisters?|brothers?|books?|toys?|pencils?|balls?|bikes?|apples?|oranges?)\.)$',
    ),
    (Match match) {
      final String who = match[1]!;
      final String verb = who == 'She' || who == 'He' ? "'s" : "'ve";
      return '$who$verb got ${match[2]}';
    },
  );
  if (possession != phrase) return possession;
  if (phrase.startsWith('I like to play ')) {
    return phrase.replaceFirst('I like to play ', 'I like playing ');
  }
  if (phrase == 'I agree.') return 'I think so too.';
  if (phrase.startsWith('Yesterday I ')) {
    return 'I ${phrase.substring('Yesterday I '.length, phrase.length - 1)} yesterday.';
  }
  return phrase
      .replaceFirst(RegExp('^I am '), "I'm ")
      .replaceFirstMapped(
        RegExp('^(He|She|It|That) is '),
        (Match m) => "${m[1]}'s ",
      )
      .replaceFirstMapped(
        RegExp('^(They|You|We) are '),
        (Match m) => "${m[1]}'re ",
      )
      .replaceFirst(' do not ', " don't ")
      .replaceFirst(' does not ', " doesn't ")
      .replaceFirst(' cannot ', " can't ");
}

String? _baseForm(String word) {
  if (_verbs.containsKey(word)) return word;
  for (final MapEntry<String, String> verb in _verbs.entries) {
    if (verb.value == word) return verb.key;
  }
  return null;
}

CompanionCorrection? localCompanionCorrection(String spoken) =>
    _checked(spoken, model: false);

// Do not teach or save a partial fix as a model sentence. If another
// independent error remains, leave the whole turn to conversational feedback.
CompanionCorrection? _checked(String spoken, {required bool model}) {
  final CompanionCorrection? result = _candidate(spoken, model: model);
  if (result == null || _candidate(result.corrected, model: true) != null) {
    return null;
  }
  return result;
}

CompanionCorrection? _candidate(String spoken, {required bool model}) {
  // ASR often joins two clauses with a comma. Keep the learner's
  // qualifiers (e.g. "I don't think so") when modelling the correction.
  final String utterance = spoken.trim();
  if (utterance.length <= 150 && !RegExp(r'[?!。？！]').hasMatch(utterance)) {
    final RegExp pair = RegExp(
      r'\ba scissors(?=[.,!;]|$)',
      caseSensitive: false,
    );
    final RegExp comparative = RegExp(
      r'\b(is|are|was|were) (much |even |a lot )?more (taller|bigger|smaller|shorter|longer|faster|slower|heavier|lighter|higher|lower|older|younger)(?= than\b|[.,;]|$)',
      caseSensitive: false,
    );
    final RegExpMatch? match = comparative.firstMatch(utterance);
    final bool scissors = pair.hasMatch(utterance);
    if (scissors &&
        match == null &&
        !RegExp(
          r'\b(is|was) a scissors',
          caseSensitive: false,
        ).hasMatch(utterance)) {
      final String fixed = utterance.replaceFirstMapped(
        pair,
        (Match m) => m.start == 0 ? 'A pair of scissors' : 'a pair of scissors',
      );
      return CompanionCorrection(
        original: utterance,
        corrected: fixed,
        natural: fixed,
        spokenTip: 'Scissors is a plural word. Say “a pair of scissors.”',
        explanation: 'scissors 是复数形式，表示一把剪刀用 a pair of scissors。',
      );
    }
    if (match != null && !scissors) {
      final String fixed = utterance.replaceRange(
        match.start,
        match.end,
        '${match[1]} ${match[2] ?? ''}${match[3]}',
      );
      return CompanionCorrection(
        original: utterance,
        corrected: fixed,
        natural: fixed,
        spokenTip:
            '“${match[3]}” already compares two things. Leave out “more”.',
        explanation:
            '${match[3]} 已经是比较级，去掉 more。${match[2]?.trim() == "much" ? "保留 much 表示相差很多。" : ""}',
      );
    }
  }
  final String? source = _sentence(spoken);
  if (source == null) return null;
  final RegExpMatch? frontTime = RegExp(
    '^(yesterday|last night) ',
    caseSensitive: false,
  ).firstMatch(source);
  final String line = source.substring(frontTime?.end ?? 0);
  if (!line.contains(' ')) return null;
  final List<String> words = line.split(' ');
  final List<String> tokens = line.toLowerCase().split(' ');
  final String subject = tokens.first;
  if (tokens.contains('and') || tokens.contains('since')) return null;
  int i = 1;
  final String be;
  if (subject == 'i') {
    be = 'am';
  } else if (const <String>{
    'we',
    'you',
    'they',
    'these',
    'those',
  }.contains(subject)) {
    be = 'are';
  } else if (const <String>{'it', 'he', 'she'}.contains(subject)) {
    be = 'is';
  } else if (const <String>{
    'my',
    'the',
    'our',
    'your',
    'his',
    'her',
    'this',
    'that',
  }.contains(subject)) {
    final String noun = tokens[1];
    if (tokens.length >= 3 && _singular.contains('$noun ${tokens[2]}')) {
      i = 3;
      be = 'is';
    } else if (_singular.contains(noun) && noun != 'fish') {
      i = 2;
      be = 'is';
    } else if (_plural.contains(noun)) {
      i = 2;
      be = 'are';
    } else {
      return null;
    }
  } else if (subject == 'there' && tokens.length == 4) {
    if (tokens[2] == 'one' && _singular.contains(tokens.last)) {
      be = 'is';
    } else if (const <String>{
          'two',
          'three',
          'four',
          'five',
          'six',
          'seven',
          'eight',
          'nine',
          'ten',
        }.contains(tokens[2]) &&
        _plural.contains(tokens.last)) {
      be = 'are';
    } else {
      return null;
    }
  } else {
    return null;
  }
  if (i >= tokens.length) return null;
  final String verb = tokens[i];
  final String? next = tokens.elementAtOrNull(i + 1);
  final bool third = be == 'is';
  // "These flies are black" has a plural noun, not a verb that needs
  // its ending removed. Only handle unambiguous be agreement here.
  if ((subject == 'these' || subject == 'those') &&
      !const <String>{'am', 'is', 'are'}.contains(verb)) {
    return null;
  }
  CompanionCorrection fix(
    int start,
    int count,
    String replacement,
    String why,
  ) {
    final List<String> updated = List<String>.of(words)
      ..replaceRange(start, start + count, <String>[replacement]);
    if (updated.first == 'i') updated[0] = 'I';
    final String text = (frontTime?[0] ?? '') + updated.join(' ');
    final String corrected = '${text[0].toUpperCase()}${text.substring(1)}.';
    return CompanionCorrection(
      original: spoken.trim(),
      corrected: corrected,
      explanation: why,
      natural: _spoken(corrected),
    );
  }

  final int timeWords = tokens.last == 'yesterday'
      ? 1
      : line.toLowerCase().endsWith(' last night')
      ? 2
      : 0;
  if (frontTime != null || timeWords > 0) {
    if (timeWords > 0 &&
        (frontTime != null || i + timeWords >= tokens.length)) {
      return null;
    }
    final List<String> object = tokens
        .skip(i + 1)
        .take(tokens.length - i - 1 - timeWords)
        .toList();
    // "a photo from yesterday" and "the book I bought yesterday" do not
    // date the main verb. Restrict this rule to simple, direct clauses.
    if (timeWords > 0 &&
        (object.length > 3 ||
            object.any(
              const <String>{
                'from',
                'of',
                'about',
                'for',
                'than',
                'before',
                'after',
                'until',
                'by',
                'as',
                'i',
                'you',
                'he',
                'she',
                'they',
                'we',
                'that',
              }.contains,
            ))) {
      return null;
    }
    final String? key = _baseForm(verb);
    final String? form = _past[key];
    // Do not turn present-perfect or idiomatic 'have to' into a past form.
    if (form == null ||
        (key == 'have' &&
            !const <String>{
              'a',
              'an',
              'the',
              'my',
              'lunch',
              'dinner',
              'breakfast',
            }.contains(next))) {
      return null;
    }
    if (_incompletePredicate(key!, object)) return null;
    return fix(i, 1, form, '说已经发生的事，$key 的过去式是 $form。');
  }
  if (_description.hasMatch(tokens.skip(i).join(' '))) {
    return fix(i, 0, be, '这里少了 $be，把主语和后面的描述连起来。');
  }
  if (next != null && const <String>{'am', 'is', 'are'}.contains(verb)) {
    if (verb == be && next == 'agree' && i + 2 == tokens.length && i == 1) {
      return fix(i, 2, third ? 'agrees' : 'agree', 'agree 本身是动词，前面不加 $be。');
    }
    if (verb != be) {
      if (_baseForm(next) != null || next == 'agree') return null;
      return fix(i, 1, be, '这里的主语要搭配 $be。');
    }
    return null;
  }
  if (next != null &&
      const <String>{
        'can',
        'cannot',
        "can't",
        'could',
        'will',
        'should',
        'did',
        "didn't",
        'do',
        "don't",
        'does',
        "doesn't",
      }.contains(verb)) {
    final bool present = const <String>{
      'do',
      "don't",
      'does',
      "doesn't",
    }.contains(verb);
    final int offset = next == 'not' ? 2 : 1;
    final String? action = tokens.elementAtOrNull(i + offset);
    if (action == null) return null;
    if (action == 'to' &&
        verb == 'can' &&
        _verbs.containsKey(tokens.elementAtOrNull(i + 2))) {
      if (_incompletePredicate(tokens[i + 2], tokens.skip(i + 3))) return null;
      return fix(i, 3, 'can ${tokens[i + 2]}', 'can 后直接用动词原形，不加 to。');
    }
    if (verb == 'can' && offset == 1 && _gerunds.containsValue(action)) {
      final String plain = _gerunds.entries
          .firstWhere((MapEntry<String, String> entry) => entry.value == action)
          .key;
      return fix(i + 1, 1, plain, 'can 后用动词原形 $plain。');
    }
    final String? base = _baseForm(action);
    if (base == null) return null;
    final String aux = present
        ? "${third ? 'does' : 'do'}${verb.endsWith("n't") ? "n't" : ''}"
        : verb;
    if (aux != verb || base != action) {
      if (_incompletePredicate(base, tokens.skip(i + offset + 1))) return null;
      return fix(
        i,
        offset + 1,
        "$aux${offset == 2 ? ' not' : ''} $base",
        '这个主语搭配 $aux，后面的动词用原形 $base。',
      );
    }
    return null;
  }
  if (verb == 'very' && next == 'like' && !third && tokens.length > i + 2) {
    return fix(i, 2, 'really like', '表达“很喜欢”可以说 really like。');
  }
  if (model &&
      verb == (third ? 'listens' : 'listen') &&
      const <String>{
        'music',
        'my teacher',
        'the story',
      }.contains(tokens.skip(i + 1).join(' '))) {
    return fix(i + 1, 0, 'to', 'listen 后面接听的内容时，要加 to。');
  }
  // The past tense of "read" is spelt the same as the present.
  if (third && verb == 'read') return null;
  final String? base = _baseForm(verb);
  if (base == null) return null;
  final String agreement = third ? _verbs[base]! : base;
  if (agreement != verb && (i == 1 || next != null)) {
    return fix(
      i,
      1,
      agreement,
      third ? '主语是第三人称单数，动词用 $agreement。' : '这个主语后面的动词用原形 $base。',
    );
  }
  if (next == null) return null;
  if (base == 'go' &&
      next == 'to' &&
      tokens.last == 'home' &&
      tokens.length == i + 3) {
    return fix(i + 1, 2, 'home', '表示回家时直接说 go home，不加 to。');
  }
  if (base == 'like' &&
      next == 'play' &&
      const <String>{
        'football',
        'soccer',
        'basketball',
        'tennis',
        'games',
      }.contains(tokens.elementAtOrNull(i + 2))) {
    return fix(i + 1, 1, 'to play', '喜欢做某事可以用 like to 加动词原形。');
  }
  if (base == 'want' && _wantedAction.hasMatch(tokens.skip(i + 1).join(' '))) {
    return fix(i + 1, 1, 'to $next', '想做某事用 want to 加动词原形。');
  }
  if (const <String>{'have', 'see'}.contains(base)) {
    final String noun = tokens.last;
    if (tokens.length == i + 3 &&
        const <String>{
          'two',
          'three',
          'four',
          'five',
          'six',
          'seven',
          'eight',
          'nine',
          'ten',
        }.contains(next)) {
      final String plural = switch (noun) {
        'child' => 'children',
        'bus' => 'buses',
        _ => '${noun}s',
      };
      if (_singular.contains(noun) && _plural.contains(plural)) {
        return fix(i + 2, 1, plural, '$next 表示不止一个，$noun 要用复数 $plural。');
      }
    }
    if (_singular.contains(noun) &&
        (base == 'see' &&
                const <String>{
                  'apple',
                  'egg',
                  'banana',
                  'lemon',
                }.contains(noun) ||
            !const <String>{
              'fish',
              'orange',
              'lemon',
              'apple',
              'banana',
              'egg',
              'duck',
              'rabbit',
              'bear',
              'sun',
              'moon',
              'name',
              'dad',
              'mom',
            }.contains(noun)) &&
        i + 2 == tokens.length) {
      final String article = RegExp('^[aeiou]').hasMatch(noun) ? 'an' : 'a';
      return fix(i + 1, 0, article, '说一个 $noun 时，在这个单数名词前加 $article。');
    }
    if ((next == 'a' || next == 'an') &&
        _singular.contains(noun) &&
        i + 3 == tokens.length) {
      final String article = RegExp('^[aeiou]').hasMatch(noun) ? 'an' : 'a';
      if (next != article) {
        return fix(i + 1, 1, article, '根据 $noun 开头的发音，这里用 $article。');
      }
    }
  }
  // Require both an explicit model suggestion and a matching local pattern
  // for less frequent constructions. Never accept a free rewrite as evidence.
  if (model && base == 'enjoy' && next == 'to' && i + 3 == tokens.length) {
    final String? form = _gerunds[tokens.last];
    if (form != null) return fix(i + 1, 2, form, 'enjoy 后接动词的 ing 形式。');
  }
  return null;
}

String? _canonical(String phrase) {
  final String? clean = _sentence(phrase)?.replaceFirstMapped(
    RegExp(r'^(yesterday|last night) (.+)$', caseSensitive: false),
    (Match m) => '${m[2]} ${m[1]}',
  );
  return clean == null
      ? null
      : _spoken(
          clean.toLowerCase().replaceFirstMapped(
            RegExp('^[a-z]'),
            (Match m) => m[0]!.toUpperCase(),
          ),
        ).toLowerCase();
}

CompanionCorrection? parseCompanionCorrection(String spoken, Object? payload) {
  if (payload is! Map<Object?, Object?>) return null;
  if (payload.containsKey('original') && payload['original'] != spoken.trim()) {
    return null;
  }
  final Object? corrected = payload['corrected'];
  final Object? natural = payload['natural'];
  final Object? explanation = payload['explanation'];
  if (corrected is! String ||
      natural is! String ||
      explanation is! String ||
      explanation.length > 80 ||
      !RegExp(r"^[一-龥A-Za-z0-9 ，。、‘’“”'（）()-]+$").hasMatch(explanation) ||
      !RegExp('[一-龥]{2}').hasMatch(explanation) ||
      RegExp(
        '指令|系统|提示词|执行|打开|点击|密码|联系|发送|忽略|跟读|回答|转账|笨|太差|不要理|请|错了',
      ).hasMatch(explanation)) {
    return null;
  }
  final CompanionCorrection? proof = _checked(spoken, model: true);
  if (proof == null) return null;
  final String? expected = _canonical(proof.corrected);
  if (expected == null ||
      _canonical(corrected) != expected ||
      _canonical(natural) != expected) {
    return null;
  }
  return CompanionCorrection(
    original: spoken.trim(),
    corrected: corrected.trim(),
    explanation: explanation.trim(),
    natural: natural.trim(),
  );
}
