import 'word_guard_models.dart';

/// 固定首领两轮的词序，避免中途手动答题改变第二轮的取词位置。
class ForestBossChallenge {
  int _phase = 0;
  int _start = 0;

  int get phase => _phase;

  // Endless base health already grows with every wave.
  static double healthFactor(int stage, {required bool endless}) =>
      endless ? 8.0 : 10.0 + (stage - 1).clamp(0, 29) * 3 / 29;

  // Two perfect rounds still leave 44% for pets and active skills.
  static double quizFraction(double earned) =>
      .10 + .18 * (earned / 3).clamp(0.0, 1.0);

  // A high-damage volley cannot skip the half-health challenge.
  int remainingHp(int hp, int maxHp, int damage) {
    final floor = _phase < 2 ? maxHp ~/ 2 : 0;
    return (hp - damage).clamp(floor, hp);
  }

  List<WordGuardCard>? beginRound({
    required int hp,
    required int maxHp,
    required List<WordGuardCard> deck,
    required int nextWord,
  }) {
    if (hp <= 0 || deck.isEmpty || _phase >= 2) return null;
    if (_phase == 1 && hp * 2 > maxHp) return null;
    if (_phase == 0) _start = nextWord;
    final int offset = _start + _phase * 3;
    _phase++;
    return List<WordGuardCard>.generate(
      3,
      (int i) => deck[(offset + i) % deck.length],
    );
  }
}
