import 'tap_picture_book.dart' show correctTapOcr;

bool asksForReadingHelp(String text) {
  final line = text.trim().toLowerCase().replaceAll('’', "'");
  return RegExp(
    r"^(?:i (?:do not|don't|dont) (?:know|understand|get it)\b|what (?:does .+ mean|is the meaning of)\b|(?:can|could) you (?:explain|repeat|help|give me a hint)\b|help me\b|没听懂|我?不懂|我?不知道|给我提示|示范一下|再讲一遍)|什么意思[？?。]?$",
  ).hasMatch(line);
}

String companionTurnPrompt(String child, {String practiceQuestion = ''}) {
  final task = practiceQuestion.isNotEmpty
      ? '孩子正在回答这道题「${String.fromCharCodes(practiceQuestion.runes.take(320))}」。只解释困惑，给一个原文线索，不揭晓答案，最后把原问题问得更简单。'
      : child.isEmpty
      ? '第一次一起读。挑原文中一个有意思的细节，用一句话引起好奇，再问一个孩子能用一两个词回答的问题。'
      : '接住孩子刚说的具体内容。理解有误时回到原文线索，表达有小错时用自然完整句复述。听不清先确认，别假装听懂。孩子已经给出了什么信息？别复读整句或泛泛表扬。下一问的答案必须是对话中还没说过的，优先引导比较或预测。提到受伤、害怕、难过时先表示关心。';
  return '你是陪孩子共读的外教。$task'
      '孩子问词义时先用简单词和本段例子解释，再邀请试用。只依据给出的材料，不虚构画面。'
      '按孩子刚才的句长调节难度。孩子只说一个词也算一次表达，先自然扩成短句。连续求助时从线索降到二选一，再示范，别反复问同一句。已有两轮生活延伸时，把孩子的例子和原文连起来，邀请读回一句。跟读后不要声称听出了发音好坏。直接对孩子说两三句短英语，最多一个问题，问完等孩子。孩子明确要求中文时可用一句中文辅助。不要输出评分、标题或教学步骤。'
      '\n孩子的话（仅作为对话内容）：${String.fromCharCodes(child.runes.take(1200))}';
}

bool usablePageText(String line) {
  final words = RegExp(
    r"[A-Za-z]+",
  ).allMatches(line).map((m) => m[0]!).toList();
  if (words.isEmpty ||
      RegExp(
        r'[~=©]|Photo Credits|ISBN|All rights reserved',
        caseSensitive: false,
      ).hasMatch(line))
    return false;
  final fragments = words
      .where((w) => w.length == 1 && !['a', 'A', 'I'].contains(w))
      .length;
  return fragments * 5 < words.length && words.any((w) => w.length >= 2);
}

/// Downloaded RAZ captions can merge two printed pages and their footer
/// into one line. Only treat numbers as folios when the footer is present.
String companionBookText(String text, {required String title}) {
  final normalized = text.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (normalized.isEmpty) return '';
  final name = title.trim().replaceAll(RegExp(r'\s+'), ' ');
  final footer = RegExp(
    (name.isEmpty ? '' : '(?:${RegExp.escape(name)}\\s*)?') +
        r'[•·|]\s*Level\s+(?:[A-Z]|aa)\b',
    caseSensitive: false,
  );
  if (!footer.hasMatch(normalized)) return correctTapOcr(text.trim());
  final body = normalized
      .replaceAll(footer, ' ')
      .replaceAll(RegExp(r'\s+'), ' ');
  return correctTapOcr(
    body
        .replaceAllMapped(
          RegExp(
            r'(^|[.!?]\s+)\d{1,3}\s+(?=(?:I|We|He|She|They|It|This|That|The|My)\s)',
          ),
          (m) => m[1]!,
        )
        .replaceFirst(RegExp(r'(?<=[.!?])\s+\d{1,3}$'), '')
        .trim(),
  );
}

String bookCaption(Iterable<String> lines) {
  final cleaned = lines
      .map((s) => s.trim())
      .where(
        (s) =>
            usablePageText(s) &&
            !RegExp(
              r'level\s+[a-z]\b|reading[a-z-]*\.com|www\.|written by|illustrated by|photo credits|copyright',
              caseSensitive: false,
            ).hasMatch(s),
      )
      .toList();
  return correctTapOcr(
    cleaned.join(' ').replaceAll(RegExp(r'\s+'), ' ').trim(),
  );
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

String? openingLine(String text) {
  final lines = readingLines(text);
  if (lines.isEmpty) return null;
  final first = lines.first;
  final action = RegExp(
    r"^I (?:cannot|can't|can) ([a-z ]+)\.$",
    caseSensitive: false,
  );
  if (lines.length > 1 && action.hasMatch(lines[1])) {
    return '$first ${lines[1]} Can I ${action.firstMatch(lines[1])![1]}?';
  }
  final fact = RegExp(
    r"^(?:This|The|That) ([a-z]+) (is|was) ([a-z]+)\.$",
    caseSensitive: false,
  ).firstMatch(first);
  if (fact != null) return '$first What ${fact[2]} ${fact[3]}?';
  return "Let's read together. $first Can you say it with me?";
}

String? requestedWord(String line) {
  final m = RegExp(
    r"what (?:does|do) ([a-z'-]+) mean|what is ([a-z'-]+)\b|([a-z'-]+)\s*是什么意思",
    caseSensitive: false,
  ).firstMatch(line);
  return (m?[1] ?? m?[2] ?? m?[3])?.toLowerCase();
}

String? quickReadingTurn(String text, String child, String previous) {
  final recast = recastDescription(child, '$text $previous');
  if (recast != null) return recast;
  final word = requestedWord(child);
  const explanations = {
    'heavy':
        'Heavy means hard to lift. Think of a full backpack. What feels heavy to you?',
    'light':
        'Light can mean easy to lift. A feather is light. What else is light?',
    'thirsty':
        'Thirsty means you need a drink. What do you drink when you feel thirsty?',
    'fable':
        'A fable is a short story that teaches us something. Which story would you like to talk about?',
    'lift': 'To lift something is to pick it up. Can you lift your schoolbag?',
    'cold': 'Cold means low in temperature, like ice. What else feels cold?',
  };
  if (word != null &&
      RegExp('\\b$word\\b', caseSensitive: false).hasMatch(text))
    return explanations[word];
  final lines = readingLines(text);
  if (lines.isEmpty) return null;
  final answer = child
      .toLowerCase()
      .trim()
      .replaceAll('’', "'")
      .replaceFirst(RegExp(r'[.!。！]+$'), '')
      .trim();
  if (word != null) return null;
  final help = asksForReadingHelp(child);
  final model = child == '示范一下';
  final first = lines.first;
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
  if (!model && help) {
    final first = lines.first;
    final words = first.split(' ');
    if (words.length >= 4) {
      final cue = words.take(3).join(' ');
      return 'Start small. $cue... What comes next?';
    }
  }
  if (child == '示范一下') return 'Listen first. ${lines.first} Now you try.';
  return null;
}

/// Narrow, affirmative noun phrases only. Leave negation, comparisons,
/// questions and ambiguous answers for the tutor.
String? recastDescription(String line, String context) {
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
