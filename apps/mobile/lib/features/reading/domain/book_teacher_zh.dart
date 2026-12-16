import 'book_lesson_plan.dart';

/// Local wording for the same grounded plan. Keep the English sentence, answer
/// and question key unchanged for grading, cross-language resume and review.
abstract final class BookTeacherZh {
  static const Map<String, String> _meaning = <String, String>{
    'goddess': '女神',
    'fable': '寓言',
    'fables': '寓言故事',
    'thirsty': '口渴',
    'hungry': '饿',
    'pebbles': '小石子',
    'pebble': '小石子',
    'jealous': '嫉妒',
    'reach': '够到',
    'reflection': '倒影',
    'lift': '举起',
    'heavy': '重',
    'light': '轻',
    'happy': '开心',
    'sad': '难过',
    'angry': '生气',
    'lonely': '孤单',
    'tired': '累',
    'afraid': '害怕',
    'scared': '害怕',
    'proud': '自豪',
    'surprised': '惊讶',
    'excited': '兴奋',
    'red': '红',
    'green': '绿',
    'blue': '蓝',
    'yellow': '黄',
    'purple': '紫',
    'orange': '橙',
    'black': '黑',
    'white': '白',
    'pink': '粉',
    'brown': '棕',
    'big': '大',
    'small': '小',
    'cold': '冷',
    'hot': '热',
    'tall': '高',
    'short': '短',
    'long': '长',
    'high': '高',
    'low': '低',
    'fast': '快',
    'slow': '慢',
    'empty': '空',
    'full': '满',
    'hard': '硬',
    'soft': '软',
    'dry': '干',
    'wet': '湿',
    'new': '新',
    'old': '旧',
    'open': '开着',
    'closed': '关着',
    'clean': '干净',
    'dirty': '脏',
    'yes': '能',
    'no': '不能',
    'read': '读书',
    'draw': '画画',
    'sing': '唱歌',
    'swim': '游泳',
    'play': '玩',
    'fox': '狐狸',
    'bird': '鸟',
    'cat': '猫',
    'dog': '狗',
    'clown': '小丑',
  };
  static const List<String> _numbers = <String>[
    '零',
    '一',
    '二',
    '三',
    '四',
    '五',
    '六',
    '七',
    '八',
    '九',
    '十',
    '十一',
    '十二',
  ];
  static const List<String> _counts = <String>[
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
  static final RegExp _zh = RegExp('[一-龥]');

  static String? definition(String? word) => switch (word) {
    'myself' => 'by myself 表示自己做，不需要别人帮忙。',
    'fable' || 'fables' => '“$word”指寓言，用一个小故事讲道理。',
    'reflection' => '照镜子时看到的影像，就可以用 reflection 来说。',
    'thirsty' => '想喝水时的那种口渴，就是 thirsty。',
    'hungry' => '肚子饿、想吃东西时，就用 hungry。',
    'jealous' => '看到别人有自己也想要的东西，可能会觉得嫉妒，这就是 jealous。',
    'reach' => '伸手就能碰到的“够到”，可以用 reach 表达。',
    'heavy' => '拿起来很费劲的东西，可以用 heavy 形容。',
    'yes' ||
    'no' ||
    'orange' ||
    'light' ||
    'short' ||
    'hard' ||
    'old' ||
    'open' ||
    'closed' ||
    'play' ||
    'lift' => null,
    _ => _meaning.containsKey(word) ? '“$word”可以表示“${_meaning[word]}”。' : null,
  };

  static String teaching(BookPrompt task) {
    final LessonTeaching? teaching = task.teaching;
    if (teaching != null) {
      return '${teaching.explanation.zh} 听听原句。${task.sentence}';
    }
    final String word = task.word.toLowerCase();
    final String? meaning = definition(word);
    final String note = switch (task.question) {
      String s when s.contains('What color ') => '“$word”在这里表示颜色，看看它在句中放在哪里。',
      String s when s.contains('Where ') => '“$word”在这里表示位置，读的时候把它和后面的地点连起来。',
      String s when s.contains('How many ') => '“$word”是复数，数量通常放在它前面。',
      String s when s.contains('without help') =>
        'by myself 表示自己做，前面的“$word”告诉我们做了什么。',
      _ => meaning ?? '我们把“$word”放回原句，连着前后的词一起读。',
    };
    return '$note 听听原句。${task.sentence}';
  }

  static String story(BookPrompt task, String prompt) {
    final LessonTeaching? teaching = task.teaching;
    if (teaching != null) {
      if (prompt == task.question) return teaching.questionZh;
      if (prompt == teaching.followUp.en) return teaching.followUp.zh;
      return '如果讲给朋友听，你会怎么介绍第${task.pageIndex + 1}页的内容？';
    }
    if (prompt != task.question) return '再看“${task.word}”所在的这句话，用自己的话讲讲你读懂了什么？';
    if (prompt.contains('What can you do all by yourself')) {
      return 'by myself 表示自己做。你能独立完成什么事？试着用 I can 开头。';
    }
    if (prompt.contains('Can you read') || prompt.contains('Can you say')) {
      return '注意“${task.word}”这个词，跟我读。${task.sentence}';
    }
    if (task.shortAnswer == null) {
      return '找到“${task.word}”所在的这句话，能用自己的话说说它讲了什么吗？';
    }
    return _question(prompt, task.pageIndex);
  }

  static String quiz(BookCheck task) =>
      task.questionZh ?? _question(task.question, task.pageIndex);
  static String _question(String prompt, int page) {
    final RegExpMatch? location = RegExp(
      r'^Page (\d+), sentence (\d+)\. ',
    ).firstMatch(prompt);
    final String lead = location == null
        ? ''
        : '看第${location[1]}页第${location[2]}句。';
    final String q = prompt.substring(location?.end ?? 0);
    final RegExpMatch? gap = RegExp('“([^”]*___[^”]*)”').firstMatch(q);
    if (gap == null && q.contains('___')) return '$lead横线处应该填哪个词？“$q”';
    if (gap != null) return '$lead横线处应该填哪个词？“${gap[1]}”';
    final String? subject = RegExp(
      r'^(?:How (?:does|did)|What color (?:is|was)|Where (?:is|was)|Which word describes) (.+?)(?: feel)?\?$',
    ).firstMatch(q)?[1];
    final String key = subject == null ? '' : '“$subject”';
    final String text = switch (q) {
      'What do I see?' => '书里的“我”看到了什么？',
      'What do we see?' => '书里的“我们”看到了什么？',
      'What do I have?' => '书里的“我”有什么？',
      'What do I like?' => '书里的“我”喜欢什么？',
      'What is this?' ||
      'What is named here?' ||
      'What should we look at?' => '这一页介绍了什么？',
      String s when s.startsWith('How many ') && s.split(' ').length > 3 =>
        '书里提到的“${s.split(' ')[2]}”有多少？',
      String s when s.startsWith('What color ') => '书里说$key是什么颜色的？',
      String s when s.startsWith('Where ') => '书里的$key在哪里？',
      String s when s.startsWith('How ') && s.endsWith(' feel?') =>
        '这里的$key是什么感受？',
      String s when s.startsWith('Which word describes ') => '原文用哪个词来形容$key？',
      String s when s.startsWith('Who or what ') && s.length > 13 =>
        '“${s.substring(12, s.length - 1)}”这个动作是谁做的？',
      String s when s.startsWith('Can ') =>
        '读一读“${s.substring(0, s.length - 1)}”，书里说能做到吗？',
      String s
          when s.contains('without help') ||
              s.contains('Which action') ||
              s.contains('What do I do') ||
              s.contains('Which word on this page') =>
        '第${page + 1}页里，“我”独立完成了什么动作？',
      _ => '请看第${page + 1}页，哪一项和原文相符？',
    };
    return '$lead$text';
  }

  static String hint(BookPrompt task) {
    if (task.teaching != null) return task.teaching!.hintZh;
    final String q = task.question;
    if (q.contains('How many ')) return '先找到“${task.word}”，再看看前面表示数量的词。';
    if (q.contains('Where ')) return '找一找地点前面表示位置的词。';
    if (q.contains('without help')) return 'by myself 表示自己做。找找 I 后面的动作词。';
    if (q.contains('Can you read') || q.contains('Can you say')) {
      return '找到“${task.word}”，先跟读这一小段。${task.sentence.split(' ').take(3).join(' ')}';
    }
    if (q.contains('Can ')) return '找找表示能或不能的词，注意有没有否定。';
    if (q.contains(' feel?') ||
        q.contains('What color ') ||
        q.contains('Which word describes')) {
      return '注意 is 或 was 后面的形容词，它告诉我们是什么样的。';
    }
    return '先看第${task.pageIndex + 1}页，只说一个关键词也可以。';
  }

  /// Only accept a complete, unambiguous short response, never a substring.
  static bool matches(String raw, String answer) {
    final String word = answer.toLowerCase();
    if (raw == word) return true;
    if (!_zh.hasMatch(raw)) return false;
    final String value = raw.replaceFirst(RegExp('^(?:我选|答案是|是)'), '').trim();
    final int count = int.tryParse(word) ?? _counts.indexOf(word);
    if (count >= 0 && count < _numbers.length) {
      return value.replaceFirst(RegExp(r'[只个本条辆]$'), '').replaceAll('两', '二') ==
          _numbers[count];
    }
    if (word == 'yes' && const <String>['可以', '能做到', '会'].contains(value)) {
      return true;
    }
    if (word == 'no' && const <String>['不可以', '不能做到', '不会'].contains(value)) {
      return true;
    }
    final String? meaning = _meaning[word];
    return meaning != null &&
        (value == meaning ||
            value == '$meaning色' ||
            value == '$meaning的' ||
            value == '$meaning色的');
  }

  static int? choice(String text, BookCheck task, List<int> shown) {
    final RegExpMatch? ordinal = RegExp(
      r'^(?:我选|选)?第([一二三四])(?:个|项)?$',
    ).firstMatch(text);
    if (ordinal != null) {
      final int position = '一二三四'.indexOf(ordinal[1]!);
      return position < shown.length ? shown[position] : null;
    }
    final List<int> candidates = <int>[
      for (final int i in shown)
        if (matches(text, task.options[i])) i,
    ];
    return candidates.length == 1 ? candidates.single : null;
  }
}
