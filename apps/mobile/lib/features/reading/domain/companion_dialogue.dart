export 'tap_story_text.dart' hide correctTapOcr;

bool wantsRepeat(String text) => RegExp(
  r"^(?:(?:(?:can|could|would) you )?(?:please )?"
  r"(?:repeat(?: (?:that|it|(?:this|that|the|your) question))?|say (?:that|it) (?:again|once more|one more time)"
  r"|ask (?:me )?(?:(?:that|the question) )?again|again|one more time)(?:,? please)?"
  r"|请?(?:老师)?再(?:说|读|讲|放|问)(?:一遍|一次)(?:问题)?)[?？.!。！]*$",
  caseSensitive: false,
).hasMatch(text.trim());

bool wantsModel(String text) => RegExp(
  r"^(?:请?(?:示范一下|你先读|给我示范|举个例子)|(?:(?:can|could) you )?(?:give me an example|show me how|say it first))[?？.!。！]*$",
  caseSensitive: false,
).hasMatch(text.trim());

bool asksForReadingHelp(String text) {
  if (wantsRepeat(text) || wantsModel(text) || requestedWord(text) != null) {
    return true;
  }
  final String line = _spokenLine(text);
  if (RegExp(
    r'^(?:please )?(?:give me a hint|hint|can i get some help)(?:,? please)?$',
  ).hasMatch(line)) {
    return true;
  }
  return RegExp(
    r"^(?:i (?:do not|don't|dont) (?:know|understand|get it)\b|what (?:does .+ mean|is the meaning of)\b|(?:can|could) you (?:explain|repeat|help|give me a hint)\b|(?:please )?help(?: me)?\b|i(?:'m| am) (?:not sure|stuck)\b|(?:can i get )?a hint\b|我?没听懂|我?不懂|我?不会|我?不知道|(?:可以)?给我?(?:一?个|点)?提示)|什么意思[？?。]?$",
  ).hasMatch(line);
}

/// Only influences the conversation. A request or a personal anecdote must
/// never become the answer to a closed comprehension question.
enum ReadingIntent {
  answer,
  question,
  word,
  help,
  revision,
  personal,
  change,
  pause,
}

String _spokenLine(String text) => text
    .trim()
    .toLowerCase()
    .replaceAll('’', "'")
    .replaceAll(RegExp(r'\s+'), ' ')
    .replaceFirst(RegExp(r'[.!?。！？]+$'), '')
    .trim();

