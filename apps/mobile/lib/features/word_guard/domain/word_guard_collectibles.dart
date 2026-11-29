/// Catalog + inventory for Word Guard Forest (local, no third-party IP).
enum WordGuardPetId {
  frogGuard,
  mushScout,
  frostCat,
  flameWorm,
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
    this.starter = false,
  });

  final WordGuardPetId id;
  final String name;
  final String emoji;
  final String blurb;
  final int candyCost;
  final int shardCost;
  final bool starter;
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
    id: WordGuardPetId.frogGuard,
    name: '守卫蛙',
    emoji: '🐸',
    blurb: '新手默认出战，守住词汇之门。',
    candyCost: 0,
    shardCost: 0,
    starter: true,
  ),
  WordGuardPetDef(
    id: WordGuardPetId.mushScout,
    name: '菌菌侦察',
    emoji: '🍄',
    blurb: '复习碎片集齐可解锁；上路探路。',
    candyCost: 25,
    shardCost: 8,
  ),
  WordGuardPetDef(
    id: WordGuardPetId.frostCat,
    name: '霜霜猫',
    emoji: '🐱',
    blurb: '答对长词时更稳；日常复习攒糖果兑换。',
    candyCost: 50,
    shardCost: 15,
  ),
  WordGuardPetDef(
    id: WordGuardPetId.flameWorm,
    name: '焰焰虫',
    emoji: '🐛',
    blurb: '高阶守卫；连续打卡与通关加速收集。',
    candyCost: 90,
    shardCost: 25,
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

class WordGuardCollectiblesState {
  const WordGuardCollectiblesState({
    this.candy = 0,
    this.shards = 0,
    this.unlockedPets = const <String>{'frogGuard'},
    this.equippedPetId = 'frogGuard',
    this.items = const <String, int>{},
    this.candyEarnedToday = 0,
    this.earnDayKey = '',
    this.reviewGoodStreak = 0,
  });

  final int candy;
  final int shards;
  final Set<String> unlockedPets;
  final String equippedPetId;
  final Map<String, int> items;
  final int candyEarnedToday;
  final String earnDayKey;
  final int reviewGoodStreak;

  static const int dailyCandyCap = 40;

  WordGuardPetId get equippedPet {
    for (final WordGuardPetId id in WordGuardPetId.values) {
      if (id.name == equippedPetId) return id;
    }
    return WordGuardPetId.frogGuard;
  }

  int itemCount(WordGuardItemId id) => items[id.name] ?? 0;

  bool isPetUnlocked(WordGuardPetId id) => unlockedPets.contains(id.name);

  WordGuardCollectiblesState copyWith({
    int? candy,
    int? shards,
    Set<String>? unlockedPets,
    String? equippedPetId,
    Map<String, int>? items,
    int? candyEarnedToday,
    String? earnDayKey,
    int? reviewGoodStreak,
  }) {
    return WordGuardCollectiblesState(
      candy: candy ?? this.candy,
      shards: shards ?? this.shards,
      unlockedPets: unlockedPets ?? this.unlockedPets,
      equippedPetId: equippedPetId ?? this.equippedPetId,
      items: items ?? this.items,
      candyEarnedToday: candyEarnedToday ?? this.candyEarnedToday,
      earnDayKey: earnDayKey ?? this.earnDayKey,
      reviewGoodStreak: reviewGoodStreak ?? this.reviewGoodStreak,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'candy': candy,
        'shards': shards,
        'unlockedPets': unlockedPets.toList(growable: false),
        'equippedPetId': equippedPetId,
        'items': items,
        'candyEarnedToday': candyEarnedToday,
        'earnDayKey': earnDayKey,
        'reviewGoodStreak': reviewGoodStreak,
      };

  factory WordGuardCollectiblesState.fromJson(Map<String, dynamic> json) {
    final Object? petsRaw = json['unlockedPets'];
    final Set<String> pets = <String>{'frogGuard'};
    if (petsRaw is List<Object?>) {
      for (final Object? p in petsRaw) {
        if (p != null) pets.add('$p');
      }
    }
    final Object? itemsRaw = json['items'];
    final Map<String, int> items = <String, int>{};
    if (itemsRaw is Map) {
      itemsRaw.forEach((Object? k, Object? v) {
        items['$k'] = (v as num?)?.toInt() ?? 0;
      });
    }
    return WordGuardCollectiblesState(
      candy: (json['candy'] as num?)?.toInt() ?? 0,
      shards: (json['shards'] as num?)?.toInt() ?? 0,
      unlockedPets: pets,
      equippedPetId: '${json['equippedPetId'] ?? 'frogGuard'}',
      items: items,
      candyEarnedToday: (json['candyEarnedToday'] as num?)?.toInt() ?? 0,
      earnDayKey: '${json['earnDayKey'] ?? ''}',
      reviewGoodStreak: (json['reviewGoodStreak'] as num?)?.toInt() ?? 0,
    );
  }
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
