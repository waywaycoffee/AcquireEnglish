import '../../phrases/presentation/phrase_book_provider.dart';
import '../../word_guard/domain/word_guard_models.dart';
import '../domain/boss_speak_loop.dart';

/// 把「今天学过的」语块 / 单词转成 Boss 中译英的一轮题目。
///
/// 出题优先级（越靠前越贴近当天学习）：
/// 1. 语块库里的 [today] 条目（英文 + 中文都在，直接就是一句地道表达）；
/// 2. 语块库里到期复习的条目；
/// 3. 当前塔防牌组里的词（用模板兜底，保证永远有题可出）。
class BossTurnBuilder {
  const BossTurnBuilder();

  /// 从语块库出题；抽不到返回 null。
  BossSpeakTurn? fromPhrases(
    List<PhraseEntry> phrases, {
    required int wave,
    Set<String> excludeIds = const <String>{},
  }) {
    final List<PhraseEntry> usable = phrases
        .where((PhraseEntry p) => _usable(p) && !excludeIds.contains(p.id))
        .toList(growable: false);
    if (usable.isEmpty) return null;

    final List<PhraseEntry> today =
        usable.where((PhraseEntry p) => p.today).toList(growable: false);
    final List<PhraseEntry> due =
        usable.where((PhraseEntry p) => p.isDue()).toList(growable: false);
    final List<PhraseEntry> pool = today.isNotEmpty
        ? today
        : (due.isNotEmpty ? due : usable);

    // 每次波次换一条，避免同一局反复同一句。
    final PhraseEntry pick = pool[(wave - 1) % pool.length];
    return BossSpeakTurn(
      turnId: 'boss-w$wave-${pick.id}',
      promptZh: 'Boss 冲过来了！用今天学的语块说出这句的中文意思对应的英文：\n「${pick.chinese}」',
      modelSentence: pick.english,
      targetWord: _longestWord(pick.english),
      hintCue: _hintCue(pick.english),
      keyPhrases: <String>[pick.english],
    );
  }

  /// 牌组兜底：没有语块库时用当前单词造一个最小可练的句子。
  BossSpeakTurn? fromCard(WordGuardCard? card, {required int wave}) {
    if (card == null) return null;
    final String lemma = card.lemma.trim();
    if (lemma.isEmpty) return null;
    final String gloss = card.gloss.trim();
    return BossSpeakTurn(
      turnId: 'boss-w$wave-word-$lemma',
      promptZh: gloss.isEmpty
          ? 'Boss 冲过来了！用今天学的 “$lemma” 造一句英文，说出你的想法。'
          : 'Boss 冲过来了！用今天学的 “$lemma”（$gloss）说一句英文，说出你的想法。',
      modelSentence: 'I think $lemma is worth remembering.',
      targetWord: lemma,
      hintCue: 'I think + $lemma + is worth remembering',
      keyPhrases: <String>[lemma],
    );
  }

  static bool _usable(PhraseEntry p) {
    if (p.archived) return false;
    final String en = p.english.trim();
    final String zh = p.chinese.trim();
    if (en.isEmpty || zh.isEmpty) return false;
    final int words = en.split(RegExp(r'\s+')).length;
    return words >= 2 && words <= 18;
  }

  static String _longestWord(String sentence) {
    final List<String> tokens = sentence
        .split(RegExp(r"[^A-Za-z']+"))
        .where((String t) => t.length >= 3)
        .toList(growable: false);
    if (tokens.isEmpty) return '';
    tokens.sort((String a, String b) => b.length.compareTo(a.length));
    return tokens.first.toLowerCase();
  }

  /// 提示只给结构线索：首词 + 动词位置，不给整句。
  static String _hintCue(String sentence) {
    final List<String> tokens = sentence
        .split(RegExp(r'\s+'))
        .where((String t) => t.trim().isNotEmpty)
        .toList(growable: false);
    if (tokens.isEmpty) return '';
    if (tokens.length <= 2) return tokens.join(' ');
    return '${tokens.first} … ${tokens[tokens.length - 1]}（${tokens.length} 个词）';
  }
}
