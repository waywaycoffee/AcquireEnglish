/// Catalog + inventory for Word Guard Forest (local, no third-party IP).
enum WordGuardPetId {
  frogGuard,
  mushScout,
  frostCat,
  flameWorm,
  windFox,
  candyFrog,
}

enum WordGuardItemId {
  shieldCharm,
}

class WordGuardPetDef {
  const WordGuardPetDef({
    required this.id,
    required this.name,
    required this.emoji,
    required this.blurb,
    required this.candyCost,
    required this.shardCost,
    this.baseAtk = 28,
    this.baseHp = 100,
    this.baseArmor = 20,
    this.starter = false,
  });

  final WordGuardPetId id;
  final String name;
  final String emoji;
  final String blurb;
  final int candyCost;
  final int shardCost;
  final int baseAtk;
  final int baseHp;
  final int baseArmor;
  final bool starter;
}

/// In-match combat numbers — driven by daily-learning collectibles, not quiz streak.
enum WordGuardPetStage { hatchling, evolved, ultimate }

class WordGuardCombatProfile {
  const WordGuardCombatProfile({
    required this.pet,
    required this.stage,
    required this.atk,
    required this.hp,
    required this.armor,
    required this.barrierMax,
    required this.supportPets,
  });

  final WordGuardPetDef pet;
  final WordGuardPetStage stage;
  final int atk;
  final int hp;
  final int armor;
  final int barrierMax;
  final List<WordGuardPetDef> supportPets;

  String get stageLabel => switch (stage) {
        WordGuardPetStage.hatchling => '幼年',
        WordGuardPetStage.evolved => '进化',
        WordGuardPetStage.ultimate => '终极',
      };

  double get scale => switch (stage) {
        WordGuardPetStage.hatchling => 1.0,
        WordGuardPetStage.evolved => 1.15,
        WordGuardPetStage.ultimate => 1.3,
      };

  /// Breach damage after armor (game-first: strong pets shrug chip damage).
  int absorbBreach(int raw) {
    final int mitigated = raw - (armor ~/ 6);
    return mitigated.clamp(4, raw);
  }
}

class WordGuardItemDef {
  const WordGuardItemDef({
    required this.id,
    required this.name,
    required this.emoji,
    required this.blurb,
    required this.candyCost,
  });

  final WordGuardItemId id;
  final String name;
  final String emoji;
  final String blurb;
  final int candyCost;
}

const List<WordGuardPetDef> kWordGuardPets = <WordGuardPetDef>[
  WordGuardPetDef(
    id: WordGuardPetId.mushScout,
    name: '小蘑菇',
    emoji: '🍄',
    blurb: '爱快英语的默认伙伴；举着放大镜帮你把词找出来。',
    candyCost: 0,
    shardCost: 0,
    baseAtk: 26,
    baseHp: 110,
    baseArmor: 22,
    starter: true,
  ),
  WordGuardPetDef(
    id: WordGuardPetId.frogGuard,
    name: '守卫蛙',
    emoji: '🐸',
    blurb: '复习攒糖果可解锁；举盾挡在前面，替你挨一轮。',
    candyCost: 25,
    shardCost: 8,
    baseAtk: 30,
    baseHp: 120,
    baseArmor: 25,
  ),
  WordGuardPetDef(
    id: WordGuardPetId.frostCat,
    name: '霜霜猫',
    emoji: '🐱',
    blurb: '糖果兑换；进化后攻击更高。',
    candyCost: 50,
    shardCost: 15,
    baseAtk: 38,
    baseHp: 105,
    baseArmor: 28,
  ),
  WordGuardPetDef(
    id: WordGuardPetId.windFox,
    name: '风狐',
    emoji: '🦊',
    blurb: '林间跑得最快的伙伴，攻击高、身板薄。',
    candyCost: 120,
    shardCost: 35,
    baseAtk: 42,
    baseHp: 100,
    baseArmor: 26,
  ),
  WordGuardPetDef(
    id: WordGuardPetId.candyFrog,
    name: '糖糖蛙',
    emoji: '🍬',
    blurb: '吃糖果长大的蛙，血厚甲高，适合顶在前排。',
    candyCost: 160,
    shardCost: 45,
    baseAtk: 34,
    baseHp: 125,
    baseArmor: 30,
  ),
  WordGuardPetDef(
    id: WordGuardPetId.flameWorm,
    name: '焰焰虫',
    emoji: '🐛',
    blurb: '高阶收集宠；终极形态火力最猛。',
    candyCost: 90,
    shardCost: 25,
    baseAtk: 48,
    baseHp: 130,
    baseArmor: 32,
  ),
];

