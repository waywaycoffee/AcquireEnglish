import 'companion_dialogue.dart';

enum _Step { explore, clue, choice, echo, extend, inside, detail, free }

/// One session per page. Answers are matched to the current question, never
/// to an arbitrary word in the story or in the learner's last utterance.
class ReadingGuide {
  ReadingGuide(
    this.passage, {
    this.reviewPrompt,
    this.lastPage = false,
    this.chineseTeacher = false,
  }) : _lines = readingLines(passage),
       _focus = _PageFocus.fromText(passage, chineseTeacher: chineseTeacher);

  final String passage;
  final bool lastPage;
  final bool chineseTeacher;

  bool _echoPrompt(String text) =>
      text.endsWith(chineseTeacher ? '你也试着读一遍好吗？' : 'Can you say it with me?');

  /// An FSRS example supplies context for a practice task, never a story page.
  final String? reviewPrompt;
  final List<String> _lines;
  final _PageFocus? _focus;
  _Step _step = _Step.explore;
  String? _last;
  bool _gaveStarter = false;

  // Ask for a prediction on narrative pages instead of always requesting an echo.
  late final String? opening = _opening();
  late final bool _definition = RegExp(
    r'^\s*(?:glossary\b|(?:[A-Za-z-]+[ ,]+)?(?:noun|verb|adjective|adverb|pronoun|n\.|v\.|adj\.|adv\.)[,:. )])',
    caseSensitive: false,
  ).hasMatch(passage);
  late final String? _headword = RegExp(
    r'^\s*(?:glossary[ :]+)?([A-Za-z-]{2,})[ ,(]+(?:noun|verb|adjective|adverb|pronoun|n\.|v\.|adj\.|adv\.)[,:. )]',
    caseSensitive: false,
  ).firstMatch(passage)?[1];
  bool get _story =>
      !lastPage &&
      !_definition &&
      _lines.isNotEmpty &&
      _lines.first.endsWith('.') &&
      _lines.first.split(' ').length >= 8 &&
      _lines.first.split(' ').length <= 19 &&
      !RegExp(
        r'^I (?:can|cannot) ',
        caseSensitive: false,
      ).hasMatch(_lines.first);
  String? _opening() {
    if (reviewPrompt != null) return reviewPrompt;
    if (_definition) {
      return _headword == null
          ? chineseTeacher
                ? '你想先了解哪个词？'
                : 'Which word would you like to explore?'
          : chineseTeacher
          ? '先看看“$_headword”，你觉得它是什么意思？'
          : 'Let’s look at “$_headword”. What do you think it means?';
    }
    if (_focus != null) return _focus.question;
    if (_story) {
      return chineseTeacher
          ? '我们读到这里了。${_lines.first} 你猜接下来会发生什么？'
          : '${_lines.first} What do you think happens next?';
    }
    return openingLine(passage, chineseTeacher: chineseTeacher);
  }

  String get _storyClue => chineseTeacher
      ? '先找出这句话里的主角。你猜接下来会怎样？'
      : 'Choose someone or something in that sentence. What might they do next?';

  /// Only the first, book-derived question gets a single automatic nudge.
  String? get nudge {
    if (_step != _Step.explore || _last != null || opening == null) return null;
    if (reviewPrompt != null || _definition) return null;
    if (_focus != null) return _focus.clue;
    if (_story) return _storyClue;
    if (!_echoPrompt(opening!)) return null;
    return _starter(_lines.first);
  }

  String? giveNudge() {
    final String? hint = nudge;
    if (hint == null) return null;
    return _say(_Step.clue, hint);
  }

  String _say(_Step next, String text) {
    _step = next;
    _last = text;
    _remember(text);
    return text;
  }

  // Short local answers stay attached to the question that elicited them.
  // Keep teacher prompts only, scoped to this page. A cloud response may
  // have changed the topic, even if the local state machine hasn't moved.
  final List<String> _recent = <String>[];

  void _remember(String line) {
    if (line.isEmpty || _recent.lastOrNull == line) return;
    _recent.add(line);
    if (_recent.length > 8) _recent.removeAt(0);
  }

  bool _asked(String prompt) =>
      _recent.any((String line) => line.endsWith(prompt));

