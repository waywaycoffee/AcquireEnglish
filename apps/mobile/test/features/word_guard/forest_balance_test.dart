import 'dart:math';
import 'package:common_learn_english/features/word_guard/domain/forest_team.dart';
import 'package:common_learn_english/features/word_guard/domain/word_guard_collectibles.dart';
import 'package:common_learn_english/features/word_guard/domain/word_guard_stages.dart';
import 'package:common_learn_english/features/word_guard/domain/wg_stage_tier.dart';
import 'package:flutter_test/flutter_test.dart';

// Deterministic damage budget, not a win-rate prediction. A sustained volley
// hits the nearest enemy. No gate bonuses, quiz damage, healing or skill casts.
int leaks(
  WordGuardStage stage,
  int atk,
  int wings,
  bool manual,
  WgStageTier tier,
) {
  final rules = rulesOfTier(tier);
  final echo = stage.id > 15;
  final base = (atk * .45).round();
  final dps =
      (base * (manual ? 1.2 : .5) + base * (.105 * wings + (echo ? .25 : 0))) /
      (manual ? .31 : .35);
  int missed = 0;
  for (int wave = 1; wave <= stage.waveCount; wave++) {
    final bossWave = wave == stage.waveCount;
    final hp =
        forestHp(
          attack: atk,
          wings: wings,
          stage: stage.id,
          wave: wave,
          monkey: echo,
          endless: false,
        ) *
        rules.hpMul;
    double free = 0;
    for (
      int i = 0;
      i <
          forestMobCount(wave, bossWave: bossWave, endless: false) +
              rules.extraPerWave;
      i++
    ) {
      final kind = stage.enemyPool[i % stage.enemyPool.length];
      final cost =
          hp *
          forestHealthFactor(kind) *
          switch (kind) {
            'shield' => 1.41,
            'flyer' => 1 / .6,
            'split' => 1.4,
            'summon' => 1.33,
            _ => 1.0,
          };
      final arrival = i * (bossWave ? 1.8 : .42 * rules.spawnMul);
      final deadline = arrival + 1 / ((.055 + wave * .005) * rules.speedMul);
      free = max(free, arrival) + cost / dps;
      if (free > deadline) {
        missed++;
        free = deadline;
      }
    }
  }
  return missed;
}

void main() {
  test(
    'evolution, stars and lifetime growth have bounded independent effects',
    () {
      for (final p in kWordGuardPets) {
        final bag = WordGuardCollectiblesState(
          unlockedPets: {'hamster', p.id.name},
          lifetimeCandy: 900,
          lifetimeShards: 100,
        );
        final a = bag.profileFor(p.id);
        final b = bag.copyWith(petTiers: {p.id.name: 2}).profileFor(p.id);
        final c = bag.copyWith(petTiers: {p.id.name: 3}).profileFor(p.id);
        expect(b.atk, closeTo(1.2 * a.atk, .51));
        expect(c.atk, closeTo(1.45 * a.atk, .51));
        expect(c.hp, greaterThan(b.hp));
        expect(b.armor, greaterThan(a.armor));
        expect(
          bag.copyWith(petStars: {p.id.name: 2}).profileFor(p.id).atk,
          closeTo(a.atk * 1.24, .51),
        );
        expect(bag.copyWith(lifetimeShards: 10000).profileFor(p.id).atk, a.atk);
      }
    },
  );

  test('ranged pressure starts after midgame and caps at two per wave', () {
    int count(int stage, int wave, bool endless) => List.generate(
      30,
      (i) => forestRanged(stage: stage, wave: wave, spawn: i, endless: endless),
    ).where((e) => e).length;
    expect(count(15, 6, false), 0);
    expect(count(16, 2, false), 1);
    expect(count(30, 6, false), 2);
    expect(count(5, 2, true), 0);
    expect(count(5, 100, true), 2);
    expect(
      forestDamage(
        stage: 1,
        endless: false,
        boss: false,
        ranged: false,
        armor: 30,
        multiplier: 1,
      ),
      6,
    );
    expect(
      forestDamage(
        stage: 20,
        endless: false,
        boss: false,
        ranged: true,
        armor: 60,
        multiplier: 1,
      ),
      3,
    );
  });

  test('thirty-stage sustained damage sweep', () {
    for (final stage in kWordGuardStages) {
      final wings = min(4, stage.id ~/ 6);
      final atk = 44 + 5 * (stage.id - 1);
      final auto = leaks(stage, atk, wings, false, WgStageTier.normal);
      final active = leaks(stage, atk, wings, true, WgStageTier.normal);
      final hard = leaks(stage, atk, wings, true, WgStageTier.hard);
      final nightmare = leaks(stage, atk, wings, true, WgStageTier.nightmare);
      print(
        'stage ${stage.id}: auto=$auto aimed=$active hard=$hard nightmare=$nightmare',
      );
      expect(active, lessThanOrEqualTo(auto));
      expect(active, lessThanOrEqualTo(hard));
      expect(hard, lessThanOrEqualTo(nightmare));
      expect(active, lessThan(16));
      expect(nightmare, lessThan(42));
      if (stage.id >= 16) expect(auto, greaterThan(active));
    }
  });
}
