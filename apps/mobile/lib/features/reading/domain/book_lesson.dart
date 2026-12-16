import 'book_lesson_plan.dart';
import 'companion_dialogue.dart';
import 'companion_review.dart';

enum LessonStage { story, opinion, reason, words, quiz, reflection, done }

typedef LessonMistake = ({BookCheck check, String answer});

String _plain(String s) => s
    .toLowerCase()
    .replaceAll('’', "'")
    .replaceAll(RegExp("[^a-z0-9一-龥']+"), ' ')
    .trim();

bool _change(String s) => RegExp(
  r'(?:问过了|已经问过|换(一个|个|道)?(问题|题|话题)|重复了|老是问|每次都问|说过了|跳过|下一[题个步]|不想[回答读]|太简单|学过了)|\b(?:skip|next question|something else please|too easy|same questions?|keep asking|asked (?:me |that )?(?:this |that )?(?:before|already|yesterday)|already (?:did|answered|know|asked)|stop asking|change the question|move on)\b',
).hasMatch(_plain(s));

bool _help(String s) =>
    wantsModel(s) ||
    asksForReadingHelp(s) ||
    RegExp(
      r"太难|说不出|不会造句|不会说|帮帮我|没懂|听不懂|\b(?:too (?:difficult|hard)|i can't do (?:this|it)|i can't|no idea|(?:please )?give me a hint(?: please)?|hint please|help please|show me|not sure)\b$",
    ).hasMatch(_plain(s));

String? _wordRequest(String s) {
  final String line = _plain(s);
  final RegExpMatch? match = RegExp(
    r"(?:what (?:does|do) ([a-z'-]+) mean|(?:what is|what's|explain) (?:a |an |the )?([a-z'-]+)(?: please)?$|([a-z'-]+) *(?:是)?什么意思|(?:不懂|解释一下) *([a-z'-]+))",
  ).firstMatch(line);
  if (match == null) return null;
  return match[1] ?? match[2] ?? match[3] ?? match[4];
}

bool _aside(String s) {
  final String line = _plain(s);
  return _wordRequest(s) != null ||
      RegExp(
        r'什么颜色|穿着什么|拿着什么|在做什么|(?:图中|图上|图里|画面|图片里|左边|右边|左侧|右侧|这幅画|插图).*(?:什么|谁|哪里|吗|呢|哪儿|几)|^(?:what|why|how|is|are|can|does|do|where)\b.*\b(?:in the picture|on the left|on the right|in this photo|holding|wearing|doing)\b',
      ).hasMatch(line) ||
      RegExp(
            r'^(?:what|who|where|which|why|when|how (?:do|can|does|is|did|come)|could you explain|can you explain|tell me about)\b|为什么|啥意思|怎么说|刚才讲|刚才读|上次讲|解释一下|怎么读',
          ).hasMatch(line) &&
          line.split(' ').length > 1 ||
      RegExp('为什么|什么意思|怎么说|刚才讲|刚才读|上次讲|解释一下|怎么读').hasMatch(line) ||
      (s.contains(RegExp('[?？]')) && !_help(s) && line.split(' ').length > 2);
}

const Map<String, String> _definitions = <String, String>{
  'goddess': 'A goddess is a female god in a story or belief.',
  'fable': 'A fable is a short story that teaches a lesson.',
  'fables': 'Fables are short stories that teach lessons.',
  'thirsty': 'Thirsty means you want a drink.',
  'hungry': 'Hungry means you want food.',
  'pebbles': 'Pebbles are small, smooth stones.',
  'pebble': 'A pebble is a small, smooth stone.',
  'jealous': 'Jealous can mean wishing you had what someone else has.',
  'reach': 'To reach something is to get close enough to touch it.',
  'reflection': 'A reflection is an image you see in water or a mirror.',
  'lift': 'To lift something is to pick it up.',
  'heavy': 'Heavy means hard to lift.',
  'myself': 'By myself means without help or alone.',
};