  String? respond(String child, String previous) {
    _remember(previous);
    if (wantsRepeat(child)) return previous.isEmpty ? null : previous;
    if (reviewPrompt != null || _definition) return null;
    // Reading a question aloud can itself sound like an interruption.
    final bool active = previous == (_last ?? opening);
    final String? first = _lines.firstOrNull;
    if (active &&
        first != null &&
        _isQuestion(first) &&
        (_step == _Step.echo || _echoPrompt(previous)) &&
        _spokenQuestion(child) == _spokenQuestion(first)) {
      return _say(
        _Step.extend,
        chineseTeacher
            ? '你读出了这个问题。换成你，会怎么回答？'
            : 'You read the question. How would you answer it?',
      );
    }
    final ReadingIntent intent = readingIntent(child);
    switch (intent) {
      case ReadingIntent.pause:
        return _say(
          _Step.free,
          chineseTeacher ? '好，慢慢想，我等你。' : 'Of course. Take your time.',
        );
      case ReadingIntent.change:
        return _newTopic();
      case ReadingIntent.question:
        return null;
      case ReadingIntent.revision:
        // A clear correction to a closed choice can be handled immediately.
        // Send everything else, including corrections to the teacher, intact.
        if (!active || _focus == null || !_checking || _isQuestion(child)) {
          return null;
        }
        final String? finalChoice = RegExp(
          r'(?:(?:\bi mean|\bi meant)[, ]+|(?:我是说|我说的是)[,， ]*)([a-z]+|[一-龥])$',
        ).firstMatch(_plain(child))?[1];
        if (finalChoice == null ||
            _focus.check(finalChoice, choiceOnly: _step == _Step.choice) ==
                _Match.unknown) {
          return null;
        }
        return _guided(finalChoice, previous);
      case ReadingIntent.word:
        // Leave the learner on the same question, including a narrowed choice.
        final String? resume = active && _checking && _focus != null
            ? (_step == _Step.choice ? _focus.choice : _focus.question)
            : null;
        final String? detail = quickReadingTurn(
          passage,
          child,
          previous,
          resumeQuestion: resume,
          chineseTeacher: chineseTeacher,
        );
        if (detail == null || _recent.contains(detail)) return null;
        return resume != null ? _say(_step, detail) : detail;
      case ReadingIntent.answer:
        // "I'm not sure, but I think ..." still carries a substantive answer.
        if (asksForReadingHelp(child)) return null;
      case ReadingIntent.personal:
      case ReadingIntent.help:
        break;
    }
    if (_step == _Step.free) return null;
    final String? next = _guided(child, previous);
    if (next != null) return next;
    if (_focus != null && active && _checking) return null;
    if (_story && _focus == null && intent == ReadingIntent.help) {
      return null;
    }
    final String? quick = quickReadingTurn(
      passage,
      child,
      previous,
      chineseTeacher: chineseTeacher,
    );
    if (quick != null &&
        _recent.contains(quick) &&
        intent != ReadingIntent.help) {
      return null;
    }
    return quick;
  }

  bool get _checking =>
      _step == _Step.explore || _step == _Step.clue || _step == _Step.choice;

  String? _newTopic() {
    _gaveStarter = false;
    if (_focus != null && !_asked(_focus.followUp)) {
      return _say(
        _Step.extend,
        chineseTeacher
            ? '说说你自己吧。${_focus.followUp}'
            : 'Let’s talk about you. ${_focus.followUp}',
      );
    }
    if (_lines.length > 1) {
      final String line = _lines[1];
      final String prompt = chineseTeacher
          ? '读读这句。$line 你想到了什么？'
          : '“$line” What does that make you think of?';
      if (!_asked(prompt)) return _say(_Step.free, prompt);
    }
    final String invite = chineseTeacher
        ? '如果你是老师，想问我什么问题？'
        : 'If you were the teacher, what would you ask me?';
    if (!_asked(invite)) return _say(_Step.free, invite);
    // The tutor has the last few exchanges and can switch topics without
    // cycling through the same local questions again.
    return null;
  }

