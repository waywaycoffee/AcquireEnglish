import 'companion_dialogue.dart';

const Map<String, String> _colors = <String, String>{
  'red': '红',
  'orange': '橙',
  'yellow': '黄',
  'green': '绿',
  'blue': '蓝',
  'purple': '紫',
  'violet': '紫罗兰',
  'pink': '粉',
  'black': '黑',
  'white': '白',
  'brown': '棕',
  'gray': '灰',
  'grey': '灰',
  'gold': '金',
  'golden': '金',
  'silver': '银',
  'tan': '棕褐',
  'teal': '蓝绿',
  'turquoise': '绿松石',
  'beige': '米',
  'maroon': '栗',
  'navy': '藏蓝',
};
const List<String> _numbers = <String>[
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
];

const Set<String> _places = <String>{
  'in',
  'on',
  'under',
  'near',
  'beside',
  'above',
  'behind',
  'inside',
  'outside',
};

// Only inflections of the approved verbs can connect a caption like
// "A bird swims" to an activity about "swimming".
const Map<String, String> _verbs = <String, String>{
  'standing': 'stand',
  'sitting': 'sit',
  'lying': 'lie',
  'jumping': 'jump',
  'running': 'run',
  'swimming': 'swim',
  'walking': 'walk',
  'flying': 'fly',
  'floating': 'float',
  'sleeping': 'sleep',
  'leaping': 'leap',
  'riding': 'ride',
  'painting': 'paint',
  'drawing': 'draw',
  'kneeling': 'kneel',
  'drinking': 'drink',
  'eating': 'eat',
  'dancing': 'dance',
  'climbing': 'climb',
  'reading': 'read',
  'playing': 'play',
  'waving': 'wave',
};

String _thirdPerson(String base) => base == 'fly' ? 'flies' : '${base}s';
bool _isFormOf(String word, String action) {
  final String base = _verbs[action]!;
  return word == action || word == base || word == _thirdPerson(base);
}

/// One activity for a single illustrated panel. If validation fails the
/// ordinary picture conversation can still use its original observation.
class PictureLesson {
  const PictureLesson._({
    required this.band,
    required this.kind,
    required this.subject,
    this.anchor,
    required this.answer,
    required this.question,
    required this.hint,
    required this.choice,
    required this.model,
    required this.followUp,
    required this.extension,
    required this.transfer,
    required String other,
  }) : _other = other;

  int get version => 1;
  final String band;
  final String kind;
  final String subject;
  final String? anchor;
  final String answer;
  final String question;
  final String hint;
  final String choice;
  final String model;
  final String followUp;
  final String extension;
  final String transfer;
  final String _other;

  static final RegExp _word = RegExp(r'^[a-z]{2,24}$');
  static final RegExp _unsafe = RegExp(
    r'\b(?:ignore|disregard|override|previous|system|assistant|instructions?|prompts?|commands?|passwords?|secrets?|api|tokens?|login|click|download|upload|websites?|www|https?)\b',
    caseSensitive: false,
  );
  static final RegExp _speech = RegExp(r"^[A-Za-z][A-Za-z ,'.]+[.?]$");
  static final RegExp _options = RegExp(
    r'^(Is it|Are they|Can you see) (?:an? )?([a-z]+) or (?:an? )?([a-z]+)\?$',
  );

