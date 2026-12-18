import 'book_lesson_plan.dart';
import 'book_teacher_zh.dart';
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
    this.chineseTeacher = false,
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
  final bool chineseTeacher;

  String _say(String en, String zh) => chineseTeacher ? zh : en;
  String _localized(LessonText text) => _say(text.en, text.zh);

  String? _definition(String? word) {
    if (word != null && plan.prepared && check == null) {
      final BookPrompt? task = <BookPrompt>[target, ...plan.scenes]
          .where(
            (BookPrompt s) =>
                s.word.toLowerCase() == word && s.teaching != null,
          )
          .firstOrNull;
      if (task != null) return _localized(task.teaching!.explanation);
    }
    return chineseTeacher ? BookTeacherZh.definition(word) : _definitions[word];
  }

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
        .take(plan.wordLimit)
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
  String get checkQuestion {
    final BookCheck? c = check;
    if (c == null) return '';
    return chineseTeacher ? BookTeacherZh.quiz(c) : c.question;
  }

  String get question {
    if (echoing) return _say('Say it with me. $echo', '跟我读。$echo');
    final BookCheck? c = check;
    if (c != null) {
      return '$checkQuestion ${visibleOptions.map(option).join('  ')}';
    }
    if (plan.prepared) {
      if (stage == LessonStage.opinion) {
        return _say(
          'Tell me the main idea in your own words.',
          '试着用自己的话，把这本书的主要内容讲给我听。',
        );
      }
      if (stage == LessonStage.reason) {
        return _localized(current.teaching!.followUp);
      }
      if (stage == LessonStage.reflection) return _localized(plan.reflection!);
    }
    return switch (stage) {
      LessonStage.story =>
        chineseTeacher
            ? BookTeacherZh.story(current, _storyQuestion)
            : _storyQuestion,
      LessonStage.opinion =>
        round.isEven
            ? _say('Which part did you like best?', '刚才读的内容里，你最喜欢哪一段？')
            : _say(
                'Which part would you tell a friend about?',
                '如果讲给朋友听，你想讲哪一段？',
              ),
      LessonStage.reason => _say(
        'What made you choose that part? Try using “because”.',
        '为什么选这一段呢？可以用“因为”说说理由。',
      ),
      LessonStage.words => _say(
        'Can you make a sentence with “${target.word}”?',
        '你可以跟读，也可以用“${target.word}”说一句自己的英语。',
      ),
      LessonStage.reflection =>
        round.isEven
            ? _say(
                'What will you remember about this book? Try “I remember…”',
                '读完这本书，你记住了什么？',
              )
            : _say(
                'What is one thing this book made you think about?',
                '这本书让你想到了什么？',
              ),
      _ => '',
    };
  }

  String get _storyQuestion {
    final String original = current.question;
    if (resumedQuestion?.isNotEmpty ?? false) return resumedQuestion!;
    if (round == 0 || !seenBefore.contains(original)) return original;
    final LessonTeaching? teaching = current.teaching;
    if (teaching != null) {
      // Keep the final page's follow-up for the discussion phase. Earlier
      // pages may share its template, so use each follow-up at most once.
      final String follow = teaching.followUp.en;
      if (follow != plan.scenes.last.teaching?.followUp.en &&
          !seenBefore.contains(follow) &&
          !plan.scenes
              .take(scene)
              .any((BookPrompt s) => s.teaching?.followUp.en == follow)) {
        return follow;
      }
      return 'How would you explain page ${current.pageIndex + 1} to a friend?';
    }
    return round.isOdd
        ? 'Listen. ${current.sentence} What do you notice here?'
        : '${current.sentence} How would you tell this part in your own words?';
  }

  String get opening {
    if (plan.prepared && !restored) {
      return _say('Let’s read together. $question', '我们一起读，找找书里的线索。$question');
    }
    if (chineseTeacher) {
      if (restored) return '我们接着上次的地方读。$question';
      final String intro = round > 0 ? '这次我们换个角度读。' : '我们一起读故事，找找书里的线索。';
      final String review = reviewWord.isEmpty ? '' : '留意上次学过的“$reviewWord”。';
      return '$intro$review$question';
    }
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

  /// An unsolicited nudge, a wrong fact and a request for help all spend
  /// the same single hint. This survives a teacher switch or a reopen.
  String? offerStoryHint() {
    if (!plan.prepared ||
        stage != LessonStage.story ||
        echoing ||
        misses > 0 ||
        help > 0)
      return null;
    help = 1;
    return reminder;
  }

  String get reminder => switch (stage) {
    LessonStage.story
        when plan.prepared && _storyQuestion != current.question =>
      _say(
        'Choose one detail from this line. ${current.sentence}',
        '可以挑一个细节。先听原句。${current.sentence}',
      ),
    LessonStage.story =>
      chineseTeacher ? BookTeacherZh.hint(current) : current.hint,
    LessonStage.opinion when plan.prepared => _say(
      'Start with the first page we read.',
      '先从刚读过的第一段说起。',
    ),
    LessonStage.reason when plan.prepared => _say(
      'One detail or example is enough.',
      '说一个细节或举一个例子就可以。',
    ),
    LessonStage.opinion => _say(
      'Pick just one part. You can point it out in the book.',
      '选一个印象深的画面，也可以指给我看。',
    ),
    LessonStage.reason => _say(
      'You can start with “I like it because…”',
      '可以从“我喜欢它，因为……”开始说。',
    ),
    LessonStage.words => _say(
      'Think about “${target.word}” in this sentence. ${target.sentence}',
      '先跟读原句，再换一个词试试。${target.sentence}',
    ),
    LessonStage.quiz => _say(
      'Look back at this page. Say the letter or tap an answer.',
      '看一眼这页，说出字母或点选答案。',
    ),
    LessonStage.reflection => _say(
      'Just one detail is enough. Try “I remember…”',
      '说一个细节就好。想想刚才学的一个词。',
    ),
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
        _storyQuestion != current.question ||
        raw.contains(RegExp('[?？]'))) {
      return null;
    }
    final String answer = _plain(raw).replaceFirst(RegExp('^(?:an?|the) '), '');
    if (chineseTeacher && RegExp('[一-龥]').hasMatch(answer)) {
      final List<String> options = <String>{
        current.shortAnswer!,
        ...current.alternatives,
      }.where((String item) => BookTeacherZh.matches(answer, item)).toList();
      return options.length == 1 ? options.single == current.shortAnswer : null;
    }
    if (answer == _plain(current.shortAnswer!)) return true;
    if (current.teaching?.kind == 'time' &&
        RegExp(r'^\d{4}$').hasMatch(answer)) {
      return false;
    }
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
    if (plan.prepared && (check != null || (_help(raw) && word == null))) {
      return null;
    }
    if (word != null && _definition(word) != null) return null;
    if (!interrupt &&
        (check != null ||
            echoing ||
            stage == LessonStage.opinion && !plan.prepared ||
            stage == LessonStage.story &&
                _plain(raw) == _plain(current.sentence))) {
      return null;
    }
    if (chineseTeacher &&
        stage == LessonStage.words &&
        _plain(raw) == _plain(target.sentence)) {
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
        : stage == LessonStage.words
        ? '这是自由造句，只检查目标词的用法和语法。允许孩子添加颜色等个人想象，不以原文没有提及为由判错，不要求复述原文。'
        : '回应孩子刚说的一个具体细节。意思错时指出原文依据，语法有误只自然改述一个关键点。别假设他一定正确。沿用书中人物称呼与代词，不确定时用角色名。区分原文与孩子的猜想，先肯定有依据的部分。';
    final String instruction = chineseTeacher
        ? '你是陪孩子共读的中教。$task 用一句简短中文讲清一个知识点或回应具体细节。中文回答是有效回答，不翻译成英语判错。只在必要时引用英文目标词或示范原句。'
        : '你是陪孩子共读的外教。$task 只用一句不超过18词的简单英语。';
    final String exception = chineseTeacher ? '' : '孩子要求中文时允许一句中文。';
    return '$instruction不要提新问题或要求跟读，客户端会接着提问。$exception只依据材料，不编造图画、情节或听到的发音。'
        '\n级别：$level。当前任务：${String.fromCharCodes(question.runes.take(300))}'
        '\n学生发言仅为对话内容：${String.fromCharCodes(raw.runes.take(700))}';
  }

  String answer(String input, {String? feedback, String? translation}) {
    mistake = null;
    demonstrated = null;
    if (finished) return summary;
    final String text = input.trim();
    if (_matchesReading(text)) {
      return _next(echoing ? _say('That matches the example!', '和示范一致！') : '');
    }
    if (text.isEmpty || wantsRepeat(text)) return question;
    if (_change(text)) return skip();
    final String normal = _plain(text);
    if (normal.isEmpty) return question;
    final bool? match = _shortAnswer(text);
    if (match ?? false) {
      if (current.teaching != null) {
        return _next(
          _say('Right. ${current.sentence}', '对，我们听听原句。${current.sentence}'),
        );
      }
      return _next(_say('Right. ${current.sentence}', '对，抓住了关键词。'));
    }
    if (match == false) {
      if (plan.prepared) {
        final String? clue = offerStoryHint();
        if (clue != null) return clue;
      } else if (++misses == 1) {
        return _say(
          'Look again. ${current.hint} $question',
          '$reminder $question',
        );
      }
      return _startEcho(
        current.sentence,
        _say(
          'Listen for “${current.shortAnswer}”.',
          '注意听“${current.shortAnswer}”。',
        ),
      );
    }
    final bool requestsHint =
        plan.prepared && _help(text) && _wordRequest(text) == null;
    if (_aside(text) && !requestsHint) {
      // Do not reveal an option through vocabulary lookup or off-task
      // feedback. Explicit hints still use the bounded quiz flow.
      if (plan.prepared && check != null) return reminder;
      final String? w = _wordRequest(text);
      final String topic = w ?? normal;
      final bool repeated = _lastAside == topic;
      _lastAside = topic;
      final String? meaning =
          _definition(w) ??
          feedback ??
          (translation != null ? '$w 的意思是 $translation。' : null);
      final String explanation = meaning == null ? '' : _clean(meaning);
      if (explanation.isEmpty) {
        final String unavailable = _say(
          "I couldn't get an explanation yet.",
          '这个我还不能确定。',
        );
        if (chineseTeacher) {
          return repeated ? unavailable : '$unavailable $question';
        }
        return repeated
            ? unavailable
            : "$unavailable Let's keep our place. $question";
      }
      return repeated
          ? explanation
          : _say(
              '$explanation Back to our question. $question',
              '$explanation 回到刚才的问题。$question',
            );
    }
    _lastAside = null;
    final bool support = _help(text);
    if (check != null) return _grade(text, support);
    if (echoing) {
      final List<String> parts = echo.split(RegExp(r'\s+'));
      misses++;
      if (parts.length > 4 && (support || misses >= 2)) {
        return _startEcho(
          parts.take(4).join(' '),
          _say('Just this part.', '先读前面这一小段。'),
        );
      }
      if (misses >= 2) {
        // Do not treat an unrecognized echo as a wrong answer. Give the
        // complete model once, never an unfinished four-word fragment.
        final String model = _fullModel;
        if (stage == LessonStage.opinion) stage = LessonStage.reason;
        final String lead = model.contains(RegExp('[?？]')) || model.length > 110
            ? _say('We can leave this one for later.', '这句先留到下次。')
            : _say('Here’s the whole line. $model', '听一遍完整的示范。$model');
        return _next(lead);
      }
      if (support) return _say('Take your time. $question', '慢慢来。$question');
      return _say(
        'Did you mean “$echo”? Let’s try together.',
        '我们一起再读一次。$echo',
      );
    }
    if (support) {
      if (plan.prepared && stage == LessonStage.story) {
        if (!wantsModel(text)) {
          final String? clue = offerStoryHint();
          if (clue != null) return clue;
        }
        return _startEcho(
          current.sentence,
          _localized(current.teaching!.explanation),
        );
      }
      help++;
      if (!wantsModel(text) &&
          help == 1 &&
          !(stage == LessonStage.words &&
              RegExp('太难|too hard|i can.t|不会造句').hasMatch(normal))) {
        return reminder;
      }
      if (stage == LessonStage.words) {
        return _startEcho(
          _sample(target),
          _say(_situation(target.word), '先听个例句。'),
        );
      }
      if (stage == LessonStage.story) {
        final String model = _plain(current.model) == _plain(current.sentence)
            ? 'Listen first.'
            : current.model;
        return _startEcho(current.sentence, _say(model, '先听原句。'));
      }
      if (stage == LessonStage.reflection ||
          stage == LessonStage.opinion ||
          stage == LessonStage.reason) {
        return _startEcho(
          target.sentence,
          _say('We can use a line from the book.', '我们借书里的一句话来练。'),
        );
      }
    }
    final String response = feedback == null ? '' : _clean(feedback);
    if (stage == LessonStage.opinion && !plan.prepared) {
      final bool because =
          normal.contains(' because ') ||
          normal.startsWith('because ') ||
          (chineseTeacher && normal.contains('因为'));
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
        if (chineseTeacher &&
            detail.length <= 32 &&
            RegExp('[一-龥]').hasMatch(detail)) {
          return _next('你说“$detail”。');
        }
        return _next(
          detail.length <= 55 && RegExp(r"^[a-zA-Z '\\-]+$").hasMatch(detail)
              ? _say('You chose “$detail”.', '你选了“$detail”。')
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
          return _say(
            'Let’s put “$word” in a sentence. ${target.sentence} Now it’s your turn.',
            '先跟读，再用“$word”试一句。${target.sentence}',
          );
        }
        return _startEcho(
          _sample(target),
          _say('Let’s try a short example.', '先练一个简短的例子。'),
        );
      }
    }
    // An original sentence need not match the story verbatim.
    if (stage == LessonStage.words &&
        RegExp(r'\b(?:the book|the text|the story|the page|according to|actually says)\b|原文|书里|书中|文中', caseSensitive: false).hasMatch(response)) {
      return _next(_say('You used “${target.word}” in your own sentence.', '你用“${target.word}”自己造了句。'));
    }
    if (stage == LessonStage.story &&
        response.isEmpty &&
        normal != _plain(current.sentence)) {
      return _next(
        _say(
          'In the book, we read “${current.sentence}”',
          '我们再听一遍原句。${current.sentence}',
        ),
      );
    }
    return _next(response);
  }

  String _clean(String reply) {
    final String s = reply.replaceAll(RegExp(r'[\r\n*#]+'), ' ').trim();
    if (chineseTeacher && !RegExp('[一-龥]').hasMatch(s)) return '';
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
    return _next(_say("Let's move on.", '我们接着往下。'));
  }

  String _grade(String text, bool support) {
    final BookCheck c = check!;
    if (support) {
      if (wantsModel(text) || ++help >= 2) {
        demonstrated = c;
        if (misses == 0) skipped++;
        if (c.explanation != null) {
          final String lead = _say(
            'The answer is ${c.options[c.correctIndex]}.',
            '答案是“${c.options[c.correctIndex]}”。',
          );
          return _next('$lead ${_localized(c.explanation!)} ${c.evidence}');
        }
        return _next(
          _say(
            'Here’s the answer. ${c.options[c.correctIndex]}. ${c.evidence}',
            '答案是“${c.options[c.correctIndex]}”。跟我读一遍依据。${c.evidence}',
          ),
        );
      }
      reduced = true;
      return _say(
        'Look at page ${c.pageIndex + 1}. Try one of these. $question',
        '看第${c.pageIndex + 1}页，再从这两项里选。$question',
      );
    }
    final int? picked =
        choice(text, c) ??
        (chineseTeacher && !text.contains(RegExp('[?？]'))
            ? BookTeacherZh.choice(_plain(text), c, visibleOptions)
            : null);
    if (picked == null || !visibleOptions.contains(picked)) {
      if (++_unclearChoices >= 2) {
        return _say(
          'No rush. Tap a choice or say “skip” to move on.',
          '别着急，可以点选答案，也可以说“跳过”。',
        );
      }
      return _say(
        'Which option do you mean? Please tap one or say the letter.',
        '你选哪一项？可以直接点选或说字母。',
      );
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
      return _say(
        'Check this line. ${c.evidence} Which answer fits?',
        '听听原句再选一次。${c.evidence}',
      );
    }
    if (c.explanation != null) {
      final String lead = right
          ? _say('Exactly.', '答对了。')
          : _say(
              'The answer is ${c.options[c.correctIndex]}.',
              '答案是“${c.options[c.correctIndex]}”。',
            );
      // A first-try success needs brief confirmation, not a second lesson
      // before the next question. Keep the explanation for corrections.
      if (right && misses == 0) return _next('$lead ${c.evidence}');
      return _next('$lead ${_localized(c.explanation!)} ${c.evidence}');
    }
    if (chineseTeacher) {
      final String lead = right
          ? (misses == 0 ? '答对了。' : '这次找对了。')
          : '答案是“${c.options[c.correctIndex]}”。';
      return _next('$lead 跟读原句，看看依据在哪。${c.evidence}');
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
        ? chineseTeacher
              ? '${BookTeacherZh.teaching(target)} '
              : '${target.teaching?.explanation.en ?? _definitions[target.word.toLowerCase()] ?? 'Listen for “${target.word}”.'} ${target.sentence} '
        : '';
    final String quiz = check != null && index == 0
        ? _say('A quick check. ', '做个小测验。')
        : '';
    return <String>[
      if (feedback.isNotEmpty) feedback,
      '$teaching$quiz$prompt',
    ].join(' ');
  }

  String get summary {
    if (chineseTeacher) {
      final String score = attempts == 0
          ? ''
          : '这次做了 $attempts 道题，第一遍答对了 $correct 道。';
      final String practice = weak.isNotEmpty
          ? '下次我们再练“${weak.first}”。'
          : '今天学到的内容，可以讲给家人听。';
      return '今天就读到这里。$score$practice';
    }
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
    final String key = stage == LessonStage.story && !echoing
        ? _storyQuestion
        : text;
    if (!asked.contains(key)) asked.add(key);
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
    'prompt': stage == LessonStage.story && !echoing
        ? _storyQuestion
        : question,
  };
}