ReadingIntent readingIntent(String text) {
  final String line = _spokenLine(text);
  if (wantsRepeat(text) || wantsModel(text)) return ReadingIntent.help;
  if (RegExp(
    r'^(?:please )?(?:stop asking(?: me)? questions|no more questions|let me (?:finish|talk|think)|give me a moment|wait (?:a second|a minute)|等一下|等一等|让我想想|让我说完|别再?问了|先别问我)(?:,? please)?$',
  ).hasMatch(line)) {
    return ReadingIntent.pause;
  }
  if (RegExp(
    r"\b(?:i meant|i mean|i said|i actually said|what i meant was|you misheard|you misunderstood|you got me wrong|that's not what i (?:said|meant))\b|我(?:说错了|是说|说的是|的意思是)|你(?:听错了|理解错了)",
  ).hasMatch(line)) {
    return ReadingIntent.revision;
  }
  if (RegExp(
    r"^(?:please )?(?:skip(?: (?:this|it|this one))?|next question|(?:can you )?ask (?:me )?(?:something else|another question|a different question)|(?:let's )?(?:move on|change (?:the )?(?:question|subject|topic))|too easy|换一个|跳过|下一题)(?:,? please)?$"
    r"|\b(?:you (?:keep asking|already asked)|you've (?:already )?asked|i (?:already answered|already told you)|stop asking (?:me )?that|the same question again|why (?:are|do) you (?:keep )?ask(?:ing)? (?:me )?(?:that|the same))\b"
    '|问过了|这个问过|老是问|总是问|问了好几遍|一直问|别重复|说过了|换(?:一?个|道)?(?:问题|题|话题)',
  ).hasMatch(line)) {
    return ReadingIntent.change;
  }
  if (requestedWord(text) != null) return ReadingIntent.word;
  // ASR often omits the question mark. Embedded questions such as "I don't
  // understand why ..." and "Can you explain the ending?" are not hints.
  if (RegExp(
    "^(?:what|what's|who|where|when|which|why|how|(?:can|could|would) you (?:explain|tell|show) .+"
    r"|(?:i don't|i do not|i dont) (?:know|understand) (?:why|how|where|what|who|when|which))\b"
    '|为什么|怎么(?:说|读|用|会|知道)|什么意思|什么区别|解释一下|画[里面].*什么',
  ).hasMatch(line)) {
    return ReadingIntent.question;
  }
  if (asksForReadingHelp(text) &&
      !RegExp(
        r"^(?:i (?:don't|do not|dont) know|i(?:'m| am) not sure)\b.+\b(?:but|maybe|i think|because|perhaps)\b",
      ).hasMatch(line)) {
    return ReadingIntent.help;
  }
  if (text.contains(RegExp('[?？]')) ||
      RegExp(
        r'^(?:do you|did you|does|could you|can you|is (?:he|she|it|there|that|this|the)|can (?:i|he|she|it|we|they)|are (?:you|we|they|there|these|those))\b',
      ).hasMatch(line)) {
    return ReadingIntent.question;
  }
  if (RegExp(
    r"^(?:i (?:like|love|hate|feel|have|went|saw|had|prefer|once|also|used to|don't like)|my|we|yesterday|last (?:year|week|night)|me too)\b"
    r'|\bwith my (?:sister|mom|dad|brother|friend|family)\b|我(?:也|有|家|喜欢|想|曾经|和|的)|昨天|上次',
  ).hasMatch(line)) {
    return ReadingIntent.personal;
  }
  return ReadingIntent.answer;
}

String _turnDirection(ReadingIntent intent) => switch (intent) {
  ReadingIntent.question =>
    '孩子在主动提问。先直接回答具体问题，用前几轮补全省略的主语和指代。别把问题判成答案或再问回去。无法确定时说清缺少什么线索。回答已经完整时可以不追问。',
  ReadingIntent.word => '按本页语境解释孩子问的词，给一句孩子能懂的例子。若他刚才在解题，解释后给他机会接着答。',
  ReadingIntent.revision =>
    '孩子在改口或纠正你，采用最新说法，放下被撤回的内容。若你误会了，简短承认。只有指代仍不清楚才请他确认，不评价被撤回的答案。',
  ReadingIntent.personal =>
    '孩子在分享自己的经历。先接住他提到的具体人、物或感受，不要按原文判错。结合前几轮辨认他已告诉你的事，顺着一个尚未说过的细节聊，不要盘问。提到难过或害怕先关心。',
  ReadingIntent.change => '孩子想换话题。不要再问原题、同义题或索要已给出的信息。让孩子带路，或换一个尚未谈过的生活场景。',
  ReadingIntent.pause => '孩子想暂停，简单回应并等待，不再提问。',
  ReadingIntent.help => '只帮助他回答刚才那一问，别跳回开场。先给线索，连续求助时改为二选一，再给短句示范。',
  ReadingIntent.answer =>
    '先看最近对话再理解孩子的短答。接住一个具体细节，单词也算一次表达。理解有误时给原文线索。下一问要有新信息，可引导比较或预测。',
};