  String? _guided(String child, String previous) {
    final String answer = _plain(child);
    if (answer.isEmpty) return null;
    final bool help = asksForReadingHelp(child);
    final bool model = wantsModel(child);
    final String? first = _lines.firstOrNull;
    final _PageFocus? focus = _focus;
    if (first == null || requestedWord(child) != null) return null;
    // A new cloud question, a personal digression or a vocabulary explanation
    // must not be graded against the previous page question.
    if (previous != (_last ?? opening)) return null;
    if (_story &&
        focus == null &&
        (_step == _Step.explore || _step == _Step.clue)) {
      if (_step == _Step.explore && help && !model) {
        return _say(_Step.clue, _storyClue);
      }
      // An open prediction needs semantic assessment, not string matching.
      return null;
    }
    if (focus == null &&
        _step == _Step.explore &&
        help &&
        _echoPrompt(previous)) {
      return model
          ? _say(
              _Step.echo,
              chineseTeacher
                  ? '听我示范。$first 现在你来读。'
                  : 'Listen first. $first Now you try.',
            )
          : _say(_Step.clue, _starter(first));
    }
    if (focus != null &&
        (_step == _Step.explore ||
            _step == _Step.clue ||
            _step == _Step.choice)) {
      if (model) return _say(_Step.echo, focus.model);
      if (!help && _isQuestion(child)) return null;
      final _Match result = focus.check(
        answer,
        choiceOnly: _step == _Step.choice,
      );
      if (result == _Match.right || result == _Match.missingVerb) {
        final String correction = result == _Match.missingVerb
            ? chineseTeacher
                  ? '这里描述的是一个人或一样东西，形容词前要加 ${focus.verb}。跟我读。$first'
                  : 'Add “${focus.verb}”. $first'
            : focus.affirm(answer);
        return _say(_Step.extend, '$correction ${focus.followUp}');
      }
      if (help || result == _Match.wrong) {
        if (_step == _Step.choice || (_step == _Step.clue && !help)) {
          return _say(_Step.echo, focus.model);
        }
        if (_step == _Step.clue) return _say(_Step.choice, focus.choice);
        return _say(_Step.clue, focus.clue);
      }
      return null;
    }
    if (_step == _Step.echo || (_step == _Step.clue && focus == null)) {
      final List<String> words = _plain(first).split(' ');
      if (answer == _plain(first) && !_isQuestion(child)) {
        if (focus != null) {
          return _say(
            _Step.extend,
            chineseTeacher
                ? '这句读完整了。${focus.followUp}'
                : 'You got the sentence! ${focus.followUp}',
          );
        }
        return _say(
          _Step.extend,
          chineseTeacher
              ? '这句读完整了。你注意到了哪个词？'
              : 'You got the sentence! What did you notice in this part?',
        );
      }
      if (words.length > 3 &&
          answer == words.skip(3).join(' ') &&
          !_isQuestion(child)) {
        return _say(
          _Step.echo,
          chineseTeacher ? '接上了！轮到你读了。$first' : 'Yes! Your turn: $first',
        );
      }
      if (model || help) {
        if (!model &&
            _step == _Step.echo &&
            words.length > 3 &&
            previous != _starter(first)) {
          return _say(_Step.echo, _starter(first));
        }
        return _say(
          _Step.echo,
          chineseTeacher
              ? '听我示范。$first 现在你来读。'
              : 'Listen first. $first Now you try.',
        );
      }
      return null;
    }
    if (_step == _Step.extend && focus != null) {
      if (help || model) {
        final bool showExample = model || _gaveStarter;
        _gaveStarter = true;
        return _say(
          _Step.extend,
          showExample ? focus.personalModel : focus.starter,
        );
      }
      if (!_isQuestion(child)) {
        final String? reply = focus.personal(answer);
        if (reply != null) {
          _gaveStarter = false;
          return _say(
            reply.endsWith(chineseTeacher ? "里面装了什么？" : "What's inside it?")
                ? _Step.inside
                : _Step.detail,
            reply,
          );
        }
      }
    }
    if (_step == _Step.inside) {
      if (help || model) {
        final bool showExample = model || _gaveStarter;
        _gaveStarter = true;
        return _say(
          _Step.inside,
          showExample
              ? chineseTeacher
                    ? '试试这样说。I have two books inside. 你装了什么呢？'
                    : 'For example, “I have two books inside.” What about you?'
              : chineseTeacher
              ? '想想里面有哪样东西，试着用 I have 开头。'
              : 'Think of one thing inside. Start with “I have…”',
        );
      }
      final RegExpMatch? contents = RegExp(
        r"^(?:it has |there are |i have |i keep )?((?:(?:a|an|one|two|three|four|five|six|some|my|many|[0-9]+) )?(?:books?|pencils?|toys?|apples?|notebooks?|water bottles?))(?: inside| in it)?$",
      ).firstMatch(answer);
      final bool chineseContents =
          chineseTeacher &&
          RegExp(
            r'^(?:里面有|有|装了)?(?:一|两|三|几)?(?:本|支|个|瓶)?(?:书|铅笔|玩具|苹果|笔记本|水)$',
          ).hasMatch(answer);
      if (chineseContents || contents != null && !_isQuestion(child)) {
        return _say(
          _Step.detail,
          chineseTeacher
              ? '如果把这些都拿出来，会变重还是变轻呢？'
              : '${_cap(contents![1]!)}! If you take everything out, will it feel heavier or lighter?',
        );
      }
    }
    // A fluent echo is a chance to go beyond repetition.
    if (focus == null &&
        _step == _Step.explore &&
        answer == _plain(first) &&
        !_isQuestion(child)) {
      return _say(
        _Step.extend,
        chineseTeacher
            ? '这句读完整了。你注意到了哪个词？'
            : 'You got the sentence! What did you notice in this part?',
      );
    }
    return null;
  }