const List<WordGuardItemDef> kWordGuardItems = <WordGuardItemDef>[
  WordGuardItemDef(
    id: WordGuardItemId.shieldCharm,
    name: '护盾符',
    emoji: '🛡️',
    blurb: '对局中抵消一次答错惩罚。用复习糖果兑换。',
    candyCost: 18,
  ),
];

WordGuardPetDef petDef(WordGuardPetId id) =>
    kWordGuardPets.firstWhere((WordGuardPetDef p) => p.id == id);

WordGuardItemDef itemDef(WordGuardItemId id) =>
    kWordGuardItems.firstWhere((WordGuardItemDef i) => i.id == id);

/// Fixed starter profile for the post-learning mini-game (no cultivation).
WordGuardCombatProfile wordGuardMiniCombatProfile() {
  final WordGuardPetDef lead = petDef(WordGuardPetId.mushScout);
  return WordGuardCombatProfile(
    pet: lead,
    stage: WordGuardPetStage.hatchling,
    atk: lead.baseAtk + 10,
    hp: lead.baseHp,
    armor: lead.baseArmor,
    barrierMax: 100,
    supportPets: const <WordGuardPetDef>[],
  );
}

class WordGuardCollectiblesState {
  const WordGuardCollectiblesState({
    this.candy = 0,
    this.shards = 0,
    this.lifetimeCandy = 0,
    this.lifetimeShards = 0,
    this.unlockedPets = const <String>{'mushScout', 'frogGuard', 'frostCat'},
    this.equippedPetId = 'mushScout',
    this.items = const <String, int>{},
    this.candyEarnedToday = 0,
    this.earnDayKey = '',
    this.reviewGoodStreak = 0,
    this.petTiers = const <String, int>{},
    this.clearedStageIds = const <String>{},
    this.marbles = 0,
    this.boxes = 0,
    this.marblesBoughtToday = 0,
    this.stageStars = const <String, int>{},
    this.petStars = const <String, int>{},
    this.wordCards = const <WgWordCard>[],
  });

  factory WordGuardCollectiblesState.fromJson(Map<String, dynamic> json) {
    final Object? petsRaw = json['unlockedPets'];
    // 三只初始伙伴常驻：老存档里只有小蘑菇的也会补齐。
    final Set<String> pets = <String>{'mushScout', 'frogGuard', 'frostCat'};
    if (petsRaw is List<Object?>) {
      for (final Object? p in petsRaw) {
        if (p != null) pets.add('$p');
      }
    }
    Map<String, int> readIntMap(Object? raw) {
      final Map<String, int> out = <String, int>{};
      if (raw is Map) {
        raw.forEach((Object? k, Object? v) {
          out['$k'] = (v as num?)?.toInt() ?? 0;
        });
      }
      return out;
    }

    final int candy = (json['candy'] as num?)?.toInt() ?? 0;
    final int shards = (json['shards'] as num?)?.toInt() ?? 0;
    return WordGuardCollectiblesState(
      candy: candy,
      shards: shards,
      lifetimeCandy: (json['lifetimeCandy'] as num?)?.toInt() ?? candy,
      lifetimeShards: (json['lifetimeShards'] as num?)?.toInt() ?? shards,
      unlockedPets: pets,
      equippedPetId: _migratedEquipped(
        raw: '${json['equippedPetId'] ?? 'mushScout'}',
        done: json['petMigratedMush'] == true,
      ),
      items: readIntMap(json['items']),
      candyEarnedToday: (json['candyEarnedToday'] as num?)?.toInt() ?? 0,
      earnDayKey: '${json['earnDayKey'] ?? ''}',
      reviewGoodStreak: (json['reviewGoodStreak'] as num?)?.toInt() ?? 0,
      petTiers: readIntMap(json['petTiers']),
      clearedStageIds: <String>{
        if (json['clearedStageIds'] is List<Object?>)
          for (final Object? c in json['clearedStageIds'] as List<Object?>)
            if (c != null) '$c',
      },
      marbles: (json['marbles'] as num?)?.toInt() ?? 0,
      boxes: (json['boxes'] as num?)?.toInt() ?? 0,
      marblesBoughtToday: (json['marblesBoughtToday'] as num?)?.toInt() ?? 0,
      stageStars: readIntMap(json['stageStars']),
      petStars: readIntMap(json['petStars']),
      wordCards: <WgWordCard>[
        if (json['wordCards'] is List<Object?>)
          for (final Object? raw in json['wordCards'] as List<Object?>)
            if (raw is Map)
              WgWordCard(
                lemma: '${raw['lemma'] ?? ''}',
                gloss: '${raw['gloss'] ?? ''}',
                count: (raw['count'] as num?)?.toInt() ?? 1,
              ),
      ],
    );
  }