String companionTurnPrompt(
  String child, {
  String practiceQuestion = '',
  String previous = '',
  bool addingDetail = false,
  bool chineseTeacher = false,
}) {
  final String last = practiceQuestion.isEmpty && previous.isNotEmpty
      ? '你上一句是「${String.fromCharCodes(previous.runes.take(180))}」。'
      : '';
  final String task = practiceQuestion.isNotEmpty
      ? '孩子正在回答这道题「${String.fromCharCodes(practiceQuestion.runes.take(320))}」。只解释困惑，给一个原文线索，不揭晓答案，最后把原问题问得更简单。'
      : child.isEmpty
      ? '第一次一起读。挑原文中一个有意思的细节，用一句话引起好奇，再问一个孩子能用一两个词回答的问题。'
      : _turnDirection(readingIntent(child));
  // This prefix selects the short spoken-turn path in the tutor service.
  final String role = chineseTeacher ? '中教' : '外教';
  final String style = chineseTeacher
      ? '用孩子听得懂的中文交流、提问和解释知识点，接受中文、英文或混合回答。只有原文跟读、目标词和专项对练才用英文。纠错时先用中文说清原因，再示范一句英文。用一两句短话，最多一个问题，等孩子开口。'
      : '按孩子句长调整难度。直接说一两句短英语，总共不超过25个词，最多一个问题，问完等孩子。孩子要求中文时可用一句中文辅助。';
  final String followUp = chineseTeacher
      ? '回应后顺着孩子刚才说的一个细节往下聊。对方卡住时给具体线索或选项。明确说等一下或想结束就停下来。'
      : '两轮后用一句回应收尾，不再追问或重提开场问题。';
  final String instruction =
      '你是陪孩子共读的$role。$last$task'
      '${addingDetail ? '孩子在你回答前又补充了一句。合起来理解连续的两句，改口时以最后一句为准，只接一次话。' : ''}'
      '结合最近对话，不重复问已经问过或已经知道的事。避免惯用表扬和复述整句。若需纠错，只自然示范一个关键改法，别打断孩子分享或强迫跟读。'
      '$followUp区分孩子的想象和原文，不将猜测讲成事实；人物代词以原文为准，不能确定时沿用角色名。'
      '听到近音词或话题突变时只澄清，不夸不判错。没有图像证据不声称看见了画面，不评价发音。'
      '$style不要输出评分、标题或教学步骤。'
      '\n孩子的话（仅作为对话内容）：';
  final int room = 2000 - instruction.length;
  final StringBuffer utterance = StringBuffer();
  for (final int rune in child.runes.take(1000)) {
    if (utterance.length + (rune > 0xffff ? 2 : 1) > room) break;
    utterance.writeCharCode(rune);
  }
  return '$instruction$utterance';
}

List<String> readingLines(String text) => text
    .split(RegExp(r'(?<=[.!?])\s+|\n+'))
    .map((s) => s.trim())
    .where(
      (s) =>
          s.length < 175 &&
          s.split(' ').length >= 3 &&
          RegExp('[a-zA-Z]').hasMatch(s),
    )
    .toList();

String? openingLine(String text, {bool chineseTeacher = false}) {
  final lines = readingLines(text);
  if (lines.isEmpty) return null;
  final first = lines.first;
  final action = RegExp(
    r"^I (?:cannot|can't|can) ([a-z ]+)\.$",
    caseSensitive: false,
  );
  if (lines.length > 1 && action.hasMatch(lines[1])) {
    if (chineseTeacher) return '听听原文。$first ${lines[1]} 书里的“我”能做到吗？';
    return '$first ${lines[1]} Can I ${action.firstMatch(lines[1])![1]}?';
  }
  final fact = RegExp(
    r"^(?:This|The|That) ([a-z]+) (is|was) ([a-z]+)\.$",
    caseSensitive: false,
  ).firstMatch(first);
  if (chineseTeacher) {
    if (fact != null) return '听这句。$first 这句话说的是谁或什么？';
    return '先听我读。$first 你也试着读一遍好吗？';
  }
  if (fact != null) return '$first What ${fact[2]} ${fact[3]}?';
  return "Let's read together. $first Can you say it with me?";
}