  /// For an explicit "换个问题", never pretend the cancelled turn succeeded.
  String? changeQuestion() {
    if (reviewPrompt != null) {
      return chineseTeacher
          ? '你会在什么时候用到这个说法？'
          : 'When might you use this expression?';
    }
    if (_definition) {
      return chineseTeacher
          ? '你想用哪个词造句？'
          : 'Which word would you like to use in a sentence?';
    }
    if (_lines.isEmpty) return null;
    final String line = _lines.first;
    final String cue = _starter(line);
    if (_asked(cue)) return _newTopic();
    return _say(
      _Step.echo,
      chineseTeacher ? cue : 'Let’s try a shorter part. $cue',
    );
  }

  String _starter(String line) {
    final List<String> words = line.split(' ');
    if (words.length < 4) {
      return chineseTeacher
          ? '听我示范。$line 现在你来读。'
          : 'Listen first. $line Now you try.';
    }
    final String first = words.take(3).join(' ');
    if (lastPage) {
      return chineseTeacher
          ? '先跟我读这几个词。$first'
          : 'Try just these words with me: “$first.”';
    }
    return chineseTeacher
        ? '我们分开读。$first… 后面怎么读？'
        : 'Start small. $first... What comes next?';
  }
}

String _plain(String raw) => raw
    .trim()
    .toLowerCase()
    .replaceAll('’', "'")
    .replaceAll(RegExp(r'\s+'), ' ')
    .replaceFirst(RegExp(r'[.!。！]+$'), '')
    .trim();

String _spokenQuestion(String raw) =>
    _plain(raw).replaceFirst(RegExp(r'[?？]+$'), '').trim();
bool _isQuestion(String raw) => raw.contains(RegExp(r'[?？]'));
String _cap(String text) => text[0].toUpperCase() + text.substring(1);

enum _Match { right, wrong, missingVerb, unknown }

/// Closed questions are used only when the page itself supplies the answer.
class _PageFocus {
  const _PageFocus({
    required this.chineseTeacher,
    required this.first,
    required this.question,
    required this.clue,
    required this.choice,
    required this.followUp,
    required this.starter,
    required this.answer,
    this.other = '',
    this.noun = '',
    this.verb = '',
    this.activities = const <String>[],
    this.place = '',
  });

  final bool chineseTeacher;
  final String first,
      question,
      clue,
      choice,
      followUp,
      starter,
      answer,
      other,
      noun,
      verb;
  final String place;
  final List<String> activities;
  String get personalModel {
    if (activities.isNotEmpty) {
      return chineseTeacher
          ? '试着这样说。I can draw by myself. 你能自己做什么呢？'
          : 'For example, “I can draw by myself.” What can you do?';
    }
    if (place.isNotEmpty) {
      return chineseTeacher
          ? '试着这样说。My book is on my desk. 你的书在哪儿？'
          : 'For example, “My book is on my desk.” Where is yours?';
    }
    if (answer == 'light' || answer == 'heavy') {
      return chineseTeacher
          ? '试着这样说。I can lift my bag. 你能提起什么？'
          : 'For example, “I can lift my bag.” What can you lift?';
    }
    final String example =
        const <String, String>{
          'big': 'An elephant',
          'small': 'An ant',
          'fast': 'A cheetah',
          'slow': 'A snail',
          'soft': 'A pillow',
          'hard': 'A rock',
          'long': 'A train',
          'short': 'A pencil',
          'hot': 'Hot soup',
          'cold': 'Ice',
        }[answer] ??
        'My friend';
    return chineseTeacher
        ? '试着这样说。$example is $answer. 你能再举个例子吗？'
        : 'For example, “$example is $answer.” Can you give another example?';
  }