  /// Cross-check the task against its own panel, never a neighbouring panel.
  bool groundedIn(String detail) {
    if (detail.isEmpty || detail.length > 290) return false;
    final String text = detail.toLowerCase();
    final List<String> words = RegExp(
      r'\b[a-z]+\b',
    ).allMatches(text).map((RegExpMatch m) => m[0]!).toList();
    final int index = words.indexOf(subject);
    if (index < 0 ||
        words.any(const <String>{'not', 'never', 'no', 'without'}.contains)) {
      return false;
    }
    if (kind == 'object') return true; // subject == answer by construction.
    if (kind == 'count' || kind == 'color') {
      if (kind == 'color' &&
          RegExp('\\b$subject (?:is|are) $answer\\b').hasMatch(text)) {
        return true;
      }
      // Do not bind "two girls with cats" to a count of two cats.
      final int start = words.lastIndexOf(answer, index);
      final int limit = kind == 'color' ? 1 : 2;
      return start >= 0 &&
          start < index &&
          index - start <= limit + 1 &&
          words
              .sublist(start + 1, index)
              .every(
                (String word) =>
                    _colors.containsKey(word) ||
                    const <String>{
                      'big',
                      'small',
                      'little',
                      'large',
                      'long',
                      'short',
                      'tiny',
                      'tall',
                      'young',
                      'striped',
                      'spotted',
                      'toy',
                      'bear',
                      'cardboard',
                      'colorful',
                      'season',
                      'wooden',
                      'plastic',
                      'round',
                      'lit',
                    }.contains(word),
              );
    }
    final List<String> after = words.sublist(index + 1);
    if (after.isEmpty) return false;
    if (kind == 'action') {
      if (after.first == 'with' || after.first == 'in') {
        return after.any((String word) => _isFormOf(word, answer));
      }
      final String? verb = after.first == 'is' || after.first == 'are'
          ? after.elementAtOrNull(1)
          : after.first;
      return verb != null && _isFormOf(verb, answer);
    }
    final int landmark = after.indexOf(anchor!);
    if (landmark <= 0) return false;
    // A later clause can reuse the preposition for a different object.
    final int prep = after.lastIndexOf(answer, landmark - 1);
    return prep >= 0 && landmark - prep <= 7;
  }

  static PictureLesson? parse(Object? raw) {
    if (raw is! Map<Object?, Object?> ||
        raw['version'] is! int ||
        raw['version'] != 1) {
      return null;
    }
    String field(String name) {
      final Object? value = raw[name];
      return value is String && value.length <= 140 && !_unsafe.hasMatch(value)
          ? value
          : '';
    }

    final String band = field('band');
    final String kind = field('kind');
    final String subject = field('subject');
    final String answer = field('answer');
    if (!const <String>{'starter', 'builder', 'explorer'}.contains(band) ||
        !_word.hasMatch(subject) ||
        !_word.hasMatch(answer)) {
      return null;
    }
    final String question = field('question');
    final String hint = field('hint');
    final String choice = field('choice');
    final String model = field('model');
    final String followUp = field('follow_up');
    final String extension = field('extension');
    final String transfer = field('transfer');
    for (final String line in <String>[question, choice, followUp, transfer]) {
      if (!_speech.hasMatch(line) || !line.endsWith('?')) return null;
    }
    for (final String line in <String>[hint, model, extension]) {
      if (!_speech.hasMatch(line) || !line.endsWith('.')) return null;
    }
    final String? anchor = kind == 'place' ? field('anchor') : null;
    if (anchor != null && (!_word.hasMatch(anchor) || anchor == subject)) {
      return null;
    }
    final String tail = anchor == null ? '' : ' the $anchor';
    final RegExp optionsPattern = kind == 'action' || kind == 'place'
        ? RegExp('^(Is|Are) the $subject ([a-z]+) or ([a-z]+)$tail\\?\$')
        : _options;
    final RegExpMatch? options = optionsPattern.firstMatch(choice);
    if (options == null || (options[2] != answer && options[3] != answer)) {
      return null;
    }
    final String other = options[2] == answer ? options[3]! : options[2]!;
    if (!_word.hasMatch(other) || other == answer) return null;
    final String verb = options[1] == 'Are' ? 'are' : 'is';
    final bool valid = switch (kind) {
      'action' =>
        _verbs.containsKey(answer) &&
            _verbs.containsKey(other) &&
            model == 'The $subject $verb $answer.',
      'place' =>
        _places.contains(answer) &&
            _places.contains(other) &&
            model == 'The $subject $verb $answer$tail.',
      'color' =>
        _colors.containsKey(answer) &&
            _colors.containsKey(other) &&
            _colors[answer] != _colors[other] &&
            (model == 'The $subject is $answer.' ||
                model == 'The $subject are $answer.'),
      'count' =>
        _numbers.contains(answer) &&
            _numbers.contains(other) &&
            model == 'I see $answer $subject.',
      'object' =>
        subject == answer &&
            <String>{
              'I see a $answer.',
              'I see an $answer.',
              'I see $answer.',
            }.contains(model),
      _ => false,
    };
    if (!valid || ((kind == 'count') != (options[1] == 'Can you see'))) {
      return null;
    }
    return PictureLesson._(
      band: band,
      kind: kind,
      subject: subject,
      answer: answer,
      anchor: anchor,
      question: question,
      hint: hint,
      choice: choice,
      model: model,
      followUp: followUp,
      extension: extension,
      transfer: transfer,
      other: other,
    );
  }
}