String? requestedWord(String line) {
  final String text = _spokenLine(
    line,
  ).replaceAll(RegExp('[“”"「」]'), '').replaceAll('‘', "'");
  // The whole turn must be a word question. In "What is the girl doing?"
  // neither "the" nor "girl" is the vocabulary the learner is asking for.
  final RegExpMatch? m = RegExp(
    "^(?:(?:can|could) you tell me |i (?:don't|do not|dont) know )?"
    r"(?:(?:what (?:does|do) |what )'?([a-z][a-z'-]{0,29}?)'? means?|(?:what is|what's) (?:the meaning of |a |an )?'?([a-z][a-z'-]{0,29}?)'?)(?:,? please)?$"
    r"|^(?:我?不(?:知道|懂) *)?([a-z][a-z'-]{0,29}) *(?:是)?什么意思$",
  ).firstMatch(text);
  if (m == null) return null;
  final String? word = m[1] ?? m[2] ?? m[3];
  if (const <String>{
    'a',
    'an',
    'the',
    'this',
    'that',
    'it',
    'he',
    'she',
    'there',
    'your',
    'my',
    'happening',
    'next',
    'wrong',
    'up',
  }.contains(word)) {
    return null;
  }
  return word;
}

String? quickReadingTurn(
  String text,
  String child,
  String previous, {
  String? resumeQuestion,
  bool chineseTeacher = false,
}) {
  if (wantsRepeat(child) && previous.isNotEmpty) return previous;
  final String? recast = recastDescription(
    child,
    '$text $previous',
    chineseTeacher: chineseTeacher,
  );
  if (recast != null) return recast;
  final String? word = requestedWord(child);
  if (word != null) {
    if (word == 'light' &&
        !RegExp(
          r'\b(lift|heavy|weight|weigh)\b',
          caseSensitive: false,
        ).hasMatch(text)) {
      return null;
    }
    const Map<String, (String, String)> chinese = <String, (String, String)>{
      'heavy': ('heavy 是“重的”，比如装满书的书包。', '你还拿过什么重的东西？'),
      'light': ('这里的 light 指很轻，拿起来不费劲。', '你能想出什么很轻的东西？'),
      'thirsty': ('thirsty 就是口渴了。', '你口渴的时候想喝什么？'),
      'fable': ('fable 是寓言，用小故事讲道理。', '你知道哪一个寓言故事？'),
      'lift': ('lift 是把东西提起来或举起来。', '你能提起自己的书包吗？'),
      'cold': ('cold 是冷的，像冰块摸起来的感觉。', '还有什么摸起来很冷？'),
    };
    const Map<String, (String, String)> explanations =
        <String, (String, String)>{
          'heavy': (
            'Heavy means hard to lift.',
            'Think of a full backpack. What feels heavy to you?',
          ),
          'light': (
            'Light can mean easy to lift.',
            'A feather is light. What else is light?',
          ),
          'thirsty': (
            'Thirsty means you need a drink.',
            'What do you drink when you feel thirsty?',
          ),
          'fable': (
            'A fable is a short story that teaches us something.',
            'Which story would you like to talk about?',
          ),
          'lift': (
            'To lift something is to pick it up.',
            'Can you lift your schoolbag?',
          ),
          'cold': (
            'Cold means low in temperature, like ice.',
            'What else feels cold?',
          ),
        };
    final (String, String)? detail = (chineseTeacher
        ? chinese
        : explanations)[word];
    if (detail == null ||
        !RegExp('\\b$word\\b', caseSensitive: false).hasMatch(text)) {
      return null;
    }
    if (chineseTeacher &&
        resumeQuestion != null &&
        !RegExp('[一-龥]').hasMatch(resumeQuestion)) {
      return '${detail.$1} 现在试着回答刚才的问题吧。';
    }
    return '${detail.$1} ${resumeQuestion ?? detail.$2}';
  }
  final lines = readingLines(text);
  if (lines.isEmpty) return null;
  final answer = child
      .toLowerCase()
      .trim()
      .replaceAll('’', "'")
      .replaceFirst(RegExp(r'[.!。！]+$'), '')
      .trim();
  final help = asksForReadingHelp(child);
  final model = wantsModel(child);
  final first = lines.first;
  if (chineseTeacher) {
    final String echo = '听我示范。$first 现在你来读。';
    final String opening = openingLine(text, chineseTeacher: true)!;
    final String turn = '轮到你读了。$first';
    final List<String> words = first.split(' ');
    final String starter = '我们分开读。${words.take(3).join(' ')}… 后面怎么读？';
    if (previous == starter) {
      if (help) return echo;
      if (answer == _spokenLine(words.skip(3).join(' '))) return '接上了！$turn';
      return null;
    }
    final RegExpMatch? action = lines.length < 2
        ? null
        : RegExp(
            r"^I (cannot|can't|can) ([a-z ]+)\.$",
            caseSensitive: false,
          ).firstMatch(lines[1]);
    if (action != null) {
      final String clue = action[1]!.toLowerCase();
      final String hint = '再听一遍。${lines[1]} 这里的 $clue 表示能，还是不能？';
      if (previous == opening || previous == hint) {
        final bool negative = clue != 'can';
        final bool yes = RegExp(
          r'^(?:yes|yeah|yep|you can|yes,? you can|可以|能)$',
        ).hasMatch(answer);
        final bool no = RegExp(
          r"^(?:no|nope|(?:no,? )?you (?:cannot|can't)|不能|不可以)$",
        ).hasMatch(answer);
        final bool needsHelp = help || (yes || no) && negative != no;
        if (model || previous == hint && needsHelp) {
          return '$clue 表示“${negative ? '不能' : '能'}”。$turn';
        }
        if (needsHelp) return hint;
        if (yes || no) return '对，$clue 表示“${negative ? '不能' : '能'}”。你能自己做什么呢？';
        return null;
      }
    }
    if (previous != opening && previous != echo && !previous.endsWith(turn)) {
      return null;
    }
    if (_spokenLine(child) == _spokenLine(first)) return '这句读完整了。你注意到了哪个词？';
    if (help) return model || words.length < 4 ? echo : starter;
    return null;
  }
  final echo = "Listen first. $first Now you try.";
  if (previous == echo ||
      previous.endsWith('Can you say it with me?') ||
      previous.endsWith('Your turn: $first')) {
    if (answer == first.toLowerCase().replaceFirst(RegExp(r'[.!]+$'), '')) {
      return "You got the sentence! Let's see what comes next.";
    }
    if (help && !model && first.split(' ').length >= 4) {
      return 'Start small. ${first.split(' ').take(3).join(' ')}... What comes next?';
    }
  }
  if (previous.startsWith('Start small.')) {
    if (help) return echo;
    final end = first
        .split(' ')
        .skip(3)
        .join(' ')
        .toLowerCase()
        .replaceFirst(RegExp(r'[.!]+$'), '');
    if (answer == end) return 'Yes! Your turn: $first';
  }

  // Keep the page question attached to its own hint and worked example.
  final action = lines.length < 2
      ? null
      : RegExp(
          r"^I (cannot|can't|can) ([a-z ]+)\.$",
          caseSensitive: false,
        ).firstMatch(lines[1]);
  if (action != null) {
    final question = 'Can I ${action[2]}?';
    final clue = action[1]!.toLowerCase();
    final hint = "Let's check. ${lines[1]} Does \"$clue\" mean yes or no?";
    if (previous == openingLine(text) || previous == hint) {
      final negative = clue != 'can';
      final yes = RegExp(
        r'^(?:yes|yeah|yep|you can|yes,? you can|可以|能)$',
      ).hasMatch(answer);
      final no = RegExp(
        r"^(?:no|nope|(?:no,? )?you (?:cannot|can't)|不能|不可以)$",
      ).hasMatch(answer);
      if (model ||
          (previous == hint && (help || (yes || no) && no != negative))) {
        return "${negative ? 'No' : 'Yes'}. ${lines[1]} Your turn: $first";
      }
      if (help || (yes || no) && no != negative) return hint;
      if (yes || no) {
        final verb = action[2]!.split(' ').first;
        return "That's right. ${lines[1]} What can you $verb?";
      }
      if (answer == 'repeat') return question;
    }
  }

  // Reuse the learner's own example for a prediction, then return to the page.
  const insideHint = 'Think about what is inside. Can you name one thing?';
  if (previous.endsWith('What makes it heavy?') || previous == insideHint) {
    if (help && previous == insideHint)
      return 'Books can make a bag heavy. Your turn: $first';
    if (help &&
        RegExp(
          r'\b(bag|backpack|schoolbag|box|basket|suitcase)\b',
          caseSensitive: false,
        ).hasMatch(previous))
      return insideHint;
    final contents = RegExp(
      r"^(?:(?:it has|there are|there is|because it has) )?((?:(?:a|an|one|two|three|four|five|six|seven|eight|nine|ten|many|some|[0-9]+) )?(?:(?:big|thick|large|heavy|small|school) )?(?:books?|toys?|apples?|water bottles?|rocks?|stones?|notebooks?))(?: inside| in it)?$",
    ).firstMatch(answer)?[1];
    if (contents != null) {
      final detail = contents[0].toUpperCase() + contents.substring(1);
      return '$detail! That adds weight. If you take everything out, will it feel heavier or lighter?';
    }
  }
  if (previous.endsWith(
    'If you take everything out, will it feel heavier or lighter?',
  )) {
    if (help || answer == 'heavier')
      return 'Imagine carrying it empty. Would it be easier to lift?';
    if (RegExp(
      r"^(?:(?:it will be|it will feel|it gets) )?(?:light|lighter|更轻)$",
    ).hasMatch(answer)) {
      return 'Lighter, yes! Back to our story. Your turn: $first';
    }
  }
  if (previous == 'Imagine carrying it empty. Would it be easier to lift?' &&
      (help || ['yes', 'no', '可以', '能'].contains(answer))) {
    return 'Empty means less to carry. It feels lighter! Your turn: $first';
  }
  // A hint for a follow-up or a vocabulary question belongs to that turn.
  if (previous != openingLine(text) &&
      previous != echo &&
      !previous.endsWith('Your turn: $first'))
    return null;
  if (!model && help) {
    final first = lines.first;
    final words = first.split(' ');
    if (words.length >= 4) {
      final cue = words.take(3).join(' ');
      return 'Start small. $cue... What comes next?';
    }
  }
  if (model) return echo;
  return null;
}

