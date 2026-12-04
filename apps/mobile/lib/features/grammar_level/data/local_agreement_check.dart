/// 本地即时检查：短语法点内的主谓一致提示。
///
/// 为什么不用 Harper WASM：harper.js 的 wasm 单文件约 20 MB（实测 3.2.0：
/// harper_wasm_bg.wasm 20,624,501 字节），打进移动端安装包成本过高，且 Flutter
/// 侧需要额外的 JS/WASM 运行时（flutter_js 不支持 WASM）。
/// 所以移动端用这份 <50KB 的规则做"打字即提示"，Harper 放在服务端做二次校验：
/// 提交时由后端 lint 合并结果，权威判分始终在服务端。
///
/// 规则刻意保守：只处理能确定主语数的结构，宁可漏报，不误报。
library;

class AgreementIssue {
  const AgreementIssue({
    required this.start,
    required this.end,
    required this.word,
    required this.message,
    required this.suggestion,
  });

  final int start;
  final int end;
  final String word;
  final String message;
  final String suggestion;
}

class AgreementChecker {
  AgreementChecker._();

  static const Set<String> _singularPronouns = <String>{
    'he', 'she', 'it', 'this', 'that', 'everyone', 'everybody', 'someone',
    'somebody', 'nobody', 'each',
  };
  static const Set<String> _pluralPronouns = <String>{'they', 'we', 'i', 'you'};
  static const Set<String> _adverbs = <String>{
    'always', 'usually', 'often', 'sometimes', 'never', 'also', 'still', 'just',
    'really', 'already', 'seldom', 'rarely', 'normally', 'generally',
  };
  static const Set<String> _determiners = <String>{
    'a', 'an', 'the', 'this', 'that', 'these', 'those', 'my', 'your', 'his',
    'her', 'its', 'our', 'their', 'each', 'every', 'some', 'many',
  };
  static const Set<String> _aux = <String>{
    'do', 'does', 'did', "don't", "doesn't", "didn't", 'can', 'could', 'will',
    'would', 'shall', 'should', 'may', 'might', 'must', 'to', 'am', 'is', 'are',
    'was', 'were',
  };
  static const Set<String> _baseVerbs = <String>{
    'go', 'get', 'take', 'like', 'watch', 'play', 'study', 'work', 'live',
    'eat', 'drink', 'run', 'walk', 'write', 'speak', 'see', 'look', 'want',
    'need', 'know', 'think', 'help', 'make', 'come', 'give', 'find', 'use',
    'open', 'close', 'start', 'finish', 'enjoy', 'love', 'hate', 'visit',
    'buy', 'sell', 'teach', 'learn', 'sing', 'dance', 'swim', 'cook', 'clean',
    'wash', 'carry', 'try', 'fly', 'meet', 'call', 'ask', 'answer', 'tell',
    'show', 'hope', 'remember', 'forget', 'wait', 'arrive', 'leave', 'return',
    'travel', 'drive', 'ride', 'send', 'bring', 'spend', 'sit', 'stand',
    'sleep', 'wear', 'smile', 'cry', 'laugh',
  };
  static final Set<String> _thirdPerson = <String>{
    ..._baseVerbs.map((String v) => '${v}s'),
    ..._baseVerbs
        .where((String v) => v.endsWith('y'))
        .map((String v) => '${v.substring(0, v.length - 1)}ies'),
    'has', 'does', 'goes',
  };
  static const Set<String> _irregularPlural = <String>{
    'children', 'people', 'men', 'women', 'feet', 'teeth', 'mice',
  };

  static String _third(String base) {
    if (base.endsWith('s') ||
        base.endsWith('x') ||
        base.endsWith('z') ||
        base.endsWith('ch') ||
        base.endsWith('sh') ||
        base.endsWith('o')) {
      return '${base}es';
    }
    if (base.endsWith('y') && base.length > 1 && !'aeiou'.contains(base[base.length - 2])) {
      return '${base.substring(0, base.length - 1)}ies';
    }
    return '${base}s';
  }

  static bool _isPluralNoun(String w) =>
      _irregularPlural.contains(w) ||
      (w.endsWith('s') && !w.endsWith('ss') && !w.endsWith('us') && !w.endsWith('is'));

  /// 返回问题列表；空表示没把握或没问题。
  static List<AgreementIssue> check(String text) {
    final List<AgreementIssue> issues = <AgreementIssue>[];
    final List<RegExpMatch> words = RegExp(r"[A-Za-z']+").allMatches(text).toList();

    for (int i = 1; i < words.length; i++) {
      final String word = words[i][0]!.toLowerCase();
      final String prev = words[i - 1][0]!.toLowerCase();

      final bool candidate = _baseVerbs.contains(word) ||
          _thirdPerson.contains(word) ||
          <String>{'is', 'are', 'was', 'were', 'have', 'has', 'do', 'does', "don't", "doesn't"}
              .contains(word);
      if (!candidate) continue;
      if (_aux.contains(prev)) continue;
      if (_determiners.contains(prev)) continue; // "the answer" 是名词
      if (word.endsWith('ed') && !_baseVerbs.contains(word)) continue;

      // 往前 3 个词内有助动词（Does he go?）就不判
      bool inverted = false;
      for (int k = i - 1; k >= i - 3 && k >= 0; k--) {
        if (_aux.contains(words[k][0]!.toLowerCase())) {
          inverted = true;
          break;
        }
      }
      if (inverted) continue;

      int j = i - 1;
      while (j >= 0 && _adverbs.contains(words[j][0]!.toLowerCase())) {
        j--;
      }
      if (j < 0) continue;
      final String subj = words[j][0]!.toLowerCase();

      String? number;
      if (_singularPronouns.contains(subj)) number = 'sg';
      else if (_pluralPronouns.contains(subj)) number = 'pl';
      else if (_isPluralNoun(subj)) number = 'pl';
      else if (!_determiners.contains(subj) && !_aux.contains(subj)) number = 'sg';
      if (number == null) continue;

      String? suggestion;
      if (number == 'sg') {
        if (word == 'have') suggestion = 'has';
        if (word == 'do') suggestion = 'does';
        if (word == "don't") suggestion = "doesn't";
        if (word == 'are') suggestion = 'is';
        if (word == 'were') suggestion = 'was';
        if (_baseVerbs.contains(word)) suggestion = _third(word);
      } else {
        if (word == 'has') suggestion = 'have';
        if (word == 'does') suggestion = 'do';
        if (word == "doesn't") suggestion = "don't";
        if (word == 'is') suggestion = 'are';
        if (word == 'was') suggestion = 'were';
        if (_thirdPerson.contains(word)) {
          if (word.endsWith('ies')) {
            suggestion = '${word.substring(0, word.length - 3)}y';
          } else if (word.endsWith('es')) {
            suggestion = word.substring(0, word.length - 2);
          } else if (word.endsWith('s')) {
            suggestion = word.substring(0, word.length - 1);
          }
        }
      }
      if (suggestion == null || suggestion == word) continue;

      issues.add(AgreementIssue(
        start: words[i].start,
        end: words[i].end,
        word: words[i][0]!,
        message: number == 'sg' ? '主语是单数，动词要用三单形式' : '主语是复数，动词要用原形',
        suggestion: suggestion,
      ));
    }
    return issues;
  }
}
