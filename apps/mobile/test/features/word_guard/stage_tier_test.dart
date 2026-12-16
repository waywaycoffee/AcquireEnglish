import 'package:common_learn_english/features/word_guard/domain/wg_stage_tier.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('星级的三个条件互相独立', () {
    // 没通关不给星。
    expect(
      WgStarRules.starsFor(
        cleared: false,
        barrierHp: 100,
        barrierMax: 100,
        leaks: 0,
        asked: 10,
        correct: 10,
      ),
      0,
    );
    // 通关且不漏怪 → 3 星，即使屏障只剩 50%。
    expect(
      WgStarRules.starsFor(
        cleared: true,
        barrierHp: 50,
        barrierMax: 100,
        leaks: 0,
        asked: 0,
        correct: 0,
      ),
      3,
    );
    // 漏了怪但正确率 ≥ 90%（至少 5 题）→ 3 星。
    expect(
      WgStarRules.starsFor(
        cleared: true,
        barrierHp: 60,
        barrierMax: 100,
        leaks: 2,
        asked: 10,
        correct: 9,
      ),
      3,
    );
    // 作答太少时 1/1 不算正确率达标。
    expect(
      WgStarRules.starsFor(
        cleared: true,
        barrierHp: 80,
        barrierMax: 100,
        leaks: 1,
        asked: 1,
        correct: 1,
      ),
      2,
    );
    // 有漏怪、屏障 ≥ 70% → 2 星。
    expect(
      WgStarRules.starsFor(
        cleared: true,
        barrierHp: 70,
        barrierMax: 100,
        leaks: 1,
        asked: 8,
        correct: 4,
      ),
      2,
    );
    // 漏怪多且屏障低于 70% → 1 星。
    expect(
      WgStarRules.starsFor(
        cleared: true,
        barrierHp: 69,
        barrierMax: 100,
        leaks: 3,
        asked: 8,
        correct: 4,
      ),
      1,
    );
  });

  test('档位解锁与存档键', () {
    expect(
      wgTierUnlocked(
        tier: WgStageTier.normal,
        normalStars: 0,
        hardStars: 0,
      ),
      isTrue,
    );
    expect(
      wgTierUnlocked(
        tier: WgStageTier.hard,
        normalStars: 2,
        hardStars: 3,
      ),
      isFalse,
    );
    expect(
      wgTierUnlocked(
        tier: WgStageTier.hard,
        normalStars: 3,
        hardStars: 0,
      ),
      isTrue,
    );
    expect(
      wgTierUnlocked(
        tier: WgStageTier.nightmare,
        normalStars: 3,
        hardStars: 2,
      ),
      isFalse,
    );
    expect(WgStageTier.normal.starKeyFor('stage_1'), 'stage_1');
    expect(WgStageTier.hard.starKeyFor('stage_1'), 'stage_1@hard');
    expect(WgStageTier.nightmare.starKeyFor('stage_1'), 'stage_1@nightmare');
  });

  test('高难度严格更强', () {
    final WgTierRules n = rulesOfTier(WgStageTier.normal);
    final WgTierRules h = rulesOfTier(WgStageTier.hard);
    final WgTierRules x = rulesOfTier(WgStageTier.nightmare);
    expect(h.hpMul, greaterThan(n.hpMul));
    expect(x.hpMul, greaterThan(h.hpMul));
    expect(h.speedMul, greaterThan(n.speedMul));
    expect(h.spawnMul, lessThan(n.spawnMul));
    expect(h.leakMul, greaterThan(n.leakMul));
    expect(x.barrierMul, lessThan(h.barrierMul));
  });

  test('前五关漏怪扣血更轻', () {
    expect(WgLeakRules.baseDamage(boss: false, stageId: 1), 6);
    expect(WgLeakRules.baseDamage(boss: false, stageId: 5), 6);
    expect(WgLeakRules.baseDamage(boss: false, stageId: 6), 8);
    expect(WgLeakRules.baseDamage(boss: true, stageId: 5), 20);
    expect(WgLeakRules.baseDamage(boss: true, stageId: 6), 28);
  });
}
