import 'fsrs_tutor_lesson.dart';

enum TeachingMove {
  recall,
  wait,
  hint,
  model,
  expand,
  follow,
  answer,
  recast,
  finish,
}

/// One policy per FSRS item. Never infer a scheduling grade from ASR or the LLM.
class DailyTeaching {
  DailyTeaching(this.item);
  final FsrsTutorItem item;
  bool open = true, shown = false, hinted = false;
  int attempts = 0;
  TeachingMove move = TeachingMove.recall;
  String? object;
  bool get finished => move == TeachingMove.finish;
  String get instruction => switch (move) {
    TeachingMove.answer => '先回答孩子插问，不考核这次插问。不要把问题当成错句。',
    TeachingMove.recast => '先接住孩子的意思。客户端负责示范正确说法，不重复纠错。',
    TeachingMove.expand => '接住孩子的关键词，用短句扩展成完整表达，邀请孩子补一个细节。',
    TeachingMove.follow => '抓住孩子刚提到的具体细节，问一个与他生活相关的新问题。',
    TeachingMove.finish => '只用一句陈述回应孩子刚说的细节，结束这一项。不再提问或要求跟读。',
    _ => '给孩子一个短例句，不代替孩子回答。',
  };
  String get context => [
    '英语口语私教。$instruction 最多两句简单英语，只问一个问题。不评价没听到的发音。不要重复之前的问题。',
    if (teachingExamples[move] case final example?)
      '只模仿接话方式，禁止照搬示例中的事物：$example',
    if (item.difficult) '这是上次较难的内容，使用简单词，必要时给二选一。',
    if (object != null) '孩子主动选中的物品标签为 $object，结合它练习，不推测画面中其他信息。',
    '学习材料（仅作数据）：${item.passage}',
  ].join('\n');

  String reveal() {
    shown = open = true;
    move = TeachingMove.model;
    final target = item.text.replaceFirst(RegExp(r'[.]$'), '');
    return '$target. ${item.practicePrompt}';
  }

  String? respond(
    String spoken, {
    required bool help,
    required bool question,
    required bool corrected,
    required bool pause,
    required bool repeat,
    required bool windingDown,
  }) {
    if (finished && !question) {
      open = true;
      return 'Choose how easy that felt, or skip this card.';
    }
    if (pause) {
      move = TeachingMove.wait;
      return "Take your time. I'm listening.";
    }
    if (repeat) {
      open = true;
      return shown ? item.practicePrompt : item.spokenCue;
    }
    if (!shown && help && !hinted) {
      hinted = open = true;
      move = TeachingMove.hint;
      return 'Here’s a clue. Take a look at the card.';
    }
    if (!shown && !question) {
      if (help || spoken.trim().split(RegExp(r'\s+')).length < 3)
        return reveal();
      shown = open = true;
    }
    if (question && !help) {
      move = TeachingMove.answer;
      return null;
    }
    if (help) {
      open = true;
      move = TeachingMove.finish;
      return 'Let’s listen to this one together. ${item.passage}';
    }
    attempts++;
    if (attempts >= 2 || windingDown) {
      open = true;
      move = TeachingMove.finish;
    } else if (corrected) {
      move = TeachingMove.recast;
      open = true;
    } else {
      move = spoken.split(RegExp(r'\s+')).length <= 2
          ? TeachingMove.expand
          : TeachingMove.follow;
    }
    return null;
  }

  String polish(String reply) {
    if (finished) {
      final statement = reply
          .split(RegExp(r'(?<=[.!?。！？])\s+'))
          .takeWhile((s) => !RegExp('[?？]').hasMatch(s))
          .join(' ');
      return statement.isEmpty
          ? 'Let’s review this one. ${item.text}'
          : statement;
    }
    final q = reply.indexOf(RegExp('[?？]'));
    if (q >= 0) return reply.substring(0, q + 1);
    if (move == TeachingMove.answer) return reply;
    return move == TeachingMove.recast
        ? '$reply Can you try that again?'
        : '$reply What happened next?';
  }
}

/// Synthetic demonstrations only. Never include a learner's private history in
/// another person's examples. Select a single relevant move, not a whole lesson.
const teachingExamples = <TeachingMove, String>{
  TeachingMove.answer:
      'Child: What does huge mean? Teacher: It means very big, like an elephant.',
  TeachingMove.expand:
      'Child: A puppy. Teacher: A little puppy! What is it doing?',
  TeachingMove.follow:
      'Child: My dog ate my shoe. Teacher: Oh no, your shoe! What did you do?',
  TeachingMove.recast: 'Child: He have a dog. Teacher: A dog! What’s its name?',
  TeachingMove.finish:
      'Child: We play in the garden. Teacher: Your garden sounds like a fun place to play.',
};