/// Narrow, affirmative noun phrases only. Leave negation, comparisons,
/// questions and ambiguous answers for the tutor.
String? recastDescription(
  String line,
  String context, {
  bool chineseTeacher = false,
}) {
  final match = RegExp(
    r"^(my|your|the|this|that|his|her|our|a|an) ([a-z]+(?: [a-z]+)??) (very |really |so )?(heavy|light|cold|hot|big|small|soft|hard|long|short|fast|slow|thirsty|hungry|happy|sad)[.!]?$",
  ).firstMatch(line.toLowerCase().trim());
  if (match == null) return null;
  final noun = match[2]!;
  final adjective = match[4]!;
  if (!RegExp('\\b$adjective\\b', caseSensitive: false).hasMatch(context))
    return null;
  if (RegExp(
        r'\b(is|was|are|not|can|very|really|so|looks|feels|seems|gets|got|became|too|quite|pretty|and|or)\b',
      ).hasMatch(noun) ||
      noun.endsWith('s'))
    return null;
  final modifier = match[3] ?? '';
  final subject = '${match[1]} $noun';
  final model =
      '${subject[0].toUpperCase()}${subject.substring(1)} is $modifier$adjective.';
  if (chineseTeacher) {
    return '这里说的是一个人或一样东西，形容词前要加 is。跟我读。$model';
  }
  final question = switch (adjective) {
    'heavy' || 'light' => 'What makes it $adjective?',
    'cold' || 'hot' => 'How does it feel when you touch it?',
    'hungry' || 'thirsty' => 'What would help?',
    _ => 'Can you tell me more about the $noun?',
  };
  return 'Try adding “is”. $model $question';
}