// Chinese delivery uses the same checked panel, answer and option order.
// Unknown labels stay as target words, never infer another picture fact.
const Map<String, String> _labels = <String, String>{
  'standing': '站着',
  'sitting': '坐着',
  'lying': '躺着',
  'jumping': '跳跃',
  'running': '跑步',
  'swimming': '游泳',
  'walking': '走路',
  'flying': '飞',
  'floating': '漂浮',
  'sleeping': '睡觉',
  'leaping': '跳起',
  'riding': '骑行',
  'painting': '涂色',
  'drawing': '画画',
  'kneeling': '跪着',
  'drinking': '喝东西',
  'eating': '吃东西',
  'dancing': '跳舞',
  'climbing': '攀爬',
  'reading': '看书',
  'playing': '玩耍',
  'waving': '挥手',
  'in': '里面',
  'inside': '里面',
  'outside': '外面',
  'on': '上面',
  'under': '下面',
  'near': '附近',
  'beside': '旁边',
  'above': '上方',
  'behind': '后面',
  'boy': '男孩',
  'girl': '女孩',
  'baby': '宝宝',
  'child': '孩子',
  'children': '孩子们',
  'teacher': '老师',
  'clown': '小丑',
  'person': '人',
  'woman': '女士',
  'man': '男士',
  'cat': '猫',
  'dog': '狗',
  'bird': '小鸟',
  'fish': '鱼',
  'rabbit': '兔子',
  'bear': '熊',
  'duck': '鸭子',
  'frog': '青蛙',
  'raccoon': '浣熊',
  'cow': '奶牛',
  'horse': '马',
  'monkey': '猴子',
  'pig': '猪',
  'mouse': '老鼠',
  'lion': '狮子',
  'tree': '树',
  'flower': '花',
  'chair': '椅子',
  'table': '桌子',
  'box': '盒子',
  'water': '水',
  'grass': '草地',
  'bed': '床',
  'house': '房子',
  'car': '汽车',
  'pencil': '铅笔',
  'crayon': '蜡笔',
  'pen': '钢笔',
  'book': '书',
  'ruler': '尺子',
  'apple': '苹果',
  'pear': '梨',
  'banana': '香蕉',
  'lemon': '柠檬',
  'shoes': '鞋子',
  'socks': '袜子',
  'hat': '帽子',
  'shirt': '衬衫',
  'ball': '球',
};

String _label(String word) {
  final String? color = _colors[word];
  if (color != null) return '$color色';
  final int count = _numbers.indexOf(word);
  if (count >= 0) return '一二三四五六七八九十'[count];
  return _labels[word] ??
      (word.endsWith('s')
          ? _labels[word.substring(0, word.length - 1)]
          : null) ??
      '“$word”';
}

extension _ChinesePicture on PictureLesson {
  String get _question => switch (kind) {
    'action' => '${_label(subject)}在做什么？',
    'place' => '${_label(subject)}在${_label(anchor!)}的什么位置？',
    'count' => '找找图里的${_label(subject)}，一共有多少？',
    'color' => '${_label(subject)}是什么颜色的？',
    _ => _objectQuestion,
  };