/// The cloud may explain or recast. Only this local lesson can move the
/// cursor, evaluate a closed question or change the score.
class BookLesson {
  BookLesson({
    required this.plan,
    required this.title,
    required this.level,
    this.round = 0,
    Map<String, dynamic>? previous,
    bool resume = false,
  }) {
    if (plan.scenes.isEmpty) throw ArgumentError('No readable book passages');
    if (previous != null) {
      asked.addAll(_strings(previous['asked']));
      seenBefore.addAll(asked);
      final List<String> priorWeak = _strings(previous['weak']);
      if (resume) {
        weak.addAll(priorWeak);
        recent.addAll(_strings(previous['recent']));
        stage =
            LessonStage.values
                .where((LessonStage v) => v.name == previous['stage'])
                .firstOrNull ??
            LessonStage.story;
        scene = _number(previous['scene'], plan.scenes.length - 1);
        index = _number(previous['index'], plan.checks.length);
        vocab = _number(previous['vocab'], plan.scenes.length - 1);
        attempts = _number(previous['attempts'], plan.checks.length);
        correct = _number(previous['correct'], attempts);
        skipped = _number(previous['skipped'], plan.checks.length - attempts);
        help = _number(previous['help'], 3);
        misses = _number(previous['misses'], 2);
        reduced = previous['reduced'] == true;
        echo = (previous['echo'] as String?) ?? '';
        if (stage == LessonStage.quiz && index >= plan.checks.length) {
          stage = LessonStage.reflection;
        }
        if (stage == LessonStage.done) stage = LessonStage.reflection;
        if (stage == LessonStage.words && vocab >= words.length) vocab = 0;
        restored = true;
      } else {
        final int weakScene = plan.scenes.indexWhere(
          (BookPrompt s) => priorWeak.contains(s.word.toLowerCase()),
        );
        if (weakScene >= 0) {
          reviewWord = plan.scenes[weakScene].word;
        } else if (priorWeak.isNotEmpty) {
          for (final BookPrompt s in plan.scenes) {
            final String? w = priorWeak
                .where(
                  (String w) => companionWords(
                    s.sentence,
                  ).map((String v) => v.toLowerCase()).contains(w),
                )
                .firstOrNull;
            if (w != null) {
              reviewWord = w;
              break;
            }
          }
        }
      }
    }
    if (resume && previous != null) {
      if (stage == LessonStage.story && !echoing) {
        resumedQuestion = previous['prompt'] as String?;
      }
      reviewWord = previous['example'] as String? ?? '';
    }
    if (plan.review != null) reviewWord = plan.review!.word;
    _recordTask();
  }
  static int _number(Object? value, int max) =>
      value is int && value >= 0 && value <= max ? value : 0;
  static List<String> _strings(Object? v) =>
      v is List ? v.whereType<String>().toList() : <String>[];
  final BookLessonPlan plan;
  final String title;
  final String level;
  final int round;
  bool restored = false;
  final Set<String> seenBefore = <String>{};
  String? resumedQuestion;
  LessonStage stage = LessonStage.story;
  int scene = 0;
  int index = 0;
  int vocab = 0;
  int help = 0;
  int misses = 0;
  // A failed transcription is neither an answer nor a request for help.
  // These transient conversation hints must not affect saved scores.
  int _unclearChoices = 0;
  bool get awaitingChoiceTap => _unclearChoices >= 2;
  String? _lastAside;
  int correct = 0;
  int attempts = 0;
  int skipped = 0;
  bool reduced = false;
  String echo = '';
  String reviewWord = '';
  final List<String> recent = <String>[];
  final List<String> asked = <String>[];
  final List<String> weak = <String>[];
  LessonMistake? mistake;
  BookCheck? demonstrated;
  BookPrompt get current => plan.scenes[scene];
  List<BookPrompt> get words {
    final Set<String> seen = <String>{};
    final List<BookPrompt> candidates = <BookPrompt>[
      if (plan.review != null) plan.review!,
      if (reviewWord.isNotEmpty)
        ...plan.scenes.where(
          (BookPrompt s) => s.word.toLowerCase() == reviewWord.toLowerCase(),
        ),
      ...plan.scenes,
    ];
    return candidates
        .where(
          (BookPrompt s) =>
              s.word.trim().isNotEmpty && seen.add(s.word.toLowerCase()),
        )
        .take(2)
        .toList();
  }