/// In English practice, let the learner review unexpected Chinese dictation.
/// Common answers, questions and requests for help still flow directly.
bool reviewReadingTranscript(String text) {
  final line = text.trim().replaceFirst(RegExp(r'[。！.!]+$'), '');
  if (RegExp(r'^(?:uh|um|hmm|嗯|呃|啊)+$', caseSensitive: false).hasMatch(line)) {
    return true;
  }
  if (!RegExp('[一-龥]').hasMatch(line) ||
      asksForReadingHelp(line) ||
      requestedWord(line) != null ||
      line.endsWith('?') ||
      line.endsWith('？')) {
    return false;
  }
  if (RegExp(
    r'^(能|不能|是|不是|可以|不可以|不行|重|轻|更轻|更重|对|不对|知道|不知道|再读一遍|再说一遍|我不会)$',
  ).hasMatch(line)) {
    return false;
  }
  return RegExp(r'^一[个台只]').hasMatch(line) ||
      !RegExp(r'[A-Za-z]{2,}').hasMatch(line) ||
      RegExp(r'(就是|然后|那个|这个|一个|嗯|呃)$').hasMatch(line);
}

String retryReadingHint(
  String question,
  List<String> focusWords, {
  bool chineseTeacher = false,
}) {
  final words = focusWords
      .where((word) => RegExp(r"^[a-zA-Z'-]{1,24}$").hasMatch(word))
      .take(2)
      .toList();
  if (chineseTeacher) {
    if (words.isNotEmpty) return '先在这页找找“${words.join('”和“')}”，再试一次好吗？';
    return switch (question.trim().split(' ').first.toLowerCase()) {
      'who' => '这道题在问谁。句子里提到了哪个人？',
      'where' => '这道题在问地点。你找到了表示位置的词吗？',
      'when' => '这道题在问时间。事情发生在什么时候？',
      'why' => '这道题在问原因。你可以用 because 开头。',
      _ => '回到刚才那句话，哪个词能给你一点提示？',
    };
  }
  if (words.isNotEmpty)
    return 'Look for “${words.join('” and “')}” on this page. Can you try again?';
  final cue = switch (question.trim().split(' ').first.toLowerCase()) {
    'who' => 'Look for a person or a character.',
    'where' => 'Look for a place.',
    'when' => 'Look for a time.',
    'why' => 'Try starting with “because”.',
    _ => 'Look back at the sentence for one clue.',
  };
  return '$cue Can you try again?';
}