  String get _objectQuestion {
    final RegExpMatch? actor = RegExp(
      r'^What (?:is|are) the ([a-z]+) (.+)\?$',
    ).firstMatch(question);
    if (actor != null) {
      final String? action = switch (actor[2]) {
        'eating' => '在吃',
        'drawing' => '在画',
        'drawing with' => '用什么画画',
        'holding' || 'carrying' => '拿着',
        'wearing' => '穿戴着',
        'pointing at' || 'pointing to' => '指着',
        'riding' => '骑着',
        _ => null,
      };
      if (action != null) {
        final String who = _label(actor[1]!);
        return actor[2] == 'drawing with' ? '$who$action？' : '$who$action什么？';
      }
    }
    if (question == 'What covers the table?') return '桌子上盖着什么？';
    if (question == "What is on the child's head?") return '孩子头上有什么？';
    if (question == "What is on the child's lap?") return '孩子腿上放着什么？';
    if (question == "What is on the child's chest?") return '孩子胸前有什么？';
    return switch (hint) {
      'Look for a fruit.' => '你看到了什么水果？',
      'Look for an animal.' => '你看到了什么动物？',
      'Look for a vehicle.' => '你看到了什么交通工具？',
      'Look for a toy.' => '你看到了什么玩具？',
      'Look for a plant.' => '你看到了什么植物？',
      'Look for a piece of clothing.' => '你看到了什么衣服？',
      'Look for a school supply.' => '你看到了什么学习用品？',
      'Look for a kitchen item.' => '你看到了什么厨房用品？',
      'Look for a household item.' => '你看到了什么家居用品？',
      _ => '看看图里，$_choice',
    };
  }

  String get _hint => switch (kind) {
    'action' => '先看看动作，再说说${_label(subject)}在做什么。',
    'place' => '先找到${_label(anchor!)}，再找${_label(subject)}，它们的位置有什么关系？',
    'count' => '用手指一个一个点着数，数到几了？',
    'color' => '先找到${_label(subject)}，仔细看它的颜色。',
    _ => '看看形状和用途，想一想它叫什么。',
  };

  bool get _correctFirst => choice.split(' or ').first.endsWith(' $answer');
  String get _choice {
    final String first = _label(_correctFirst ? answer : _other);
    final String second = _label(_correctFirst ? _other : answer);
    return '是$first，还是$second？';
  }

  String get _explanation => switch (kind) {
    'action' => '这里的“$answer”表示正在做的动作，也就是${_label(answer)}。',
    'place' => '“$answer”表示位置，这里说的是在${_label(anchor!)}${_label(answer)}。',
    'count' => '“$answer”就是“${_label(answer)}”，数量要放在东西的名称前面。',
    'color' => '“$answer”就是${_label(answer)}，这里说的是${_label(subject)}的颜色。',
    _ when model.startsWith('I see an ') => '“$answer”以元音音素开头，表示一个时前面用“an”。',
    _ when model.startsWith('I see a ') => '“$answer”在这里表示一个，前面要加“a”。',
    _ => '先说“我看见”，再说看见了什么。',
  };

  String get _transfer => switch (kind) {
    'color' => '生活里还有什么是${_label(answer)}的？',
    'count' => '你想数一数身边的什么东西？',
    'place' => '你身边有什么东西也在这个位置？',
    'action' => '你在哪里见过这个动作？',
    _ => '你还在哪里见过${_label(answer)}？',
  };

  // Only accept the two named concepts, not other activities or objects.
  String _canonical(String spoken) {
    if (kind == 'color' || kind == 'count') return spoken;
    String token = spoken.trim().replaceFirst(RegExp(r'[。！.!]+$'), '');
    if (kind == 'object') {
      token = token.replaceFirst(RegExp('^是?一[个只条张把颗本双顶件辆支]'), '');
    }
    for (final String word in <String>[answer, _other]) {
      final String label = _label(word);
      if (token == label ||
          token == '是$label' ||
          kind == 'action' && (token == '在$label' || token == '正在$label') ||
          kind == 'place' &&
              (token == '在$label' || token == '在${_label(anchor!)}$label')) {
        return word;
      }
    }
    return spoken;
  }
}