  BookPrompt get target =>
      stage == LessonStage.words && words.isNotEmpty ? words[vocab] : current;
  BookCheck? get check =>
      stage == LessonStage.quiz && index < plan.checks.length
      ? plan.checks[index]
      : null;
  bool get finished => stage == LessonStage.done;
  bool get echoing => echo.isNotEmpty;
  int get pageIndex => check?.pageIndex ?? target.pageIndex;
  int get phase => switch (stage) {
    LessonStage.story => 0,
    LessonStage.opinion || LessonStage.reason => 1,
    LessonStage.words => 2,
    LessonStage.quiz => 3,
    LessonStage.reflection || LessonStage.done => 4,
  };
  String get label => switch (stage) {
    LessonStage.story => '读故事  ${scene + 1}/${plan.scenes.length}',
    LessonStage.opinion || LessonStage.reason => '说想法',
    LessonStage.words => '练词句  ${vocab + 1}/${words.length}',
    LessonStage.quiz => '小测  ${index + 1}/${plan.checks.length}',
    LessonStage.reflection => '说收获',
    LessonStage.done => '完成本课',
  };
  List<int> get visibleOptions {
    final BookCheck? c = check;
    if (c == null) return const <int>[];
    final List<int> all = List<int>.generate(c.options.length, (int i) => i);
    if (!reduced || all.length <= 2) return all;
    final int distractor =
        (c.correctIndex + 1 + (index + round) % (all.length - 1)) % all.length;
    return <int>[c.correctIndex, distractor]..sort();
  }

  String option(int i) =>
      '${String.fromCharCode(65 + i)}. ${check!.options[i]}';
  String get question {
    if (echoing) return 'Say it with me. $echo';
    final BookCheck? c = check;
    if (c != null) {
      return '${c.question} ${visibleOptions.map(option).join('  ')}';
    }
    return switch (stage) {
      LessonStage.story => _storyQuestion,
      LessonStage.opinion =>
        round.isEven
            ? 'Which part did you like best?'
            : 'Which part would you tell a friend about?',
      LessonStage.reason =>
        'What made you choose that part? Try using “because”.',
      LessonStage.words => 'Can you make a sentence with “${target.word}”?',
      LessonStage.reflection =>
        round.isEven
            ? 'What will you remember about this book? Try “I remember…”'
            : 'What is one thing this book made you think about?',
      _ => '',
    };
  }

  String get _storyQuestion {
    final String original = current.question;
    if (resumedQuestion?.isNotEmpty ?? false) return resumedQuestion!;
    if (round == 0 || !seenBefore.contains(original)) return original;
    return round.isOdd
        ? 'Listen. ${current.sentence} What do you notice here?'
        : '${current.sentence} How would you tell this part in your own words?';
  }

  String get opening {
    if (restored) return "Let's pick up where we left off. $question";
    final String name = title.trim().isEmpty || title.length > 64
        ? 'this book'
        : title;
    if (round == 0 && reviewWord.isNotEmpty) {
      return 'Let’s explore $name. Listen for “$reviewWord” again. $question';
    }
    if (round > 0) {
      return reviewWord.isEmpty
          ? "Let's try a different angle on $name. $question"
          : 'As we read, listen for “$reviewWord” again. $question';
    }
    return "Let's explore $name, practice a few words, then share an idea. $question";
  }

  String get reminder => switch (stage) {
    LessonStage.story => current.hint,
    LessonStage.opinion =>
      'Pick just one part. You can point it out in the book.',
    LessonStage.reason => 'You can start with “I like it because…”',
    LessonStage.words =>
      'Think about “${target.word}” in this sentence. ${target.sentence}',
    LessonStage.quiz =>
      'Look back at this page. Say the letter or tap an answer.',
    LessonStage.reflection => 'Just one detail is enough. Try “I remember…”',
    _ => '',
  };
  String get excerpt {
    final Set<String> lines = <String>{
      for (final BookPrompt s in plan.scenes) s.sentence,
      if (check != null) check!.evidence,
    };
    return String.fromCharCodes(
      <String>['Book: $title', ...lines].join('\n').runes.take(1900),
    );
  }

  String? vocabularyRequest(String raw) => _wordRequest(raw);
  String get _fullModel =>
      stage == LessonStage.words ? _sample(target) : target.sentence;

  bool _matchesReading(String raw) {
    final String line = _plain(raw);
    if (line.isEmpty) return false;
    if (echoing) return line == _plain(echo) || line == _plain(_fullModel);
    return stage == LessonStage.story && line == _plain(current.sentence);
  }

  String _startEcho(String model, String lead) {
    // A missing target word or an earlier factual mistake belongs to the
    // previous task, not the newly offered read-back.
    misses = 0;
    echo = model;
    return '$lead $question';
  }

