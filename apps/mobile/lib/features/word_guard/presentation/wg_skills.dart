import 'dart:math';

import 'package:flutter/material.dart';

import '../domain/word_guard_assets.dart';
import '../domain/word_guard_collectibles.dart';

/// 战斗中可选的主动技能。
///
/// 数值全部由宠物属性推导（攻击 / 生命 / 护甲），所以养宠越强，同一张技能卡也越强。
enum WgSkillId {
  frostNova,
  chainBolt,
  meteor,
  healPulse,
  guardShield,
  rapidFire,
  wordBurst,
  thornRing,
}

class WgSkillDef {
  const WgSkillDef({
    required this.id,
    required this.name,
    required this.icon,
    this.art,
    required this.cooldown,
    required this.blurb,
    required this.color,
  });

  final WgSkillId id;
  final String name;
  final IconData icon;

  /// 有插画时优先用插画（目前只有雷电球一张），没有就退回 Material 图标。
  final String? art;
  final double cooldown;
  final String blurb;
  final Color color;
}

const List<WgSkillDef> kWgSkills = <WgSkillDef>[
  WgSkillDef(
    id: WgSkillId.frostNova,
    name: '霜环',
    icon: Icons.ac_unit_rounded,
    cooldown: 8,
    blurb: '全场敌人减速 55%，并受一次霜伤',
    color: Color(0xFF6FC3F7),
  ),
  WgSkillDef(
    id: WgSkillId.chainBolt,
    name: '连锁电',
    icon: Icons.bolt_rounded,
    art: WordGuardAssets.iconThunderOrb,
    cooldown: 7,
    blurb: '打向最靠前的敌人，并向附近 3 个弹跳',
    color: Color(0xFFFFD166),
  ),
  WgSkillDef(
    id: WgSkillId.meteor,
    name: '落星',
    icon: Icons.brightness_7_rounded,
    cooldown: 13,
    blurb: '在敌群最密处砸一颗，范围重击',
    color: Color(0xFFFF8A5B),
  ),
  WgSkillDef(
    id: WgSkillId.healPulse,
    name: '回春',
    icon: Icons.spa_rounded,
    cooldown: 14,
    blurb: '按最大生命的比例修补屏障',
    color: Color(0xFF7ED99A),
  ),
  WgSkillDef(
    id: WgSkillId.guardShield,
    name: '硬壳',
    icon: Icons.shield_rounded,
    cooldown: 12,
    blurb: '护甲越高，免伤时间越长',
    color: Color(0xFF9FB3C8),
  ),
  WgSkillDef(
    id: WgSkillId.rapidFire,
    name: '连珠',
    icon: Icons.speed_rounded,
    cooldown: 11,
    blurb: '短时间射速翻倍，伤害随攻击提升',
    color: Color(0xFFFFC23C),
  ),
  WgSkillDef(
    id: WgSkillId.wordBurst,
    name: '词爆',
    icon: Icons.flare_rounded,
    cooldown: 18,
    blurb: '全屏震荡，按攻击结算',
    color: Color(0xFFF0663F),
  ),
  WgSkillDef(
    id: WgSkillId.thornRing,
    name: '刺环',
    icon: Icons.blur_circular_rounded,
    cooldown: 10,
    blurb: '在宠物脚下布一圈刺，接触即伤',
    color: Color(0xFFE86FA6),
  ),
];

WgSkillDef skillDef(WgSkillId id) =>
    kWgSkills.firstWhere((WgSkillDef s) => s.id == id);

/// 一张技能卡的当前状态。
class WgSkillSlot {
  WgSkillSlot({required this.id, this.level = 1, this.readyAt = 0});

  final WgSkillId id;
  int level;

  /// 可再次释放的时间戳（秒，战斗内累计时间）。
  double readyAt;

  WgSkillDef get def => skillDef(id);

  bool ready(double now) => now >= readyAt;

  double progress(double now) {
    final double cd = def.cooldown;
    if (now >= readyAt) return 1;
    final double left = readyAt - now;
    return ((cd - left) / cd).clamp(0.0, 1.0);
  }
}

/// 技能效果的实际数值。等级每级 +45%，并按宠物属性放大。
class WgSkillPower {
  const WgSkillPower({
    required this.damage,
    required this.heal,
    required this.duration,
    required this.slow,
    required this.targets,
  });

  final int damage;
  final int heal;
  final double duration;
  final double slow;
  final int targets;
}