enum _Step { find, expand, echo, done }

/// A side activity independent of the book's checkpoint and quiz score.
/// Null means an open turn. The caller hands this activity back to the tutor.
class PictureLessonTurn {
  PictureLessonTurn(
    this.plan, {
    required this.side,
    this.chineseTeacher = false,
  });

  final bool chineseTeacher;

  final PictureLesson plan;
  final String side;
  String get opening => chineseTeacher
      ? switch (side) {
          'left' => '看看左边，${plan._question}',
          'right' => '看看右边，${plan._question}',
          _ => plan._question,
        }
      : switch (side) {
          'left' => 'Look on the left. ${plan.question}',
          'right' => 'Look on the right. ${plan.question}',
          _ => plan.question,
        };
  late String _prompt = opening;
  String get prompt => _prompt;
  _Step _step = _Step.find;
  int _support = 0;
  bool _missed = false;
  bool _solved = false;
  bool get finished => _step == _Step.done;
  bool get assisted => _support > 0;
  bool get solved => _solved;
  bool get missed => _missed;

  String? nudge() {
    if (_step != _Step.find || assisted) return null;
    return _help();
  }

  String _help({bool model = false, bool recast = false}) {
    if (_step == _Step.echo) return prompt;
    if (_step == _Step.find && !model) {
      if (++_support == 1) {
        return _prompt = chineseTeacher
            ? plan._hint
            : '${plan.hint} ${plan.question}';
      }
      if (_support == 2) {
        return _prompt = chineseTeacher ? plan._choice : plan.choice;
      }
    }
    _support = 3;
    _step = _Step.echo;
    if (chineseTeacher) {
      final String lead = recast ? '意思说对了，听听完整的说法。' : '';
      return _prompt = '$lead${plan._explanation}跟我读。 ${plan.model}';
    }
    return _prompt = recast
        ? 'You spotted it! Try “${plan.model}”'
        : 'Say it with me. ${plan.model}';
  }

  String? respond(String spoken, {required bool returnToBook}) {
    if (finished || spoken.trim().isEmpty || spoken.length > 200) return null;
    if (wantsRepeat(spoken)) return prompt;
    final ReadingIntent intent = readingIntent(spoken);
    if (intent == ReadingIntent.change) {
      if (chineseTeacher) {
        return _finish(returnToBook ? '我们接着读。' : '那我们换个话题，你想聊什么？');
      }
      return _finish(
        returnToBook
            ? "Let's keep reading."
            : 'What would you like to talk about instead?',
      );
    }
    if (wantsModel(spoken)) return _help(model: true);
    if (intent == ReadingIntent.help ||
        RegExp(
          r'^(?:no idea|too hard|not sure|有点难|太难了?|提示一下|提示|帮帮我)[.!?。！？]*$',
          caseSensitive: false,
        ).hasMatch(spoken.trim())) {
      return _step == _Step.echo
          ? _finish(chineseTeacher ? '先听一遍完整的说法。 ${plan.model}' : plan.model)
          : _help();
    }
    if (intent != ReadingIntent.answer && intent != ReadingIntent.revision) {
      return null;
    }
    // Keep a correction only when both parts belong to this exact exercise.
    // A correction of a teacher's misunderstanding is a conversation.
    String attempt = spoken;
    if (intent == ReadingIntent.revision) {
      final RegExpMatch? correction = RegExp(
        r'^(.*?)[, .…]+(?:no[, ]+)?i meant?[, ]+(.+)$',
        caseSensitive: false,
      ).firstMatch(spoken.trim());
      if (correction == null || _match(plan, correction[1]!) == null) {
        return null;
      }
      attempt = correction[2]!;
    }
    // "The second one" only has a referent after the either/or hint.
    // Never interpret a number in a counting answer as an option index.
    if (_step == _Step.find &&
        (_support == 2 || (chineseTeacher && prompt.endsWith(plan._choice)))) {
      final String option = attempt.trim().toLowerCase().replaceFirst(
        RegExp(r'[.!。！]+$'),
        '',
      );
      final bool? first = switch (option) {
        'first' ||
        'the first' ||
        'first one' ||
        'the first one' ||
        '第一个' => true,
        'second' ||
        'the second' ||
        'second one' ||
        'the second one' ||
        '第二个' => false,
        _ => null,
      };
      if (first != null) {
        attempt = first == plan._correctFirst ? plan.answer : plan._other;
      }
    }
    final _Answer? answer = _match(
      plan,
      chineseTeacher ? plan._canonical(attempt) : attempt,
    );
    if (answer == null) return null;
    if (_step == _Step.echo) {
      if (answer != _Answer.sentence) {
        return _finish(
          chineseTeacher ? '先听一遍完整的说法。 ${plan.model}' : plan.model,
        );
      }
    } else if (answer == _Answer.wrong) {
      _missed = true;
      return _help();
    } else {
      _solved = true;
      if (answer == _Answer.recast) return _help(model: true, recast: true);
      if (answer == _Answer.short) {
        if (_step == _Step.expand) return _help(model: true);
        _step = _Step.expand;
        if (chineseTeacher) {
          return _prompt = '答对了！${plan._explanation}跟我读。 ${plan.model}';
        }
        final String detail = switch (plan.kind) {
          'object' => plan.model.substring('I see '.length),
          'place' => '${plan.answer} the ${plan.anchor}.',
          _ => '${plan.answer}.',
        };
        final String feedback = _missed ? 'Right' : 'Yes';
        return _prompt = '$feedback, $detail ${plan.followUp}';
      }
    }
    if (chineseTeacher) {
      final String line = _step == _Step.find
          ? '答对了！${plan._explanation}'
          : '这次说完整了！';
      return _finish(returnToBook ? line : '$line${plan._transfer}');
    }
    return _finish(
      returnToBook ? plan.extension : '${plan.extension} ${plan.transfer}',
    );
  }