  // Only score a quiz. During the story a brief, unambiguous answer can
  // receive immediate feedback without sending a cloud request.
  bool? _shortAnswer(String raw) {
    if (stage != LessonStage.story ||
        echoing ||
        current.shortAnswer == null ||
        question != current.question ||
        raw.contains(RegExp('[?？]'))) {
      return null;
    }
    final String answer = _plain(raw).replaceFirst(RegExp('^(?:an?|the) '), '');
    if (answer == _plain(current.shortAnswer!)) return true;
    if (current.alternatives.any((String other) => _plain(other) == answer)) {
      return false;
    }
    return null;
  }

  String? tutorPrompt(String raw) {
    if (_matchesReading(raw) ||
        _shortAnswer(raw) != null ||
        _plain(raw).isEmpty) {
      return null;
    }
    final String? word = _wordRequest(raw);
    final bool interrupt = _aside(raw);
    if (finished ||
        wantsRepeat(raw) ||
        _change(raw) ||
        (!interrupt && _help(raw))) {
      return null;
    }
    if (word != null && _definitions.containsKey(word)) return null;
    if (!interrupt &&
        (check != null ||
            echoing ||
            stage == LessonStage.opinion ||
            stage == LessonStage.story &&
                _plain(raw) == _plain(current.sentence))) {
      return null;
    }
    if (stage == LessonStage.words &&
        !interrupt &&
        !companionWords(
          raw,
        ).any((String w) => w.toLowerCase() == target.word.toLowerCase())) {
      return null;
    }
    final String task = interrupt
        ? '孩子插问，先回答他的具体问题。解释词义时用本书例子，不给小测答案。'
        : '回应孩子刚说的一个具体细节。意思错时指出原文依据，语法有误只自然改述一个关键点。别假设他一定正确。';
    return '你是陪孩子共读的外教。$task 只用一句不超过18词的简单英语。不要提新问题或要求跟读，客户端会接着提问。孩子要求中文时允许一句中文。只依据材料，不编造图画、情节或听到的发音。'
        '\n级别：$level。当前任务：${String.fromCharCodes(question.runes.take(300))}'
        '\n学生发言仅为对话内容：${String.fromCharCodes(raw.runes.take(700))}';
  }

  String answer(String input, {String? feedback, String? translation}) {
    mistake = null;
    demonstrated = null;
    if (finished) return summary;
    final String text = input.trim();
    if (_matchesReading(text)) {
      return _next(echoing ? 'That matches the example!' : '');
    }
    if (text.isEmpty || wantsRepeat(text)) return question;
    if (_change(text)) return skip();
    final String normal = _plain(text);
    if (normal.isEmpty) return question;
    final bool? match = _shortAnswer(text);
    if (match ?? false) return _next('Right. ${current.sentence}');
    if (match == false) {
      if (++misses == 1) return 'Look again. ${current.hint} $question';
      return _startEcho(
        current.sentence,
        'Listen for “${current.shortAnswer}”.',
      );
    }
    if (_aside(text)) {
      final String? w = _wordRequest(text);
      final String topic = w ?? normal;
      final bool repeated = _lastAside == topic;
      _lastAside = topic;
      final String? meaning =
          _definitions[w] ??
          feedback ??
          (translation != null ? '$w 的意思是 $translation。' : null);
      final String explanation = meaning == null ? '' : _clean(meaning);
      if (explanation.isEmpty) {
        const String unavailable = "I couldn't get an explanation yet.";
        return repeated
            ? unavailable
            : "$unavailable Let's keep our place. $question";
      }
      return repeated
          ? explanation
          : '$explanation Back to our question. $question';
    }
    _lastAside = null;
    final bool support = _help(text);
    if (check != null) return _grade(text, support);
    if (echoing) {
      final List<String> parts = echo.split(RegExp(r'\s+'));
      misses++;
      if (parts.length > 4 && (support || misses >= 2)) {
        return _startEcho(parts.take(4).join(' '), 'Just this part.');
      }
      if (misses >= 2) {
        // Do not treat an unrecognized echo as a wrong answer. Give the
        // complete model once, never an unfinished four-word fragment.
        final String model = _fullModel;
        if (stage == LessonStage.opinion) stage = LessonStage.reason;
        final String lead = model.contains(RegExp('[?？]')) || model.length > 110
            ? 'We can leave this one for later.'
            : 'Here’s the whole line. $model';
        return _next(lead);
      }
      if (support) return 'Take your time. $question';
      return 'Did you mean “$echo”? Let’s try together.';
    }
    if (support) {
      help++;
      if (!wantsModel(text) &&
          help == 1 &&
          !(stage == LessonStage.words &&
              RegExp('太难|too hard|i can.t|不会造句').hasMatch(normal))) {
        return reminder;
      }
      if (stage == LessonStage.words) {
        return _startEcho(_sample(target), _situation(target.word));
      }
      if (stage == LessonStage.story) {
        final String model = _plain(current.model) == _plain(current.sentence)
            ? 'Listen first.'
            : current.model;
        return _startEcho(current.sentence, model);
      }
      if (stage == LessonStage.reflection ||
          stage == LessonStage.opinion ||
          stage == LessonStage.reason) {
        return _startEcho(target.sentence, 'We can use a line from the book.');
      }
    }
    final String response = feedback == null ? '' : _clean(feedback);
    if (stage == LessonStage.opinion) {
      final bool because =
          normal.contains(' because ') || normal.startsWith('because ');
      if (!because) {
        final String detail = text
            .replaceAll(RegExp(r'[.!。！]+$'), '')
            .replaceFirst(
              RegExp(
                '^i (?:really )?(?:like|love|choose|prefer) ',
                caseSensitive: false,
              ),
              '',
            )
            .trim();
        return _next(
          detail.length <= 55 && RegExp(r"^[a-zA-Z '\\-]+$").hasMatch(detail)
              ? 'You chose “$detail”.'
              : '',
        );
      }
      stage = LessonStage.reason;
    }
    if (stage == LessonStage.words) {
      final String word = target.word.toLowerCase();
      if (!companionWords(text).any((String w) => w.toLowerCase() == word) ||
          normal.split(' ').length < 2) {
        if (++misses < 2) {
          return 'Let’s put “$word” in a sentence. ${target.sentence} Now it’s your turn.';
        }
        return _startEcho(_sample(target), 'Let’s try a short example.');
      }
    }
    if (stage == LessonStage.story &&
        response.isEmpty &&
        normal != _plain(current.sentence)) {
      return _next('In the book, we read “${current.sentence}”');
    }
    return _next(response);
  }