  String get model => chineseTeacher
      ? '听我示范。$first 现在你来读。'
      : 'Listen first. $first Now you try.';

  static const Map<String, String> _opposites = <String, String>{
    'light': 'heavy',
    'heavy': 'light',
    'big': 'small',
    'small': 'big',
    'hot': 'cold',
    'cold': 'hot',
    'long': 'short',
    'short': 'long',
    'fast': 'slow',
    'slow': 'fast',
    'happy': 'sad',
    'sad': 'happy',
    'hungry': 'thirsty',
    'thirsty': 'hungry',
    'soft': 'hard',
    'hard': 'soft',
  };
  static const Map<String, String> _meanings = <String, String>{
    'light': '轻',
    'heavy': '重',
    'big': '大',
    'small': '小',
    'hot': '热',
    'cold': '冷',
    'fast': '快',
    'slow': '慢',
    'hungry': '饿',
    'thirsty': '渴',
    'happy': '开心',
    'sad': '难过',
    'long': '长',
    'short': '短',
    'soft': '软',
    'hard': '硬',
  };
  static const Map<String, String> _positions = <String, String>{
    'in': '里面',
    'on': '上面',
    'under': '下面',
    'beside': '旁边',
    'behind': '后面',
    'above': '上方',
  };
  static const Map<String, String> _activities = <String, String>{
    'read': 'What do you like to read?',
    'color': 'What do you like to color?',
    'draw': 'What do you like to draw?',
    'sing': 'What song do you like to sing?',
    'play': 'What do you like to play?',
    'build': 'What would you like to build?',
    'dress': 'What do you like to wear?',
    'think': 'What do you like to think about?',
    'listen': 'What do you like to listen to?',
    'write': 'What do you like to write?',
  };

