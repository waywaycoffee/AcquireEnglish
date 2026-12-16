// 关卡难度档位与星级判定。
//
// 30 关的地图与敌人配置不变，同一关用三档参数拉开难度：
//   普通 → 通关得 3 星解锁「困难」→ 困难得 3 星解锁「噩梦」。
// 星级的三个条件互相独立，满足其一即可往上加星：
//   ★   通关
//   ★★  屏障剩余 ≥ 70%
//   ★★★ 全程不漏怪，或答题正确率 ≥ 90%（至少作答 5 题）

enum WgStageTier { normal, hard, nightmare }

extension WgStageTierX on WgStageTier {
  String get label => switch (this) {
    WgStageTier.normal => '普通',
    WgStageTier.hard => '困难',
    WgStageTier.nightmare => '噩梦',
  };

  String get badge => switch (this) {
    WgStageTier.normal => '',
    WgStageTier.hard => '困',
    WgStageTier.nightmare => '噩',
  };

  /// 同一天关卡在三档下的存档键：普通沿用原键，兼容老存档。
  String starKeyFor(String stageKey) =>
      this == WgStageTier.normal ? stageKey : '$stageKey@${name}';
}

class WgTierRules {
  const WgTierRules({
    required this.hpMul,
    required this.speedMul,
    required this.spawnMul,
    required this.extraPerWave,
    required this.leakMul,
    required this.barrierMul,
  });

  /// 怪物血量倍率。
  final double hpMul;

  /// 怪物移动速度倍率。
  final double speedMul;

  /// 出怪间隔倍率（越小出得越密）。
  final double spawnMul;

  /// 每波额外多出的怪数。
  final int extraPerWave;

  /// 漏怪时扣屏障的倍率。
  final double leakMul;

  /// 屏障上限倍率（噩梦更薄）。
  final double barrierMul;
}

const Map<WgStageTier, WgTierRules> kWgTierRules = <WgStageTier, WgTierRules>{
  WgStageTier.normal: WgTierRules(
    hpMul: 1.0,
    speedMul: 1.0,
    spawnMul: 1.0,
    extraPerWave: 0,
    leakMul: 1.0,
    barrierMul: 1.0,
  ),
  // 困难/噩梦的倍率按 Codex 评审调低：高难度主要靠操作与单词掌握度拉开，
  // 避免多项数值叠乘后单位时间输出需求暴涨（原噩梦约普通 2.71 倍，现约 2.05 倍）。
  WgStageTier.hard: WgTierRules(
    hpMul: 1.3,
    speedMul: 1.1,
    spawnMul: 0.9,
    extraPerWave: 2,
    leakMul: 1.25,
    barrierMul: 1.0,
  ),
  WgStageTier.nightmare: WgTierRules(
    hpMul: 1.7,
    speedMul: 1.2,
    spawnMul: 0.8,
    extraPerWave: 4,
    leakMul: 1.5,
    barrierMul: 0.8,
  ),
};

/// 前五关（新手期）漏怪扣血更轻：普通怪 6、首领 20；其后为 8 / 28。
class WgLeakRules {
  const WgLeakRules._();

  static const int earlyStageMaxId = 5;

  static int baseDamage({required bool boss, required int stageId}) {
    final bool early = stageId <= earlyStageMaxId;
    if (boss) return early ? 20 : 28;
    return early ? 6 : 8;
  }
}

WgTierRules rulesOfTier(WgStageTier tier) =>
    kWgTierRules[tier] ?? kWgTierRules[WgStageTier.normal]!;

class WgStarRules {
  const WgStarRules._();

  /// 三星要求的答题正确率。
  static const double accurateRatio = 0.9;

  /// 计算正确率时至少要有这么多次作答，避免 1/1 就白拿三星。
  static const int minAnswersForAccuracy = 5;

  static int starsFor({
    required bool cleared,
    required int barrierHp,
    required int barrierMax,
    required int leaks,
    required int asked,
    required int correct,
  }) {
    if (!cleared) return 0;
    final bool noLeak = leaks == 0;
    final bool accurate =
        asked >= minAnswersForAccuracy && correct / asked >= accurateRatio;
    if (noLeak || accurate) return 3;
    final double ratio = barrierMax <= 0 ? 0 : barrierHp / barrierMax;
    if (ratio >= 0.7) return 2;
    return 1;
  }

  static String get summary => '★ 通关 · ★★ 屏障≥70% · ★★★ 不漏怪或答题正确率≥90%';
}

/// 档位解锁：困难需要该关普通 3 星，噩梦需要该关困难 3 星。
bool wgTierUnlocked({
  required WgStageTier tier,
  required int normalStars,
  required int hardStars,
}) => switch (tier) {
  WgStageTier.normal => true,
  WgStageTier.hard => normalStars >= 3,
  WgStageTier.nightmare => hardStars >= 3,
};