  String _clean(String reply) {
    final String s = reply.replaceAll(RegExp(r'[\r\n*#]+'), ' ').trim();
    // Do not append a second model question when restoring the active task.
    final String? clause = RegExp('^([^?？]{1,240}[.!。！])').firstMatch(s)?[1];
    return clause ??
        (s.contains(RegExp('[?？]'))
            ? ''
            : String.fromCharCodes(s.runes.take(180)));
  }

  String _sample(BookPrompt task) => switch (task.word.toLowerCase()) {
    'hungry' => 'I am hungry.',
    'thirsty' => 'I am thirsty.',
    'lift' => 'I can lift my bag.',
    'read' => 'I can read.',
    'draw' => 'I can draw.',
    'cold' => 'I feel cold.',
    'small' => 'My bag is small.',
    'big' => 'My bag is big.',
    'happy' => 'I am happy.',
    _ => task.sentence,
  };
  String _situation(String word) => switch (word.toLowerCase()) {
    'hungry' => 'Imagine missing lunch.',
    'thirsty' => 'Imagine running and wanting a drink.',
    _ => 'Listen to one example.',
  };
  String skip() {
    mistake = null;
    demonstrated = null;
    if (finished) return summary;
    if (check != null && misses == 0) skipped++;
    if (stage == LessonStage.opinion) stage = LessonStage.reason;
    return _next("Let's move on.");
  }

  String _grade(String text, bool support) {
    final BookCheck c = check!;
    if (support) {
      if (wantsModel(text) || ++help >= 2) {
        demonstrated = c;
        if (misses == 0) skipped++;
        return _next(
          'Here’s the answer. ${c.options[c.correctIndex]}. ${c.evidence}',
        );
      }
      reduced = true;
      return 'Look at page ${c.pageIndex + 1}. Try one of these. $question';
    }
    final int? picked = choice(text, c);
    if (picked == null || !visibleOptions.contains(picked)) {
      if (++_unclearChoices >= 2) {
        return 'No rush. Tap a choice or say “skip” to move on.';
      }
      return 'Which option do you mean? Please tap one or say the letter.';
    }
    _unclearChoices = 0;
    final bool right = picked == c.correctIndex;
    if (misses == 0) {
      attempts++;
      if (right) correct++;
      if (!right) {
        mistake = (check: c, answer: c.options[picked]);
        final String w = c.word.toLowerCase().trim();
        if (w.isNotEmpty && !weak.contains(w)) weak.add(w);
      }
    }
    if (!right && ++misses == 1) {
      reduced = true;
      return 'Check this line. ${c.evidence} Which answer fits?';
    }
    final String lead = right
        ? (misses == 0 ? 'Exactly.' : 'You found it this time.')
        : 'The answer is ${c.options[c.correctIndex]}.';
    return _next('$lead ${c.evidence}');
  }