  static _PageFocus? fromText(String passage, {required bool chineseTeacher}) {
    final List<String> lines = readingLines(passage);
    if (lines.isEmpty) return null;
    final String first = lines.first;
    final List<String> actions = <String>[
      for (final String line in lines)
        if (RegExp(r'^i ([a-z]+) (?:all )?by myself$').firstMatch(_plain(line))
            case final RegExpMatch match?)
          match[1]!,
    ];
    if (actions.isNotEmpty &&
        _activities.containsKey(actions.first) &&
        RegExp(r'^i [a-z]+ (?:all )?by myself$').hasMatch(_plain(first))) {
      final String action = actions.first;
      final String alternative = <String>[
        'sleep',
        'dance',
        'jump',
        'run',
      ].firstWhere((String a) => !actions.contains(a), orElse: () => 'whistle');
      return _PageFocus(
        chineseTeacher: chineseTeacher,
        first: first,
        answer: action,
        activities: actions,
        other: alternative,
        question: chineseTeacher
            ? '听原文。$first 书里的“我”能独立做什么？'
            : '$first What can I do without help?',
        clue: chineseTeacher
            ? 'by myself 表示自己做，不用别人帮忙。哪个词表示动作？'
            : '“By myself” means without help. $first Which word is the action?',
        choice: chineseTeacher
            ? '你听到的是 $alternative 还是 $action？'
            : 'Which word did you hear, $alternative or $action?',
        followUp: chineseTeacher ? '你能自己做什么呢？' : 'What can you do by yourself?',
        starter: chineseTeacher
            ? '用 I can 开头，说一件你能自己做的事。'
            : 'Try “I can…” and add one thing you do without help.',
      );
    }
    final RegExpMatch? location = RegExp(
      r'^(?:this|that|the) ([a-z]+) (is|was) (in|on|under|behind|beside|above) (the [a-z]+)$',
    ).firstMatch(_plain(first));
    if (location != null) {
      final String noun = location[1]!,
          verb = location[2]!,
          position = location[3]!,
          place = location[4]!;
      final String other = position == 'under' ? 'on' : 'under';
      return _PageFocus(
        chineseTeacher: chineseTeacher,
        first: first,
        noun: noun,
        verb: verb,
        answer: position,
        other: other,
        place: place,
        question: chineseTeacher ? '句子里的 $noun 在哪里？' : 'Where $verb the $noun?',
        clue: chineseTeacher
            ? '先找到“$place”，它前面哪个词表示位置？'
            : 'Find “$place”. Which word comes just before it?',
        choice: chineseTeacher
            ? '这里用的是 $position 还是 $other？'
            : 'Is the word “$position” or “$other”?',
        followUp: chineseTeacher
            ? '你平时把最喜欢的书放在哪儿？'
            : 'Where do you keep your favorite book?',
        starter: chineseTeacher
            ? '先说 My book is，再加上位置。'
            : 'Try “My book is…” and add a place.',
      );
    }
    final RegExpMatch? fact = RegExp(
      r'^(?:this|that|the) ([a-z]+) (is|was) ([a-z]+)$',
    ).firstMatch(_plain(first));
    if (fact == null) return null;
    final String noun = fact[1]!, verb = fact[2]!, answer = fact[3]!;
    final String? other = _opposites[answer];
    if (other == null) return null;
    final bool weight = answer == 'light' || answer == 'heavy';
    if (weight) {
      final String evidence = lines.length > 1 ? _plain(lines[1]) : '';
      if (answer == 'light' && evidence != 'i can lift it') return null;
      if (answer == 'heavy' &&
          evidence != 'i cannot lift it' &&
          evidence != "i can't lift it") {
        return null;
      }
    }
    final List<String> choices = <String>[answer, other]..sort();
    final String either = choices.join(chineseTeacher ? ' 还是 ' : ' or ');
    final String question = chineseTeacher
        ? '哪个词用来形容 $noun，是 $either？'
        : 'Which word describes the $noun, $either?';
    final String clue = weight
        ? chineseTeacher
              ? '再听下一句。${lines[1]} 哪个词更适合形容 $noun？'
              : 'Let’s check. ${lines[1]} Which word fits the $noun?'
        : chineseTeacher
        ? '看看 $verb 的后面，哪个词描述了 $noun？'
        : 'Look right after “$verb”. Which word tells you about the $noun?';
    return _PageFocus(
      chineseTeacher: chineseTeacher,
      first: first,
      question: question,
      clue: clue,
      choice: chineseTeacher
          ? '第一个字母是 ${answer[0]}，你选 $either？'
          : 'The word starts with “${answer[0]}”. Is it $either?',
      followUp: weight
          ? chineseTeacher
                ? '你能提起什么东西？'
                : 'What can you lift?'
          : chineseTeacher
          ? '你还知道什么也可以用 $answer 来形容？'
          : 'Can you think of something else that’s $answer?',
      starter: weight
          ? chineseTeacher
                ? '试着用 I can lift 开头，说说你身边的东西。'
                : 'Try “I can lift…” and name one thing near you.'
          : chineseTeacher
          ? '试着填一个词。My … $verb $answer.'
          : 'Try “My … $verb $answer.”',
      answer: answer,
      other: other,
      noun: noun,
      verb: verb,
    );
  }

  _Match check(String value, {required bool choiceOnly}) {
    if (place.isNotEmpty) {
      if (chineseTeacher) {
        final String position = value.replaceFirst(RegExp('^在'), '');
        if (position == _positions[answer]) return _Match.right;
        if (position == _positions[other]) return _Match.wrong;
      }
      final String detail = value.replaceFirst(
        RegExp("^(?:the $noun |it )$verb |^it's "),
        '',
      );
      if (detail == answer || detail == '$answer $place') return _Match.right;
      if (detail == other || detail == '$other $place') return _Match.wrong;
      return _Match.unknown;
    }
    if (activities.isNotEmpty) {
      final List<String> acceptable = choiceOnly
          ? <String>[answer]
          : activities;
      if (acceptable.any(
        (String a) =>
            value == a ||
            value == 'i $a' ||
            value == 'i can $a' ||
            value == 'i $a all by myself' ||
            value == 'i $a by myself' ||
            value == 'i can $a by myself' ||
            value == 'you can $a' ||
            value == 'you $a',
      )) {
        return _Match.right;
      }
      return value == other && !activities.contains(value)
          ? _Match.wrong
          : _Match.unknown;
    }
    final RegExp phrase = RegExp(
      "^(?:(?:the|this|that) $noun|it) ($verb )?(?:very |really )?([a-z]+)"
      r'$',
    );
    final RegExpMatch? match = phrase.firstMatch(
      value.replaceFirst("it's ", 'it is '),
    );
    final String word = match?[2] ?? value;
    if (word == other || word == _meanings[other]) return _Match.wrong;
    if (word == answer || word == _meanings[answer]) {
      return match != null && match[1] == null
          ? _Match.missingVerb
          : _Match.right;
    }
    return _Match.unknown;
  }

