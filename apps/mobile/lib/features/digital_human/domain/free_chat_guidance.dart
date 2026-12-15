import 'free_chat_topic.dart';
import 'oral_expression_diagnosis.dart';

/// Only a whole request is a hint command. A brief answer ("No", "Pizza")
/// or a question ("I don't know how to say…") is still a conversation turn.
bool asksForFreeChatHint(String learner) => RegExp(
  "^(?:i don'?t know|i have no idea|no idea|idk|help(?: me)?(?: please)?|"
  "(?:can you )?(?:give me a hint|help me)|i'?m stuck|"
  r'我?不知道|我?不会说|我?没想好|给我(?:一)?点提示|提示一下|帮帮我)$',
).hasMatch(normalizeOralUtterance(learner));

/// Use the last actual question, not a fixed cursor through prepared prompts.
class FreeChatGuidance {
  const FreeChatGuidance({
    required this.topic,
    required this.previous,
    required this.chinese,
  });

  final FreeChatTopic topic;
  final String previous;
  final bool chinese;

  String get _question => normalizeOralUtterance(
    previous
            .split(RegExp(r'[.!。！\n]'))
            .where((String s) => s.trim().isNotEmpty)
            .lastOrNull ??
        '',
  );
  bool get _opening => _question == normalizeOralUtterance(topic.question);

  String get starter {
    final String q = _question;
    if (_opening) return topic.starter;
    if (q.startsWith('why ') || q.contains('为什么')) return 'Because…';
    if (q.startsWith('who ') || q.contains('谁')) return 'My…';
    if (q.startsWith('when ') || q.contains('什么时候')) return 'Usually…';
    if (q.startsWith('where would ') || q.contains('想去哪里')) {
      return 'I would go to…';
    }
    if (q.contains('feel') || q.contains('感觉')) return 'I feel…';
    if (q.contains('like most about') || q.contains('最喜欢')) return 'I like…';
    if (q.contains('would you do') || q.contains('你想做')) return 'I would…';
    if (q.startsWith('do you ')) return "Yes, I do… / No, I don't…";
    if (q.startsWith('did you ')) return "Yes, I did… / No, I didn't…";
    return 'I think…';
  }

  String hint({required bool more}) {
    if (!more) {
      return chinese ? '试着从这里开始，“$starter”' : 'Try starting with “$starter”';
    }
    if (!_opening) {
      return chinese
          ? '先说一个关键词就可以。'
          : 'Just one word is enough. What comes to mind?';
    }
    final (String en, String zh) = switch (topic.id) {
      'food' => ('Something sweet or something salty?', '想想甜的还是咸的？'),
      'travel' => ('A beach or a busy city?', '想去海边还是热闹的城市？'),
      'today' => ('A tasty meal or a fun moment?', '想起好吃的东西还是好玩的事？'),
      'hobbies' => ('Something indoors or outdoors?', '你喜欢室内还是户外活动？'),
      'work' => ('A new skill or a school project?', '在学新技能，还是做学校的作业？'),
      'movies' => ('A song or a movie?', '想说一首歌还是一部电影？'),
      'friends' => ('A friend or someone in your family?', '想说朋友还是家人？'),
      'dreams' => ('A new sport or a new place?', '想试一项运动还是去一个新地方？'),
      _ => ('Something from today or a plan for tomorrow?', '聊今天的事，还是明天的计划？'),
    };
    return chinese ? zh : en;
  }

  /// Ground a fallback in a safely extractable noun phrase, if available.
  String followUp(String learner) {
    final String answer = learner.trim().replaceFirst(RegExp(r'[.。!！]+$'), '');
    if (RegExp(
      r'^(no|nope|没有|不想|不)$',
    ).hasMatch(normalizeOralUtterance(answer))) {
      return chinese ? '那你更想聊什么？' : 'What would you prefer instead?';
    }
    final String? object = RegExp(
      r'^I (?:really )?(?:like|love|enjoy) (.+)$',
      caseSensitive: false,
    ).firstMatch(answer)?.group(1);
    final String detail = object ?? answer;
    if (RegExp(
          r"^[A-Za-z][A-Za-z'-]*( [A-Za-z][A-Za-z'-]*){0,2}$",
        ).hasMatch(detail) &&
        !RegExp(
          r'\b(?:yes|yeah|sure|ok|maybe|i|it|he|she|we|they|no|nothing|and|but|my|your|with|to)\b',
          caseSensitive: false,
        ).hasMatch(detail)) {
      if (object == null && _opening && topic.id == 'travel') {
        return chinese
            ? '到了 $detail，你想先做什么？'
            : 'What would you do first in $detail?';
      }
      if (object != null || _opening && topic.id == 'food') {
        final String q = chinese
            ? '你最喜欢 $detail 的哪一点？'
            : 'What do you like most about $detail?';
        if (normalizeOralUtterance(q) != _question) return q;
      }
    }
    final String q = chinese ? '你还想补充哪个小细节？' : 'What detail stands out to you?';
    if (_question != normalizeOralUtterance(q)) return q;
    return chinese ? '那让你感觉怎么样？' : 'How do you feel about that?';
  }