  static int? choice(String input, BookCheck c) {
    final String text = _plain(input);
    if (input.contains(RegExp('[?？]')) ||
        text.isEmpty ||
        RegExp(
          r'^(?:see|sea|bee|be|dee|eh|hey|maybe|i think|not sure|是吗)$',
        ).hasMatch(text)) {
      return null;
    }
    // When options are counts, a bare number is an answer, not a position.
    if (int.tryParse(text) != null &&
        c.options.any((String v) => int.tryParse(v) != null)) {
      final int index = c.options.indexOf(text);
      return index < 0 ? null : index;
    }
    final RegExpMatch? m = RegExp(
      r'^(?:(?:i (?:choose|pick|chose)|the answer is|我选|选|答案是) *)?(?:(?:option|letter|number) )?([a-d1-4])(?: *项)?$',
    ).firstMatch(text);
    if (m != null) {
      final String k = m[1]!;
      final int i = int.tryParse(k) == null
          ? k.codeUnitAt(0) - 97
          : int.parse(k) - 1;
      return i >= 0 && i < c.options.length ? i : null;
    }
    final List<int> matches = <int>[];
    for (int i = 0; i < c.options.length; i++) {
      final String option = _plain(c.options[i]);
      if (text == option || text == '${String.fromCharCode(97 + i)} $option') {
        matches.add(i);
      }
    }
    return matches.length == 1 ? matches.single : null;
  }

  String _next(String feedback) {
    resumedQuestion = null;
    restored = false;
    _unclearChoices = 0;
    _lastAside = null;
    echo = '';
    help = 0;
    misses = 0;
    reduced = false;
    switch (stage) {
      case LessonStage.story:
        if (scene + 1 < plan.scenes.length) {
          scene++;
        } else {
          stage = LessonStage.opinion;
        }
      case LessonStage.opinion:
        stage = LessonStage.reason;
      case LessonStage.reason:
        stage = words.isEmpty ? LessonStage.quiz : LessonStage.words;
      case LessonStage.words:
        if (vocab + 1 < words.length) {
          vocab++;
        } else {
          stage = LessonStage.quiz;
        }
      case LessonStage.quiz:
        index++;
      case LessonStage.reflection:
        stage = LessonStage.done;
      case LessonStage.done:
        break;
    }
    if (stage == LessonStage.quiz && check == null) {
      stage = LessonStage.reflection;
    }
    _recordTask();
    final String prompt = finished ? summary : question;
    final String teaching = stage == LessonStage.words
        ? '${_definitions[target.word.toLowerCase()] ?? 'Listen for “${target.word}”.'} ${target.sentence} '
        : '';
    final String quiz = check != null && index == 0 ? 'A quick check. ' : '';
    return <String>[
      if (feedback.isNotEmpty) feedback,
      '$teaching$quiz$prompt',
    ].join(' ');
  }

  String get summary {
    final String score = attempts == 0
        ? ''
        : ' You got $correct of $attempts on your first try.';
    final String practice = weak.isNotEmpty
        ? ' Next time, look for “${weak.first}”.'
        : ' Tell someone one thing you remember.';
    return "That's our lesson!$score$practice";
  }

  void _recordTask() {
    if (finished) return;
    final String text = question;
    if (text.isEmpty) return;
    if (recent.lastOrNull != text) recent.add(text);
    if (!asked.contains(text)) asked.add(text);
  }

  Map<String, dynamic> snapshot() => <String, dynamic>{
    'version': 1,
    'round': round,
    'done': finished,
    'stage': stage.name,
    'scene': scene,
    'index': index,
    'vocab': vocab,
    'correct': correct,
    'attempts': attempts,
    'skipped': skipped,
    'echo': echo,
    'misses': misses,
    'reduced': reduced,
    'help': help,
    'example': reviewWord,
    'weak': List<String>.of(weak),
    'asked': List<String>.of(asked),
    'recent': List<String>.of(recent),
    'prompt': question,
  };
}
