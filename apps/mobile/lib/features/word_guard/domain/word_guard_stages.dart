// 由 design/game-replica/stage-table.json 生成，勿手改数值。
// 重新生成：python3 tools/game-design/gen_stage_table.py && 本文件同步脚本。
//
// 第一轮 = 6 区 × 5 关 = 30 关；关卡只决定战场强度与首通奖励，
// 英语触点数量与题型固定，不随关卡变化。

class WordGuardZone {
  const WordGuardZone({
    required this.id,
    required this.name,
    required this.theme,
    required this.hpMul,
    required this.unlocks,
  });

  final int id;
  final String name;
  final String theme;
  final double hpMul;

  /// 本区解锁的怪物机制。
  final List<String> unlocks;
}

class WordGuardStage {
  const WordGuardStage({
    required this.id,
    required this.zoneId,
    required this.indexInZone,
    required this.waveCount,
    required this.enemyPool,
    required this.firstClearCandy,
    required this.firstClearBoxes,
    required this.bossName,
  });

  final int id;
  final int zoneId;
  final int indexInZone;
  final int waveCount;
  final List<String> enemyPool;
  final int firstClearCandy;
  final int firstClearBoxes;
  final String bossName;

  String get key => 'stage_$id';

  bool get isZoneFinal => indexInZone == 5;
}

const List<WordGuardZone> kWordGuardZones = <WordGuardZone>[
  WordGuardZone(id: 1, name: '初春森林', theme: 'mint_forest', hpMul: 1.0, unlocks: <String>[]),
  WordGuardZone(id: 2, name: '梅雨湿地', theme: 'rain_wetland', hpMul: 1.5, unlocks: <String>['flyer']),
  WordGuardZone(id: 3, name: '霜雪原', theme: 'frost_field', hpMul: 2.2, unlocks: <String>['shield']),
  WordGuardZone(id: 4, name: '余烬山谷', theme: 'ember_valley', hpMul: 3.2, unlocks: <String>['split']),
  WordGuardZone(id: 5, name: '夜语密林', theme: 'night_grove', hpMul: 4.6, unlocks: <String>['heal']),
  WordGuardZone(id: 6, name: '苔石城', theme: 'moss_citadel', hpMul: 6.5, unlocks: <String>['summon']),
];

