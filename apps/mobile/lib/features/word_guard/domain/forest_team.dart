import 'dart:math';

import 'word_guard_collectibles.dart';
import 'word_guard_stages.dart';

extension ForestProgress on WordGuardCollectiblesState {
  bool get hasMonkey => isStageCleared('stage_15');
  int get campaignWins =>
      kWordGuardStages.where((s) => isStageCleared(s.key)).length;
  bool get canSurvive => campaignWins == kWordGuardStages.length;
  int bestOn(DateTime day) =>
      endlessDay == day.toIso8601String().split('T').first ? endlessBest : 0;
}

/// Null denotes the hidden companion, never an inventory ID.
List<WordGuardPetId?> forestWings(
  WordGuardCollectiblesState state,
  List<WordGuardPetId?>? choices,
) {
  final available = <WordGuardPetId?>[
    if (state.hasMonkey) null,
    for (final p in state.combatProfile.supportPets) p.id,
  ];
  return (choices ?? available)
      .where(available.contains)
      .toSet()
      .take(4)
      .toList();
}

const forestKinds = ['slime', 'flyer', 'shield', 'split', 'heal', 'summon'];

List<String> forestPool(WordGuardStage stage, int wave) {
  final start = (stage.zoneId + (wave - 1) ~/ 2) % forestKinds.length;
  return [
    'slime',
    for (int i = 0; i < min(4, 1 + wave ~/ 3); i++)
      forestKinds[1 + (start + i) % 5],
  ];
}

// Scale only part of the power gain so an upgrade still shortens combat.
double forestHp({
  required int attack,
  required int wings,
  required int wave,
  required int stage,
  required bool endless,
  bool monkey = false,
}) {
  // Approximate average damage per volley, including temporary echoes.
  final power = attack * (1 + wings * .105 + (monkey ? .25 : 0));
  final progress = (stage - 1).clamp(0, 29) / 29;
  final target = endless ? 270.0 : 44 + 226 * progress;
  // A weak team pays at most 30% above its own baseline. Strong teams
  // retain a speed advantage, even when replaying early stages.
  final effective = min(1.3 * power, .58 * power + .42 * target);
  if (endless) {
    return effective * (1.08 + .055 * (wave - 1) + .06 * ((wave - 1) ~/ 5));
  }
  return effective * (1.05 + .26 * progress) * (1 + .045 * (wave - 1));
}

double forestHealthFactor(String kind) => switch (kind) {
  'flyer' => .72, // airborne basic attacks already lose 40%
  'shield' => .96, // upper half absorbs 45%
  'split' => .85, // two 20% fragments
  'heal' => .98,
  'summon' => 1.08,
  _ => 1,
};

bool forestRanged({
  required int stage,
  required int wave,
  required int spawn,
  required bool endless,
}) {
  if (endless ? wave < 3 : stage < 16 || wave < 2) return false;
  return spawn == 3 || (spawn == 9 && (endless ? wave >= 10 : stage >= 26));
}

int forestDamage({
  required int stage,
  required bool endless,
  required bool boss,
  required bool ranged,
  required int armor,
  required double multiplier,
}) {
  final intro = !endless && stage <= 5;
  final raw = ranged
      ? 6
      : boss
      ? (intro ? 20 : 28)
      : (intro ? 6 : 8);
  final reduction = ((armor - 24) ~/ 12).clamp(0, 3);
  return max(3, (raw * multiplier).round() - reduction);
}

// Escort waves should not spend half a minute waiting for the boss.
int forestMobCount(int wave, {required bool bossWave, required bool endless}) =>
    bossWave
    ? min(8, 4 + wave * 2)
    : endless
    ? min(16, 5 + wave)
    : min(14, 4 + wave * 2);
