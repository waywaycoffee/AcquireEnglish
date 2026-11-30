import 'word_guard_models.dart';

/// Live monster on the center lane (0 = portal, 1 = barrier).
class WordGuardMonster {
  WordGuardMonster({
    required this.id,
    required this.card,
    this.progress = 0.08,
    this.hp = 1,
    this.maxHp = 1,
    this.speed = 0.045,
    this.answered = false,
  });

  final String id;
  final WordGuardCard card;
  double progress;
  int hp;
  final int maxHp;
  double speed;
  bool answered;

  bool get dead => hp <= 0;
}

class WordGuardProjectile {
  WordGuardProjectile({
    required this.id,
    required this.fromLeft,
    required this.targetId,
    this.t = 0,
    this.power = 1,
    this.emoji = '🔥',
  });

  final String id;
  final bool fromLeft;
  final String targetId;
  double t;
  final int power;
  final String emoji;
}
