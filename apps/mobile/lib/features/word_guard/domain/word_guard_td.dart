import 'word_guard_models.dart';

/// 怪物机制：与 stage-table 的 enemyPool 词条一一对应。
enum WordGuardMonsterKind { slime, flyer, shield, split, heal, summon, boss }

/// Live monster on the center lane (0 = portal, 1 = barrier).
class WordGuardMonster {
  WordGuardMonster({
    required this.id,
    required this.card,
    this.kind = WordGuardMonsterKind.slime,
    this.progress = 0.08,
    this.hp = 1,
    this.maxHp = 1,
    this.speed = 0.045,
    this.answered = false,
    this.age = 0,
    this.marked = false,
  });

  final String id;
  final WordGuardCard card;
  final WordGuardMonsterKind kind;
  double progress;
  int hp;
  final int maxHp;
  double speed;
  bool answered;

  /// 标记怪：铭牌挂着本局要记的单词，击杀时朗读并收成词卡。
  final bool marked;

  /// 出场后的存活秒数，给 heal / summon 计时用。
  double age;

  bool get dead => hp <= 0;

  bool get isBoss => kind == WordGuardMonsterKind.boss;

  /// 护甲怪在半血以上吃一半伤害。
  bool get shielded =>
      kind == WordGuardMonsterKind.shield && hp > maxHp * 0.5;

  /// 飞行怪只受宠物齐射的一半伤害（答题强击不受影响）。
  bool get flying => kind == WordGuardMonsterKind.flyer;

  void damage(int raw, {bool ability = false}) {
    int taken = raw;
    if (shielded) taken = (taken * 0.5).ceil();
    if (flying && !ability) taken = (taken * 0.5).ceil();
    hp -= taken.clamp(1, raw);
  }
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
