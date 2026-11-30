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
  });

  final String id;
  final bool fromLeft;
  final String targetId;
  double t;
  final int power;
}

enum WordGuardPetStage { base, evolved, ultimate }

WordGuardPetStage stageForStreak(int streak) {
  if (streak >= 6) return WordGuardPetStage.ultimate;
  if (streak >= 3) return WordGuardPetStage.evolved;
  return WordGuardPetStage.base;
}

int damageForStage(WordGuardPetStage stage) {
  return switch (stage) {
    WordGuardPetStage.base => 1,
    WordGuardPetStage.evolved => 2,
    WordGuardPetStage.ultimate => 3,
  };
}
