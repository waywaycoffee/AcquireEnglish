import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce/hive.dart';

import '../../authentication/presentation/account_storage.dart';
import '../domain/word_guard_collectibles.dart';

const String _storageBase = 'word_guard_collectibles_v1';

final NotifierProvider<WordGuardCollectiblesNotifier, WordGuardCollectiblesState>
    wordGuardCollectiblesProvider = NotifierProvider<
        WordGuardCollectiblesNotifier, WordGuardCollectiblesState>(
  WordGuardCollectiblesNotifier.new,
);

class WordGuardCollectiblesNotifier
    extends Notifier<WordGuardCollectiblesState> {
  @override
  WordGuardCollectiblesState build() {
    ref.watch(studyAccountProvider);
    return _load();
  }

  String get _account => ref.read(studyAccountProvider);

  WordGuardCollectiblesState _load() {
    if (!Hive.isBoxOpen('prefs')) {
      return const WordGuardCollectiblesState();
    }
    final String? raw = readStudyStorage(_storageBase, _account);
    if (raw == null || raw.isEmpty) {
      return const WordGuardCollectiblesState();
    }
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return WordGuardCollectiblesState.fromJson(decoded);
      }
      if (decoded is Map) {
        return WordGuardCollectiblesState.fromJson(
          Map<String, dynamic>.from(decoded),
        );
      }
    } catch (_) {}
    return const WordGuardCollectiblesState();
  }

  Future<void> _persist(WordGuardCollectiblesState next) async {
    state = next;
    if (!Hive.isBoxOpen('prefs')) return;
    final Box<String> box = Hive.box<String>('prefs');
    await box.put(
      studyStorageKey(_storageBase, _account),
      jsonEncode(next.toJson()),
    );
  }

  String _todayKey([DateTime? now]) {
    final DateTime d = now ?? DateTime.now();
    return '${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
  }

  WordGuardCollectiblesState _rollDay(WordGuardCollectiblesState current) {
    final String today = _todayKey();
    if (current.earnDayKey == today) return current;
    return current.copyWith(earnDayKey: today, candyEarnedToday: 0);
  }

  /// Called after a successful FSRS good/easy grade in daily review.
  Future<WordGuardEarnResult> onReviewGood() async {
    WordGuardCollectiblesState next = _rollDay(state);
    int candyDelta = 0;
    int shardDelta = 0;
    if (next.candyEarnedToday < WordGuardCollectiblesState.dailyCandyCap) {
      candyDelta = 1;
      next = next.copyWith(
        candy: next.candy + 1,
        lifetimeCandy: next.lifetimeCandy + 1,
        candyEarnedToday: next.candyEarnedToday + 1,
      );
    }
    final int streak = next.reviewGoodStreak + 1;
    next = next.copyWith(reviewGoodStreak: streak);
    if (streak > 0 && streak % 5 == 0) {
      shardDelta = 1;
      next = next.copyWith(
        shards: next.shards + 1,
        lifetimeShards: next.lifetimeShards + 1,
      );
    }
    await _persist(next);
    if (candyDelta == 0 && shardDelta == 0) {
      return const WordGuardEarnResult();
    }
    final StringBuffer msg = StringBuffer('复习奖励');
    if (candyDelta > 0) msg.write(' +$candyDelta 糖果');
    if (shardDelta > 0) msg.write(' +$shardDelta 碎片');
    return WordGuardEarnResult(
      candyDelta: candyDelta,
      shardDelta: shardDelta,
      message: msg.toString(),
    );
  }

  /// Bonus when the user clears today's review deck session.
  Future<WordGuardEarnResult> onReviewSessionClear() async {
    WordGuardCollectiblesState next = _rollDay(state);
    const int candy = 5;
    const int shards = 2;
    next = next.copyWith(
      candy: next.candy + candy,
      shards: next.shards + shards,
      lifetimeCandy: next.lifetimeCandy + candy,
      lifetimeShards: next.lifetimeShards + shards,
      candyEarnedToday: next.candyEarnedToday + candy,
    );
    await _persist(next);
    return const WordGuardEarnResult(
      candyDelta: candy,
      shardDelta: shards,
      message: '今日复习通关 +5 糖果 · +2 碎片',
    );
  }

  /// Bonus when a Word Guard Forest run is cleared.
  Future<WordGuardEarnResult> onForestClear({required int correctCount}) async {
    WordGuardCollectiblesState next = _rollDay(state);
    final int candy = 3 + (correctCount ~/ 4);
    next = next.copyWith(
      candy: next.candy + candy,
      shards: next.shards + 1,
      lifetimeCandy: next.lifetimeCandy + candy,
      lifetimeShards: next.lifetimeShards + 1,
      candyEarnedToday: next.candyEarnedToday + candy,
    );
    await _persist(next);
    return WordGuardEarnResult(
      candyDelta: candy,
      shardDelta: 1,
      message: '森林通关 +$candy 糖果 · +1 碎片',
    );
  }

  Future<WordGuardEarnResult> unlockPetWithShards(WordGuardPetId id) async {
    final WordGuardPetDef def = petDef(id);
    if (def.starter || state.isPetUnlocked(id)) {
      return const WordGuardEarnResult(message: '已拥有该宠物');
    }
    if (state.shards < def.shardCost) {
      return WordGuardEarnResult(
        message: '碎片不足（需要 ${def.shardCost}）',
      );
    }
    final Set<String> pets = Set<String>.from(state.unlockedPets)..add(id.name);
    await _persist(
      state.copyWith(
        shards: state.shards - def.shardCost,
        unlockedPets: pets,
        equippedPetId: id.name,
      ),
    );
    return WordGuardEarnResult(message: '解锁 ${def.emoji} ${def.name}！');
  }

  Future<WordGuardEarnResult> unlockPetWithCandy(WordGuardPetId id) async {
    final WordGuardPetDef def = petDef(id);
    if (def.starter || state.isPetUnlocked(id)) {
      return const WordGuardEarnResult(message: '已拥有该宠物');
    }
    if (state.candy < def.candyCost) {
      return WordGuardEarnResult(
        message: '糖果不足（需要 ${def.candyCost}）',
      );
    }
    final Set<String> pets = Set<String>.from(state.unlockedPets)..add(id.name);
    await _persist(
      state.copyWith(
        candy: state.candy - def.candyCost,
        unlockedPets: pets,
        equippedPetId: id.name,
      ),
    );
    return WordGuardEarnResult(message: '兑换 ${def.emoji} ${def.name}！');
  }

  Future<WordGuardEarnResult> buyItem(WordGuardItemId id) async {
    final WordGuardItemDef def = itemDef(id);
    if (state.candy < def.candyCost) {
      return WordGuardEarnResult(
        message: '糖果不足（需要 ${def.candyCost}）',
      );
    }
    final Map<String, int> items = Map<String, int>.from(state.items);
    items[id.name] = (items[id.name] ?? 0) + 1;
    await _persist(
      state.copyWith(
        candy: state.candy - def.candyCost,
        items: items,
      ),
    );
    return WordGuardEarnResult(message: '获得 ${def.emoji} ${def.name} ×1');
  }

  Future<bool> consumeItem(WordGuardItemId id) async {
    final int count = state.itemCount(id);
    if (count <= 0) return false;
    final Map<String, int> items = Map<String, int>.from(state.items);
    final int next = count - 1;
    if (next <= 0) {
      items.remove(id.name);
    } else {
      items[id.name] = next;
    }
    await _persist(state.copyWith(items: items));
    return true;
  }

  Future<void> equipPet(WordGuardPetId id) async {
    if (!state.isPetUnlocked(id)) return;
    await _persist(state.copyWith(equippedPetId: id.name));
  }
}
