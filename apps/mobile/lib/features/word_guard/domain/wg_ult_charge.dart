import 'dart:math';

/// 「森林觉醒」的充能与释放判定。
///
/// 答对单词只积攒能量，满 [needed] 次后停在满槽，不会自动出手。
/// 玩家手动 [tryRelease] 后能量清零，并进入冷却；冷却期间可以重新计数，
/// 但冷却结束前不能再放。减速时长与伤害都由这里给出，战斗页只负责套用。
class WgUltCharge {
  WgUltCharge({this.needed = 5, this.slowSeconds = 3, this.cooldownSeconds = 3})
    : assert(needed > 0, 'needed'),
      assert(slowSeconds > 0, 'slowSeconds'),
      assert(cooldownSeconds >= 0, 'cooldownSeconds');

  /// 充满所需的答对次数。
  final int needed;

  /// 全屏减速秒数。
  final double slowSeconds;

  /// 释放后的冷却秒数。能量同时从 0 重新计数。
  final double cooldownSeconds;

  /// 略高于词爆 1 级（攻击 ×2.2），也高于答题清屏（×1.4）。
  static const double atkFactor = 2.4;

  /// 攻击很低时仍打出一次看得见的范围伤害。
  static const int minDamage = 12;

  int charge = 0;

  /// 可再次释放的战斗时钟（秒）。0 表示还没放过。
  double cooldownUntil = 0;

  bool get full => charge >= needed;

  bool coolingDown(double now) => now < cooldownUntil;

  /// 满能量且不在冷却中。满了也不会自己变成一次释放。
  bool ready(double now) => full && !coolingDown(now);

  /// 记入 [count] 次答对。到顶后不再增加，也不释放。
  ///
  /// 返回 true 表示这一下刚好充满。
  bool noteCorrect([int count = 1]) {
    if (count <= 0 || full) return false;
    final int before = charge;
    charge = min(needed, charge + count);
    return before < needed && charge >= needed;
  }

  /// 手动释放。未满或仍在冷却时返回 null，能量保持原样。
  WgUltCast? tryRelease({
    required double now,
    required int atk,
    double atkMul = 1,
  }) {
    if (!ready(now)) return null;
    charge = 0;
    cooldownUntil = now + cooldownSeconds;
    return WgUltCast(
      slowSeconds: slowSeconds,
      damage: damageFor(atk: atk, atkMul: atkMul),
    );
  }

  /// 按钮环只表示充能。冷却不画成另一条进度，避免清零后看起来又涨满。
  double get ringProgress => (charge / needed).clamp(0.0, 1.0);

  static int damageFor({required int atk, double atkMul = 1}) {
    final num raw = atkMul.isFinite ? max(0, atkMul) : 1;
    final double mul = raw.toDouble();
    final int scaled = (max(0, atk) * atkFactor * mul).round();
    return max(minDamage, scaled);
  }
}

/// 一次「森林觉醒」要套到战场上的结果。
class WgUltCast {
  const WgUltCast({required this.slowSeconds, required this.damage});

  final double slowSeconds;
  final int damage;
}