  String affirm(String value) {
    if (activities.isNotEmpty) {
      final String word = activities.firstWhere(
        (String a) => value.split(' ').contains(a),
      );
      return chineseTeacher ? '你找到了动作词 $word。' : '${_cap(word)}, yes!';
    }
    if (chineseTeacher) {
      final String? meaning = place.isEmpty
          ? _meanings[answer]
          : _positions[answer];
      return meaning == null
          ? '对，这里用的是 $answer。'
          : '这里的 $answer 意思是“$meaning”。';
    }
    return '${_cap(answer)}, yes! $first';
  }

  String? personal(String value) {
    if (activities.isNotEmpty) {
      final RegExpMatch? shared = RegExp(
        r'^i (?:can |like to |love to )?([a-z]+) with (my (?:brother|sister|friend|mom|dad|mother|father|family|cousin|grandma|grandpa))$',
      ).firstMatch(value);
      if (shared != null &&
          _activities.containsKey(shared[1]) &&
          shared[1] != 'dress' &&
          shared[1] != 'think') {
        if (chineseTeacher) return '你们一起做这件事时，最开心的是什么？';
        final String person = shared[2]!.replaceFirst('my ', 'your ');
        final String activity = _activities[shared[1]]!;
        return 'With $person! ${activity.replaceFirst('?', ' together?')}';
      }
      final RegExpMatch? match = RegExp(
        r'^(?:i (?:can )?)?(to )?([a-z]+)(?: (?:all )?by myself)?$',
      ).firstMatch(value);
      final String? action = match?[2];
      if (action == null || !_activities.containsKey(action)) return null;
      if (chineseTeacher) {
        if (value.startsWith('i can to ')) {
          return 'can 后面直接用动词原形，不加 to。试试说 I can $action.';
        }
        return '你会用 $action 描述自己的动作了。你是怎么学会的？';
      }
      final String recast = value.startsWith('i can to ')
          ? 'After “can”, say “$action”. '
          : '';
      return '${recast}You can $action by yourself! ${_activities[action]}';
    }
    if (place.isNotEmpty) {
      final String? where = RegExp(
        r"^(?:(?:my book|it) is |it's )?((?:on|in|under|beside|behind) (?:the|my|a) [a-z]+)$",
      ).firstMatch(value)?[1];
      if (where != null) {
        return chineseTeacher
            ? '你说清了书的位置。接下来最想读哪本书？'
            : '${_cap(where)}! Which book would you like to read next?';
      }
      return null;
    }
    if (answer != 'heavy' && answer != 'light') return null;
    final RegExpMatch? match = RegExp(
      r'^(?:i (?:can )?lift )?(?:(?:my|a|the) )?(bag|backpack|school ?bag|box|basket|book|pencil|toy|chair|ball)$',
    ).firstMatch(value);
    if (match == null) {
      if (chineseTeacher &&
          RegExp(r'^(?:我能提起|我能举起|我的)?(?:书包|背包|袋子|箱子|篮子)$').hasMatch(value)) {
        return '想想你刚才提到的东西，里面装了什么？';
      }
      return null;
    }
    final String item = match[1]!;
    if (RegExp(r'bag|backpack|box|basket').hasMatch(item)) {
      if (chineseTeacher) return '你说的是 $item。里面装了什么？';
      return "A $item! What's inside it?";
    }
    if (chineseTeacher) return '你能举起它。还有什么更难举起来呢？';
    return "You can lift a $item. What would be harder to lift?";
  }
}