const List<WordGuardStage> kWordGuardStages = <WordGuardStage>[
  WordGuardStage(id: 1, zoneId: 1, indexInZone: 1, waveCount: 5, enemyPool: <String>['slime'], firstClearCandy: 6, firstClearBoxes: 2, bossName: '初春森林精英'),
  WordGuardStage(id: 2, zoneId: 1, indexInZone: 2, waveCount: 5, enemyPool: <String>['slime'], firstClearCandy: 6, firstClearBoxes: 2, bossName: '初春森林精英'),
  WordGuardStage(id: 3, zoneId: 1, indexInZone: 3, waveCount: 6, enemyPool: <String>['slime'], firstClearCandy: 6, firstClearBoxes: 2, bossName: '初春森林精英'),
  WordGuardStage(id: 4, zoneId: 1, indexInZone: 4, waveCount: 6, enemyPool: <String>['slime'], firstClearCandy: 6, firstClearBoxes: 2, bossName: '初春森林精英'),
  WordGuardStage(id: 5, zoneId: 1, indexInZone: 5, waveCount: 8, enemyPool: <String>['slime'], firstClearCandy: 8, firstClearBoxes: 4, bossName: '藤蔓守卫'),
  WordGuardStage(id: 6, zoneId: 2, indexInZone: 1, waveCount: 5, enemyPool: <String>['slime'], firstClearCandy: 6, firstClearBoxes: 2, bossName: '梅雨湿地精英'),
  WordGuardStage(id: 7, zoneId: 2, indexInZone: 2, waveCount: 5, enemyPool: <String>['slime', 'flyer'], firstClearCandy: 6, firstClearBoxes: 2, bossName: '梅雨湿地精英'),
  WordGuardStage(id: 8, zoneId: 2, indexInZone: 3, waveCount: 6, enemyPool: <String>['slime', 'flyer'], firstClearCandy: 6, firstClearBoxes: 2, bossName: '梅雨湿地精英'),
  WordGuardStage(id: 9, zoneId: 2, indexInZone: 4, waveCount: 6, enemyPool: <String>['slime', 'flyer'], firstClearCandy: 6, firstClearBoxes: 2, bossName: '梅雨湿地精英'),
  WordGuardStage(id: 10, zoneId: 2, indexInZone: 5, waveCount: 8, enemyPool: <String>['slime', 'flyer'], firstClearCandy: 8, firstClearBoxes: 4, bossName: '雨沼巨蟾'),
  WordGuardStage(id: 11, zoneId: 3, indexInZone: 1, waveCount: 5, enemyPool: <String>['slime'], firstClearCandy: 6, firstClearBoxes: 2, bossName: '霜雪原精英'),
  WordGuardStage(id: 12, zoneId: 3, indexInZone: 2, waveCount: 5, enemyPool: <String>['slime', 'shield'], firstClearCandy: 6, firstClearBoxes: 2, bossName: '霜雪原精英'),
  WordGuardStage(id: 13, zoneId: 3, indexInZone: 3, waveCount: 6, enemyPool: <String>['slime', 'shield'], firstClearCandy: 6, firstClearBoxes: 2, bossName: '霜雪原精英'),
  WordGuardStage(id: 14, zoneId: 3, indexInZone: 4, waveCount: 6, enemyPool: <String>['slime', 'shield'], firstClearCandy: 6, firstClearBoxes: 2, bossName: '霜雪原精英'),
  WordGuardStage(id: 15, zoneId: 3, indexInZone: 5, waveCount: 8, enemyPool: <String>['slime', 'shield'], firstClearCandy: 8, firstClearBoxes: 4, bossName: '霜角牦'),
  WordGuardStage(id: 16, zoneId: 4, indexInZone: 1, waveCount: 5, enemyPool: <String>['slime'], firstClearCandy: 6, firstClearBoxes: 2, bossName: '余烬山谷精英'),
  WordGuardStage(id: 17, zoneId: 4, indexInZone: 2, waveCount: 5, enemyPool: <String>['slime', 'split'], firstClearCandy: 6, firstClearBoxes: 2, bossName: '余烬山谷精英'),
  WordGuardStage(id: 18, zoneId: 4, indexInZone: 3, waveCount: 6, enemyPool: <String>['slime', 'split'], firstClearCandy: 6, firstClearBoxes: 2, bossName: '余烬山谷精英'),
  WordGuardStage(id: 19, zoneId: 4, indexInZone: 4, waveCount: 6, enemyPool: <String>['slime', 'split'], firstClearCandy: 6, firstClearBoxes: 2, bossName: '余烬山谷精英'),
  WordGuardStage(id: 20, zoneId: 4, indexInZone: 5, waveCount: 8, enemyPool: <String>['slime', 'split'], firstClearCandy: 8, firstClearBoxes: 4, bossName: '余烬蜥王'),
  WordGuardStage(id: 21, zoneId: 5, indexInZone: 1, waveCount: 5, enemyPool: <String>['slime'], firstClearCandy: 6, firstClearBoxes: 2, bossName: '夜语密林精英'),
  WordGuardStage(id: 22, zoneId: 5, indexInZone: 2, waveCount: 5, enemyPool: <String>['slime', 'heal'], firstClearCandy: 6, firstClearBoxes: 2, bossName: '夜语密林精英'),
  WordGuardStage(id: 23, zoneId: 5, indexInZone: 3, waveCount: 6, enemyPool: <String>['slime', 'heal'], firstClearCandy: 6, firstClearBoxes: 2, bossName: '夜语密林精英'),
  WordGuardStage(id: 24, zoneId: 5, indexInZone: 4, waveCount: 6, enemyPool: <String>['slime', 'heal'], firstClearCandy: 6, firstClearBoxes: 2, bossName: '夜语密林精英'),
  WordGuardStage(id: 25, zoneId: 5, indexInZone: 5, waveCount: 8, enemyPool: <String>['slime', 'heal'], firstClearCandy: 8, firstClearBoxes: 4, bossName: '夜影枭'),
  WordGuardStage(id: 26, zoneId: 6, indexInZone: 1, waveCount: 5, enemyPool: <String>['slime'], firstClearCandy: 6, firstClearBoxes: 2, bossName: '苔石城精英'),
  WordGuardStage(id: 27, zoneId: 6, indexInZone: 2, waveCount: 5, enemyPool: <String>['slime', 'summon'], firstClearCandy: 6, firstClearBoxes: 2, bossName: '苔石城精英'),
  WordGuardStage(id: 28, zoneId: 6, indexInZone: 3, waveCount: 6, enemyPool: <String>['slime', 'summon'], firstClearCandy: 6, firstClearBoxes: 2, bossName: '苔石城精英'),
  WordGuardStage(id: 29, zoneId: 6, indexInZone: 4, waveCount: 6, enemyPool: <String>['slime', 'summon'], firstClearCandy: 6, firstClearBoxes: 2, bossName: '苔石城精英'),
  WordGuardStage(id: 30, zoneId: 6, indexInZone: 5, waveCount: 8, enemyPool: <String>['slime', 'summon'], firstClearCandy: 8, firstClearBoxes: 4, bossName: '苔石巨人'),
];

WordGuardZone zoneOf(int zoneId) =>
    kWordGuardZones.firstWhere((WordGuardZone z) => z.id == zoneId);

WordGuardStage? stageOf(int stageId) {
  for (final WordGuardStage s in kWordGuardStages) {
    if (s.id == stageId) return s;
  }
  return null;
}

/// 已首通 n 关时可打的最大关卡号（未通关的下一关）。
int nextPlayableStageId(int clearedCount) =>
    (clearedCount + 1).clamp(1, kWordGuardStages.length);

/// After the campaign rotate the six zone bosses, keeping all stages unlocked.
WordGuardStage recommendedStage(int clearedCount, [DateTime? date]) {
  if (clearedCount < kWordGuardStages.length)
    return stageOf(nextPlayableStageId(clearedCount))!;
  final day = date ?? DateTime.now();
  final bosses = kWordGuardStages.where((s) => s.isZoneFinal).toList();
  final index = DateTime.utc(
    day.year,
    day.month,
    day.day,
  ).difference(DateTime.utc(2026)).inDays;
  return bosses[index % bosses.length];
}
