import '../domain/boss_speak_loop.dart';

/// 判题入口。线上走伴读接口（语义 + 形式两级），离线跑本地兜底。
abstract class BossSpeakJudge {
  Future<BossGrade> grade(BossSpeakTurn turn, String answer);
}

/// 本地兜底判题：够用、可解释、零延迟。
///
/// 只判三件事：是不是说中文、和规范句的 token 相似度、目标词有没有用上。
/// 真正的「地道不地道」交给伴读接口，本地不假装能判。
class LocalBossSpeakJudge implements BossSpeakJudge {
  const LocalBossSpeakJudge();

  static final RegExp _chinese = RegExp(r'[\u4e00-\u9fff]');

  @override
  Future<BossGrade> grade(BossSpeakTurn turn, String answer) async {
    final String text = answer.trim();
    if (text.isEmpty) {
      return const BossGrade(meaning: BossMeaning.wrong, form: BossForm.heavyError);
    }
    if (_chinese.hasMatch(text)) {
      return BossGrade.chinese(meaningOk: false);
    }
    final double sim = _similarity(text, turn.modelSentence);
    final bool usedWord = turn.targetWord.isEmpty ||
        _normalize(text).contains(_normalize(turn.targetWord));
    if (sim >= 0.9 && usedWord) {
      return const BossGrade(meaning: BossMeaning.correct, form: BossForm.ok);
    }
    if (sim >= 0.55) {
      return BossGrade(
        meaning: BossMeaning.correct,
        form: BossForm.minorError,
        errorTags: const <String>['form_off'],
        corrected: turn.modelSentence,
      );
    }
    if (usedWord) {
      return BossGrade(
        meaning: BossMeaning.partial,
        form: BossForm.heavyError,
        errorTags: const <String>['structure_wrong'],
      );
    }
    return const BossGrade(meaning: BossMeaning.wrong, form: BossForm.heavyError);
  }

  static String _normalize(String input) {
    return input
        .toLowerCase()
        .replaceAll(RegExp(r"[^a-z0-9' ]+"), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static double _similarity(String a, String b) {
    final List<String> ta = _normalize(a).split(' ')..removeWhere((String t) => t.isEmpty);
    final List<String> tb = _normalize(b).split(' ')..removeWhere((String t) => t.isEmpty);
    if (ta.isEmpty && tb.isEmpty) return 1;
    if (ta.isEmpty || tb.isEmpty) return 0;
    final Map<String, int> pool = <String, int>{};
    for (final String t in tb) {
      pool[t] = (pool[t] ?? 0) + 1;
    }
    int hit = 0;
    for (final String t in ta) {
      final int left = pool[t] ?? 0;
      if (left > 0) {
        hit++;
        pool[t] = left - 1;
      }
    }
    return hit / (ta.length > tb.length ? ta.length : tb.length);
  }
}