  /// 默认宠物从守卫蛙换成小蘑菇时的一次性迁移：
  /// 老存档里凡是还停在默认出战（frogGuard）的，统一换成 mushScout；
  /// 迁移过一次后写入标记，之后玩家手动选回守卫蛙不会被覆盖。
  static String _migratedEquipped({
    required String raw,
    required bool done,
  }) {
    if (done) return raw;
    return raw == 'frogGuard' ? 'mushScout' : raw;
  }

  final int candy;
  final int shards;
  /// Cumulative candy from daily learning (never decreases on spend).
  final int lifetimeCandy;
  /// Cumulative shards from daily learning (never decreases on spend).
  final int lifetimeShards;
  final Set<String> unlockedPets;
  final String equippedPetId;
  final Map<String, int> items;
  final int candyEarnedToday;
  final String earnDayKey;
  final int reviewGoodStreak;

  /// 每只宠物的进化档位 1–3，缺省 1。
  final Map<String, int> petTiers;

  /// 已首通（已领首通奖励）的关卡 id。
  final Set<String> clearedStageIds;

  /// 弹珠库存与今日已买次数（弹珠 20 糖一颗，日上限 3）。
  final int marbles;
  final int marblesBoughtToday;

  /// 进化盒（宠物 T1→T2 需 20，T2→T3 需 70）。
  final int boxes;

  /// 每关最好评价 0–3 星。
  final Map<String, int> stageStars;

  /// 每只宠物的星级 0–2（每星 +12%）。
  final Map<String, int> petStars;

  /// 词卡袋：在关卡里击杀标记怪收进来的单词卡。
  final List<WgWordCard> wordCards;











  WordGuardPetId get equippedPet {
    for (final WordGuardPetId id in WordGuardPetId.values) {
      if (id.name == equippedPetId) return id;
    }
    return WordGuardPetId.mushScout;
  }

  int itemCount(WordGuardItemId id) => items[id.name] ?? 0;

  int tierOf(WordGuardPetId id) => (petTiers[id.name] ?? 1).clamp(1, 3);

  bool isPetUnlocked(WordGuardPetId id) => unlockedPets.contains(id.name);

  bool isStageCleared(String stageId) => clearedStageIds.contains(stageId);

  int get clearedStageCount => clearedStageIds.length;

  int starsOf(String stageKey) => (stageStars[stageKey] ?? 0).clamp(0, 3);

  int get totalStars {
    int sum = 0;
    for (final int v in stageStars.values) {
      sum += v.clamp(0, 3);
    }
    return sum;
  }

  int starOfPet(WordGuardPetId id) => (petStars[id.name] ?? 0).clamp(0, 2);

  bool get canBuyMarbleNow =>
      marblesBoughtToday < 3 && candy >= WordGuardCollectiblesState.marblePrice;

  int get rosterSize => unlockedPets.length;

  /// Evolution & power come from collected pets + lifetime daily rewards.
  WordGuardCombatProfile get combatProfile {
    final WordGuardPetDef lead = petDef(equippedPet);
    final WordGuardPetStage stage = switch (tierOf(lead.id)) {
      >= 3 => WordGuardPetStage.ultimate,
      2 => WordGuardPetStage.evolved,
      _ => WordGuardPetStage.hatchling,
    };
    final int growth =
        (lifetimeCandy ~/ 8) + (lifetimeShards * 3) + (rosterSize * 10);
    final int star = starOfPet(lead.id);
    final int atkRaw = lead.baseAtk + growth + switch (stage) {
          WordGuardPetStage.hatchling => 0,
          WordGuardPetStage.evolved => 12,
          WordGuardPetStage.ultimate => 28,
        };
    final int atk = (atkRaw * (1 + 0.12 * star)).round();
    final int hp = lead.baseHp + (lifetimeCandy ~/ 4) + rosterSize * 18;
    final int armor = lead.baseArmor +
        (lifetimeShards * 2) +
        itemCount(WordGuardItemId.shieldCharm) * 4;
    final int barrierMax = (80 + hp ~/ 2 + armor).clamp(80, 220);
    final List<WordGuardPetDef> support = <WordGuardPetDef>[
      for (final WordGuardPetDef p in kWordGuardPets)
        if (isPetUnlocked(p.id) && p.id != equippedPet) p,
    ];
    return WordGuardCombatProfile(
      pet: lead,
      stage: stage,
      atk: atk,
      hp: hp,
      armor: armor,
      barrierMax: barrierMax,
      supportPets: support,
    );
  }