  bool _answerToQuestion(String learner) {
    final String words = normalizeOralUtterance(learner);
    return learner.endsWith('?') ||
        learner.endsWith('？') ||
        asksForFreeChatHint(learner) ||
        RegExp(
          r'^(?:what|why|when|where|who|how|can you|could you|please|how do i)\b|怎么说|什么意思|用中文|用英语',
        ).hasMatch(words) ||
        RegExp(r"^[a-z'-]+( [a-z'-]+)?$").hasMatch(words);
  }

  bool acceptsNote(String learner, String note) =>
      !_answerToQuestion(learner) &&
      !RegExp(
        '^(?:missing:|extra:|capitalize|punctuation|标点|首字母)',
        caseSensitive: false,
      ).hasMatch(note);

  OralExpressionDiagnosis? correction(
    String learner,
    OralExpressionDiagnosis? diagnosis,
  ) {
    if (diagnosis == null ||
        _answerToQuestion(learner) ||
        !diagnosis.isUseful ||
        normalizeOralUtterance(diagnosis.source) !=
            normalizeOralUtterance(learner)) {
      return null;
    }
    final String line =
        (diagnosis.hasLiteralFix ? diagnosis.literalEn : diagnosis.idiomaticEn)
            .trim();
    if (line.isEmpty ||
        line.split(RegExp(r'\s+')).length > 24 ||
        RegExp(r'[\u4e00-\u9fff]').hasMatch(line) ||
        normalizeOralUtterance(line) == normalizeOralUtterance(learner)) {
      return null;
    }
    return OralExpressionDiagnosis(
      source: learner,
      literalEn: line,
      idiomaticEn: diagnosis.idiomaticEn,
      tip: diagnosis.tip.contains('按住') ? '' : diagnosis.tip,
    );
  }

  String reply({
    required String learner,
    required String model,
    OralExpressionDiagnosis? diagnosis,
  }) {
    final RegExp han = RegExp(r'[\u4e00-\u9fff]');
    String spoken = model.trim();
    if (!chinese && han.hasMatch(spoken)) {
      spoken = spoken
          .split(RegExp(r'[。！？\n]+'))
          .where((String part) => !han.hasMatch(part))
          .join(' ')
          .trim();
    }
    final String clean = spoken
        .replaceFirst(
          RegExp(
            '^(?:great job|well done|good job|perfect|nice try|太棒了|说得好)[！!,.，。 ]+',
            caseSensitive: false,
          ),
          '',
        )
        .trim();
    // Replace mandatory shadowing instructions with one recast, but always
    // preserve an actual answer to a learner's question.
    final RegExp retry = RegExp(
      'hold (?:the|your) mic|repeat after me|say (?:it|that) again|按住|跟读|再说一遍',
      caseSensitive: false,
    );
    final String? question = RegExp(r'[^.!?。！？\n]+[?？]')
        .allMatches(clean)
        .map((RegExpMatch m) => m[0]!.trim())
        .where(
          (String q) =>
              !retry.hasMatch(q) && normalizeOralUtterance(q) != _question,
        )
        .firstOrNull;
    final String line = diagnosis == null
        ? ''
        : (diagnosis.hasLiteralFix
                  ? diagnosis.literalEn
                  : diagnosis.idiomaticEn)
              .trim();
    if (line.isNotEmpty &&
        !han.hasMatch(line) &&
        !learner.endsWith('?') &&
        !learner.endsWith('？')) {
      final String recast = chinese ? '这里可以说 “$line”' : 'You can say “$line”';
      final String next = question ?? followUp(line);
      return '$recast $next';
    }
    if (clean.isEmpty ||
        retry.hasMatch(clean) ||
        (clean.endsWith('?') || clean.endsWith('？')) && question == null) {
      return followUp(learner);
    }
    if (question == null) return clean;
    return clean.substring(0, clean.indexOf(question) + question.length);
  }
}