WgSkillPower skillPower(WgSkillId id, int level, WordGuardCombatProfile p) {
  final double lv = 1 + (level - 1) * 0.45;
  final double atk = p.atk.toDouble();
  final double hp = p.hp.toDouble();
  final double armor = p.armor.toDouble();
  return switch (id) {
    WgSkillId.frostNova => WgSkillPower(
      damage: (atk * 0.9 * lv).round().clamp(4, 99999),
      heal: 0,
      duration: 2.4 * lv,
      slow: 0.55,
      targets: 99,
    ),
    WgSkillId.chainBolt => WgSkillPower(
      damage: (atk * 1.5 * lv).round().clamp(6, 99999),
      heal: 0,
      duration: 0,
      slow: 0,
      targets: 3 + level,
    ),
    WgSkillId.meteor => WgSkillPower(
      damage: (atk * 2.8 * lv).round().clamp(10, 99999),
      heal: 0,
      duration: 0,
      slow: 0,
      targets: 99,
    ),
    WgSkillId.healPulse => WgSkillPower(
      damage: 0,
      heal: (hp * 0.18 * lv).round().clamp(2, 60),
      duration: 0,
      slow: 0,
      targets: 1,
    ),
    WgSkillId.guardShield => WgSkillPower(
      damage: 0,
      heal: 0,
      duration: (1.6 + armor / 22).clamp(1.6, 5.0),
      slow: 0,
      targets: 1,
    ),
    WgSkillId.rapidFire => WgSkillPower(
      damage: (atk * 0.55 * lv).round().clamp(3, 9999),
      heal: 0,
      duration: 4.0 + level,
      slow: 0,
      targets: 1,
    ),
    WgSkillId.wordBurst => WgSkillPower(
      damage: (atk * 2.2 * lv).round().clamp(8, 99999),
      heal: 0,
      duration: 0,
      slow: 0,
      targets: 99,
    ),
    WgSkillId.thornRing => WgSkillPower(
      damage: (atk * 0.7 * lv).round().clamp(3, 9999),
      heal: 0,
      duration: 3 + level * 0.5,
      slow: 0,
      targets: 99,
    ),
  };
}

/// 一次三选一：三张候选，每张要么是新技能，要么是已有技能升级。
class WgSkillChoice {
  const WgSkillChoice({
    required this.id,
    required this.level,
    required this.isUpgrade,
  });

  final WgSkillId id;

  /// 选中后技能会变成的等级。
  final int level;
  final bool isUpgrade;

  String get title {
    final WgSkillDef d = skillDef(id);
    return isUpgrade ? '${d.name}  Lv.$level' : d.name;
  }

  String get subtitle {
    final WgSkillDef d = skillDef(id);
    return isUpgrade ? '强化：${d.blurb}' : d.blurb;
  }
}

/// 抽三张：优先给未拥有的技能；技能槽满了就只给升级。
List<WgSkillChoice> rollSkillChoices({
  required List<WgSkillSlot> owned,
  required Random rng,
  int maxSlots = 4,
}) {
  final Set<WgSkillId> have = <WgSkillId>{
    for (final WgSkillSlot s in owned) s.id,
  };
  final List<WgSkillId> fresh = <WgSkillId>[
    for (final WgSkillDef d in kWgSkills)
      if (!have.contains(d.id)) d.id,
  ]..shuffle(rng);
  final List<WgSkillChoice> out = <WgSkillChoice>[];

  if (owned.length < maxSlots) {
    for (final WgSkillId id in fresh.take(3)) {
      out.add(WgSkillChoice(id: id, level: 1, isUpgrade: false));
    }
  }

  if (out.length < 3) {
    final List<WgSkillSlot> upgradable = <WgSkillSlot>[
      for (final WgSkillSlot s in owned)
        if (s.level < 3) s,
    ]..shuffle(rng);
    for (final WgSkillSlot s in upgradable) {
      if (out.length >= 3) break;
      if (out.any((WgSkillChoice c) => c.id == s.id)) continue;
      out.add(WgSkillChoice(id: s.id, level: s.level + 1, isUpgrade: true));
    }
  }

  // 兜底：全满级时给一次回血，避免出现空面板。
  while (out.length < 3) {
    out.add(
      WgSkillChoice(
        id: WgSkillId.healPulse,
        level: owned
            .firstWhere(
              (WgSkillSlot s) => s.id == WgSkillId.healPulse,
              orElse: () => WgSkillSlot(id: WgSkillId.healPulse),
            )
            .level,
        isUpgrade: true,
      ),
    );
  }
  return out.take(3).toList(growable: false);
}

enum ForestCombo {
  iceBolt(WgSkillId.frostNova, WgSkillId.chainBolt, '冰雷传导', '连锁多传 2 次并减速'),
  shatter(WgSkillId.frostNova, WgSkillId.meteor, '冰晶爆裂', '陨星对减速目标伤害翻倍'),
  shower(WgSkillId.meteor, WgSkillId.rapidFire, '流星雨', '陨星触发 3 秒连珠'),
  thorns(WgSkillId.guardShield, WgSkillId.thornRing, '荆棘壁垒', '护盾同时触发荆棘'),
  life(WgSkillId.healPulse, WgSkillId.guardShield, '生命守护', '治疗附带 3 秒护盾'),
  letters(WgSkillId.wordBurst, WgSkillId.chainBolt, '字母风暴', '爆发刷新连锁电'),
  flood(WgSkillId.wordBurst, WgSkillId.rapidFire, '单词洪流', '连珠中爆发增强 50%');

  const ForestCombo(this.a, this.b, this.title, this.effect);
  final WgSkillId a, b;
  final String title, effect;
  bool paired(Iterable<WgSkillId> ids) => ids.contains(a) && ids.contains(b);
  bool triggers(WgSkillId id) =>
      id ==
      switch (this) {
        ForestCombo.iceBolt => b,
        ForestCombo.shatter => b,
        _ => a,
      };
}