  WordGuardCollectiblesState copyWith({
    int? candy,
    int? shards,
    int? lifetimeCandy,
    int? lifetimeShards,
    Set<String>? unlockedPets,
    String? equippedPetId,
    Map<String, int>? items,
    int? candyEarnedToday,
    String? earnDayKey,
    int? reviewGoodStreak,
    Map<String, int>? petTiers,
    Set<String>? clearedStageIds,
    int? marbles,
    int? boxes,
    int? marblesBoughtToday,
    Map<String, int>? stageStars,
    Map<String, int>? petStars,
    List<WgWordCard>? wordCards,
  }) {
    return WordGuardCollectiblesState(
      candy: candy ?? this.candy,
      shards: shards ?? this.shards,
      lifetimeCandy: lifetimeCandy ?? this.lifetimeCandy,
      lifetimeShards: lifetimeShards ?? this.lifetimeShards,
      unlockedPets: unlockedPets ?? this.unlockedPets,
      equippedPetId: equippedPetId ?? this.equippedPetId,
      items: items ?? this.items,
      candyEarnedToday: candyEarnedToday ?? this.candyEarnedToday,
      earnDayKey: earnDayKey ?? this.earnDayKey,
      reviewGoodStreak: reviewGoodStreak ?? this.reviewGoodStreak,
      petTiers: petTiers ?? this.petTiers,
      clearedStageIds: clearedStageIds ?? this.clearedStageIds,
      marbles: marbles ?? this.marbles,
      boxes: boxes ?? this.boxes,
      marblesBoughtToday: marblesBoughtToday ?? this.marblesBoughtToday,
      stageStars: stageStars ?? this.stageStars,
      petStars: petStars ?? this.petStars,
      wordCards: wordCards ?? this.wordCards,
    );
  }


  Map<String, Object?> toJson() => <String, Object?>{
        'candy': candy,
        'shards': shards,
        'lifetimeCandy': lifetimeCandy,
        'lifetimeShards': lifetimeShards,
        'unlockedPets': unlockedPets.toList(growable: false),
        'equippedPetId': equippedPetId,
        'petMigratedMush': true,
        'items': items,
        'candyEarnedToday': candyEarnedToday,
        'earnDayKey': earnDayKey,
        'reviewGoodStreak': reviewGoodStreak,
        'petTiers': petTiers,
        'clearedStageIds': clearedStageIds.toList(growable: false),
        'marbles': marbles,
        'boxes': boxes,
        'marblesBoughtToday': marblesBoughtToday,
        'stageStars': stageStars,
        'petStars': petStars,
    'wordCards': <Map<String, Object?>>[
      for (final WgWordCard c in wordCards)
        <String, Object?>{'lemma': c.lemma, 'gloss': c.gloss, 'count': c.count},
    ],
      };



  static const int dailyCandyCap = 40;

  /// 弹珠单价（糖果）。
  static const int marblePrice = 20;

}

/// Result of an earn/spend for UI snackbars.
class WordGuardEarnResult {
  const WordGuardEarnResult({
    this.candyDelta = 0,
    this.shardDelta = 0,
    this.message = '',
  });

  final int candyDelta;
  final int shardDelta;
  final String message;

  bool get changed => candyDelta != 0 || shardDelta != 0 || message.isNotEmpty;
}

/// 词卡袋里的一张词卡：击杀标记怪时收进来，同一词只记一次、可累积次数。
class WgWordCard {
  const WgWordCard({
    required this.lemma,
    required this.gloss,
    this.count = 1,
  });

  final String lemma;
  final String gloss;
  final int count;
}