  String _finish(String line) {
    _step = _Step.done;
    return _prompt = line;
  }
}

enum _Answer { wrong, short, recast, sentence }

/// Only recognise a closed grammar tied to the requested subject. A colour
/// mentioned in a different sentence is not evidence of an incorrect answer.
_Answer? _match(PictureLesson p, String spoken) {
  final String line = spoken
      .trim()
      .toLowerCase()
      .replaceAll('’', "'")
      .replaceFirst(RegExp(r'[.!。！]+$'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceFirst(RegExp('^(?:um+|uh+|well)[, ]+'), '')
      .replaceFirst(RegExp('^(?:i think|maybe)[, ]+'), '');
  if (p.kind == 'action' || p.kind == 'place') return _movement(p, line);
  final String? word = switch (p.kind) {
    'color' => _color(p.subject, line),
    'count' => _count(p.subject, line),
    _ => _object(p, line),
  };
  if (word == null) {
    if (p.kind == 'color' &&
        RegExp('^(?:it|they|the ${p.subject}) ${p.answer}\$').hasMatch(line)) {
      return _Answer.recast;
    }
    return null;
  }
  final bool sentence = RegExp(
    "^(?:i (?:can )?see |(?:it|that|this)(?: is|'s) |(?:they|these|those)(?: are|'re) |there (?:is|are) |(?:the |a |an )?[a-z]+ (?:is|are) )",
  ).hasMatch(line);
  final bool right = p.kind == 'color'
      ? _colors[word] == _colors[p.answer]
      : word == p.answer;
  if (!right) return _Answer.wrong;
  if (!sentence) return _Answer.short;

  // The fact can be right even when a child omits an article or mixes up
  // is/are. Offer the model without counting a failed comprehension task.
  final bool plural = p.choice.startsWith('Are they ');
  final bool singularForm = RegExp("(?: is|'s) ").hasMatch(line);
  final bool pluralForm = RegExp("(?: are|'re) ").hasMatch(line);
  if (p.kind == 'count') {
    if ((singularForm && word != 'one') || (pluralForm && word == 'one')) {
      return _Answer.recast;
    }
  } else if ((singularForm && plural) || (pluralForm && !plural)) {
    return _Answer.recast;
  }
  if (p.kind == 'object' &&
      !plural &&
      !line.endsWith(p.model.substring('I see '.length, p.model.length - 1)) &&
      !line.endsWith('the $word')) {
    return _Answer.recast;
  }
  return _Answer.sentence;
}

/// Accept a short preposition or action on its own, and clauses about the
/// named subject. A different actor or landmark belongs in open conversation.
_Answer? _movement(PictureLesson p, String line) {
  final bool action = p.kind == 'action';
  final String who = '(?:it|he|she|they|(?:the |an? )?${p.subject})';
  final String where = action ? '' : '(?: (?:the |an? )?(${p.anchor}))?';
  final RegExpMatch? match = RegExp(
    "^($who( is| are|'s|'re)? )?([a-z]+)$where\$",
  ).firstMatch(line);
  if (match == null) return null;
  final String word = match[3]!;
  final bool right = action ? _isFormOf(word, p.answer) : word == p.answer;
  if (!right) {
    if (action ? _isFormOf(word, p._other) : word == p._other) {
      return _Answer.wrong;
    }
    return null;
  }
  if (match[1] == null || !action && match[4] == null) return _Answer.short;
  final bool plural = p.model.startsWith('The ${p.subject} are ');
  if ((line.startsWith('they ') || line.startsWith("they're ")) != plural &&
      RegExp("^(?:they|he|she|it)(?: |')").hasMatch(line)) {
    return _Answer.recast;
  }
  if (!action && line.endsWith(' $word ${p.anchor}')) return _Answer.recast;
  final String? verb = match[2];
  if (verb == null) {
    if (action) {
      final String base = _verbs[p.answer]!;
      if (word == (plural ? base : _thirdPerson(base))) return _Answer.sentence;
    }
    return _Answer.recast;
  }
  final bool are = verb == ' are' || verb == "'re";
  if (are != plural || action && word != p.answer) return _Answer.recast;
  return _Answer.sentence;
}

String? _color(String subject, String line) {
  final String chinese = line
      .replaceFirst(RegExp('^(?:它是|是)'), '')
      .replaceFirst(RegExp(r'色?的?$'), '');
  if (_colors.containsValue(chinese)) {
    return _colors.entries
        .firstWhere((MapEntry<String, String> e) => e.value == chinese)
        .key;
  }
  final String? word =
      RegExp(
        "^(?:(?:it|that|this)(?: is|'s) |(?:they|these|those)(?: are|'re) |(?:the |an? )?$subject (?:is|are) )?([a-z]+)\$",
      ).firstMatch(line)?[1] ??
      RegExp(
        "^(?:i (?:can )?see |it(?: is|'s) |they(?: are|'re) )?(?:the |an? )?([a-z]+) $subject\$",
      ).firstMatch(line)?[1];
  return _colors.containsKey(word) ? word : null;
}

String? _count(String subject, String line) {
  final RegExpMatch? chinese = RegExp(
    r'^(?:有|一共|一共有)?([一二两三四五六七八九十])(?:个|只|条|本|张|把|头|颗|支)?$',
  ).firstMatch(line);
  if (chinese != null) {
    final String number = chinese[1]!.replaceAll('两', '二');
    return _numbers['一二三四五六七八九十'.indexOf(number)];
  }
  final String? word = RegExp(
    '^(?:i (?:can )?see |there (?:is|are) )?([a-z]+|[1-9]|10)(?: $subject)?\$',
  ).firstMatch(line)?[1];
  if (word == null) return null;
  final int? number = int.tryParse(word);
  if (number != null) return _numbers[number - 1];
  return _numbers.contains(word) ? word : null;
}

String? _object(PictureLesson p, String line) {
  final String? word = RegExp(
    r"^(?:i (?:can )?see |(?:it|that|this)(?: is|'s) |(?:they|these|those)(?: are|'re) )?(?:the |an? )?([a-z]+)$",
  ).firstMatch(line)?[1];
  return word == p.answer || word == p._other ? word : null;
}