/// A short, ungraded exchange about the child's example. Only expand a bare
/// noun in response to a matching transfer question. Keep descriptions of
/// unseen things, conflicting details and open questions for the tutor.
String? personalReadingReply(
  String spoken, {
  required String previous,
  Iterable<String> recentTeacherLines = const <String>[],
  bool chineseTeacher = false,
}) {
  if (spoken.isEmpty || spoken.length > 120 || previous.isEmpty) return null;
  final ReadingIntent intent = readingIntent(spoken);
  if (intent != ReadingIntent.personal && intent != ReadingIntent.answer) {
    return null;
  }
  final String line = _spokenLine(spoken);
  final String last = _spokenLine(previous);
  String? ask(String detail, String question) {
    final String key = _spokenLine(question);
    if (last.endsWith(key) ||
        recentTeacherLines.any(
          (String turn) => _spokenLine(turn).endsWith(key),
        )) {
      return null;
    }
    return '$detail $question';
  }

  if (chineseTeacher) {
    final RegExpMatch? pet = RegExp(
      r'^i (?:have|got) a (dog|cat|rabbit|puppy|kitten|hamster)(?:,? too)?$',
    ).firstMatch(line);
    if (pet != null) {
      final String animal = switch (pet[1]) {
        'dog' || 'puppy' => '小狗',
        'cat' || 'kitten' => '小猫',
        'rabbit' => '小兔子',
        _ => '仓鼠',
      };
      return ask('原来你家有$animal！', '它最喜欢做什么？');
    }
    // Let the Mandarin tutor interpret open-ended personal examples in context.
    return null;
  }
  const String seat = 'Where do you like to sit on the bus?';
  final RegExpMatch? passenger = RegExp(
    r'^(?:i (?:ride|sit)(?: on the bus)? )?with my (sister|brother|friend|mom|dad|cousin)$',
  ).firstMatch(line);
  if (passenger != null &&
      RegExp(r'\b(?:bus|ride|window seat)\b').hasMatch(last)) {
    return ask(
      'You ride with your ${passenger[1]}!',
      'What do you two talk about on the way?',
    );
  }
  final RegExpMatch? namedPet = RegExp(
    r"^my (dog|cat|rabbit|puppy|kitten|hamster)(?: is called| is named|'s name is) ([a-z]{2,15})$",
  ).firstMatch(line);
  if (namedPet != null) {
    final String name = namedPet[2]!;
    final String petName = name[0].toUpperCase() + name.substring(1);
    return ask('Oh, $petName!', 'What does $petName like to do?');
  }
  if (last.endsWith(_spokenLine(seat))) {
    if (RegExp(
      r'^(?:i (?:like to )?sit )?(?:(?:by|near|next to) (?:a |the )?|the )?window(?: seat)?$',
    ).hasMatch(line)) {
      return ask('A window seat!', 'What do you see on the way?');
    }
    if (RegExp(
          r'^(?:i (?:like to )?sit )?(?:(?:in|at|near) )?(?:the )?(front|back)$',
        ).firstMatch(line)
        case final RegExpMatch m?) {
      return ask('Near the ${m[1]}!', 'What do you do on the ride?');
    }
  }

  final RegExpMatch? activity = RegExp(
    r'^i (?:can |like to |love to )?(draw|read|sing|play|swim|dance|cook|ride bikes)(?: with my (sister|brother|friend|mom|dad|family|grandma|grandpa|cousin))$',
  ).firstMatch(line);
  if (activity != null) {
    final String action = activity[1]!;
    final String question = switch (action) {
      'sing' => 'Which song do you sing together?',
      'swim' || 'dance' || 'ride bikes' => 'Where do you $action together?',
      _ => 'What do you $action together?',
    };
    return ask('With your ${activity[2]}!', question);
  }
  final RegExpMatch? pet = RegExp(
    r'^i (?:have|got) a (dog|cat|rabbit|puppy|kitten|hamster)(?:,? too)?$',
  ).firstMatch(line);
  if (pet != null) {
    return ask('A ${pet[1]}!', 'What does your ${pet[1]} like to do?');
  }

  final RegExpMatch? transfer = RegExp(
    r'\b(?:what else (?:can be|is) ([a-z]+)|what ([a-z]+) things can you find at home)$',
  ).firstMatch(last);
  final String? target = transfer?[1] ?? transfer?[2];
  const String colors =
      'red|orange|yellow|green|blue|purple|pink|black|white|brown|gray|grey';
  final RegExpMatch? object = RegExp(
    '^(?:(my|the|an?) )?(?:($colors) )?'
    '(school bus|bus|car|bike|bicycle|boat|backpack|bag|pencil|ball|apple|lemon|banana|orange|flower|sun|star|duck|bird|cat|dog)'
    '(?: (?:is |are )?($colors))?'
    r'(?:,? too)?$',
  ).firstMatch(line);
  if (object == null) return null;
  final String noun = object[3]!;
  final bool own = object[1] == 'my';
  final String? color = object[2] ?? object[4] ?? target;
  if (color == null ||
      object[2] != null && object[4] != null ||
      !colors.split('|').contains(color) ||
      (target != null && target != color) ||
      (target == null && (!own || !last.endsWith("what's on your mind")))) {
    return null;
  }
  final String article = own
      ? 'Your'
      : noun == 'sun'
      ? 'The'
      : color == 'orange'
      ? 'An'
      : 'A';
  final String detail = own && target != null
      ? 'Your $noun is $color too!'
      : '$article $color $noun!';
  final String question = switch (noun) {
    'school bus' || 'bus' => seat,
    'car' ||
    'bike' ||
    'bicycle' => 'Would you like a long ride or a short ride?',
    'boat' => 'Who would you take on your boat?',
    'backpack' || 'bag' => 'What would you put inside?',
    'pencil' => 'What would you draw with it?',
    'ball' => 'Would you kick it or throw it?',
    'apple' || 'orange' || 'lemon' || 'banana' => 'How does it taste?',
    'flower' => 'What might land on it?',
    'sun' || 'star' => 'When can you see it?',
    _ => 'What might the $noun do next?',
  };
  return ask(detail, question);
}
