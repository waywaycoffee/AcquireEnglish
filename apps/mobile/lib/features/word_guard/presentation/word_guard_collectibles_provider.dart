import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce/hive.dart';

import '../../authentication/presentation/account_storage.dart';
import '../domain/word_guard_collectibles.dart';
import '../domain/daily_word_tide.dart';
import 'fx/reward_events.dart';
import 'forest_journal.dart';
import '../../home/presentation/learning_dashboard_provider.dart';

const String _storageBase = 'word_guard_collectibles_v1';

final NotifierProvider<
  WordGuardCollectiblesNotifier,
  WordGuardCollectiblesState
>
wordGuardCollectiblesProvider =
    NotifierProvider<WordGuardCollectiblesNotifier, WordGuardCollectiblesState>(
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

  RewardBus get _bus => ref.read(rewardBusProvider);

  String _tideKey(String day) =>
      studyStorageKey('wg_tide_v1:$day', _account);

  Future<DailyWordTide?> openTide(String day, DailyWordTide? Function() create) async {
    final box = Hive.box<String>('prefs');
    final key = _tideKey(day);
    final saved = box.get(key);
    if (saved != null) return DailyWordTide.decode(saved);
    final tide = create();
    if (tide != null) await box.put(key, tide.encode());
    return tide;
  }

  Future<bool> claimTide(String day) async {
    final box = Hive.box<String>('prefs');
    final key = _tideKey(day);
    final tide = DailyWordTide.decode(box.get(key)!);
    if (tide.claimed || tide.day != day) return false;
    final account = _account;
    final next = state.copyWith(marbles: state.marbles + 1);
    final write = box.putAll({
      key: tide.finish(true).encode(),
      studyStorageKey(_storageBase, account): jsonEncode(next.toJson()),
    });
    state = next;
    try {
      await write;
    } catch (_) {
      if (account == _account) state = _load();
      rethrow;
    }
    if (account == _account) _emitReward(source: 'dailyTide', marbles: 1);
    return true;
  }

  void _emitReward({
    required String source,
    int candy = 0,
    int shards = 0,
    int boxes = 0,
    int marbles = 0,
    int stars = 0,
    int friendship = 0,
    void Function(Iterable<RewardEvent>)? present,
  }) {
    final Map<RewardKind, int> gains = <RewardKind, int>{
      RewardKind.star: stars,
      RewardKind.candy: candy,
      RewardKind.shard: shards,
      RewardKind.box: boxes,
      RewardKind.ball: marbles,
      RewardKind.friendship: friendship,
    };
    (present ?? _bus.emitAll)(<RewardEvent>[
      for (final MapEntry<RewardKind, int> gain in gains.entries)
        if (gain.value > 0)
          RewardEvent(kind: gain.key, amount: gain.value, source: source),
    ]);
  }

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

  // Update the visible state synchronously with the durable sync baseline.
  Future<void> restoreForest(
    String account,
    WordGuardCollectiblesState next,
    String metadataKey,
    String metadata,
  ) {
    if (account != _account || account.isEmpty) throw StateError('账号已切换');
    final write = Hive.box<String>('prefs').putAll(<String, String>{
      studyStorageKey(_storageBase, account): jsonEncode(next.toJson()),
      metadataKey: metadata,
    });
    state = next;
    return write;
  }

  /// 击杀标记怪收一张词卡；已收过的只累加次数，返回是否新卡。
  Future<bool> collectWordCard(String lemma, String gloss) async {
    final String word = lemma.trim();
    if (word.isEmpty) return false;
    final List<WgWordCard> cards = List<WgWordCard>.from(state.wordCards);
    final int index = cards.indexWhere(
      (WgWordCard c) => c.lemma.toLowerCase() == word.toLowerCase(),
    );
    final bool isNew = index < 0;
    if (isNew) {
      cards.add(WgWordCard(lemma: word, gloss: gloss.trim()));
    } else {
      final WgWordCard old = cards[index];
      cards[index] = WgWordCard(
        lemma: old.lemma,
        gloss: old.gloss.isEmpty ? gloss.trim() : old.gloss,
        count: old.count + 1,
      );
    }
    await _persist(state.copyWith(wordCards: cards));
    return isNew;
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
    return current.copyWith(
      earnDayKey: today,
      candyEarnedToday: 0,
      marblesBoughtToday: 0,
    );
  }

  Future<String> claimJournal() async {
    final today = ref.read(learningActivityProvider).today;
    if (forestTasks(today).length < 2) return '再完成一项学习任务';
    final next = _rollDay(state);
    if (next.journalDay == today.dayKey) return '今天的默契已领取';
    final id = next.equippedPet.name;
    final candy =
        (WordGuardCollectiblesState.dailyCandyCap - next.candyEarnedToday)
            .clamp(0, 3);
    await _persist(
      next.copyWith(
        journalDay: today.dayKey,
        friendship: {...next.friendship, id: (next.friendship[id] ?? 0) + 1},
        candy: next.candy + candy,
        lifetimeCandy: next.lifetimeCandy + candy,
        candyEarnedToday: next.candyEarnedToday + candy,
      ),
    );
    _emitReward(source: 'journal', candy: candy, friendship: 1);
    return '默契 +1 · 糖果 +$candy';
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
    _emitReward(candy: candyDelta, shards: shardDelta, source: 'review');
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
    _emitReward(candy: candy, shards: shards, source: 'reviewSession');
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
    _emitReward(candy: candy, shards: 1, source: 'forest');
    return WordGuardEarnResult(
      candyDelta: candy,
      shardDelta: 1,
      message: '森林通关 +$candy 糖果 · +1 碎片',
    );
  }

  /// 今日轮动小游戏（酷跑森林等）结算：过关数换糖，受每日上限约束。
  Future<WordGuardEarnResult> onRotatingGameClear({
    required int layers,
    String gameId = '',
  }) async {
    WordGuardCollectiblesState next = _rollDay(state);
    final int want = (2 + (layers.clamp(0, 40) ~/ 2)).clamp(0, 12);
    final int room =
        (WordGuardCollectiblesState.dailyCandyCap - next.candyEarnedToday)
            .clamp(0, want);
    final int shards = layers >= 3 ? 1 : 0;
    if (room <= 0 && shards <= 0) {
      return const WordGuardEarnResult(message: '今日糖果已达上限');
    }
    next = next.copyWith(
      candy: next.candy + room,
      shards: next.shards + shards,
      lifetimeCandy: next.lifetimeCandy + room,
      lifetimeShards: next.lifetimeShards + shards,
      candyEarnedToday: next.candyEarnedToday + room,
    );
    await _persist(next);
    final String label = gameId.trim().isEmpty ? '轮动' : gameId;
    _emitReward(candy: room, shards: shards, source: 'rotating:$label');
    final StringBuffer msg = StringBuffer('今日轮动');
    if (layers > 0) msg.write(' · $layers 关');
    if (room > 0) msg.write(' +$room 糖果');
    if (shards > 0) msg.write(' +$shards 碎片');
    if (room <= 0) msg.write(' · 糖果已达今日上限');
    return WordGuardEarnResult(
      candyDelta: room,
      shardDelta: shards,
      message: msg.toString(),
    );
  }

  /// 局内战利品落账（击杀累计的糖果 / 碎片），受每日糖果上限约束。
  Future<WordGuardEarnResult> grantBattleLoot({
    int candy = 0,
    int shards = 0,
  }) async {
    if (candy <= 0 && shards <= 0) return const WordGuardEarnResult();
    WordGuardCollectiblesState next = _rollDay(state);
    final int room =
        (WordGuardCollectiblesState.dailyCandyCap - next.candyEarnedToday)
            .clamp(0, candy);
    if (room <= 0 && shards <= 0) {
      return const WordGuardEarnResult(message: '今日糖果已达上限');
    }
    next = next.copyWith(
      candy: next.candy + room,
      shards: next.shards + shards,
      lifetimeCandy: next.lifetimeCandy + room,
      lifetimeShards: next.lifetimeShards + shards,
      candyEarnedToday: next.candyEarnedToday + room,
    );
    await _persist(next);
    _emitReward(candy: room, shards: shards, source: 'battle');
    return WordGuardEarnResult(
      candyDelta: room,
      shardDelta: shards,
      message: '本局战利品 +$room 糖果 · +$shards 碎片',
    );
  }

  /// 关卡首通：记录进度并发放首通奖励。
  ///
  /// [stageId] 是星级存档键：普通档为 `stage_N`，困难/噩梦为 `stage_N@hard`
  /// 这类带 `@` 的键。只有普通档键写入 [clearedStageIds] 推进主线解锁，
  /// 带档位的键只记星级，不影响下一关的解锁进度。
  Future<WordGuardEarnResult> markStageCleared({
    required String stageId,
    required int candy,
    required int shards,
    int boxes = 0,
    int stars = 0,
  }) async {
    final bool tiered = stageId.contains('@');
    final int gained = (stars.clamp(0, 3) - state.starsOf(stageId)).clamp(0, 3);
    final bool firstClear = tiered
        ? state.starsOf(stageId) == 0 && stars > 0
        : !state.clearedStageIds.contains(stageId);
    final Map<String, int> starsMap = Map<String, int>.from(state.stageStars);
    if (gained > 0) starsMap[stageId] = stars.clamp(0, 3);
    if (!firstClear) {
      await _persist(
        state.copyWith(stageStars: starsMap, boxes: state.boxes + boxes),
      );
      _emitReward(source: 'stageReplay', stars: gained, boxes: boxes);
      if (boxes > 0) {
        return WordGuardEarnResult(message: '重刷奖励 +$boxes 进化盒');
      }
      return const WordGuardEarnResult();
    }
    final Set<String> cleared = Set<String>.from(state.clearedStageIds);
    if (!tiered) cleared.add(stageId);
    final WordGuardCollectiblesState next = _rollDay(state).copyWith(
      clearedStageIds: cleared,
      stageStars: starsMap,
      candy: state.candy + candy,
      shards: state.shards + shards,
      boxes: state.boxes + boxes,
      lifetimeCandy: state.lifetimeCandy + candy,
      lifetimeShards: state.lifetimeShards + shards,
      candyEarnedToday: state.candyEarnedToday + candy,
    );
    await _persist(next);
    _emitReward(
      candy: candy,
      shards: shards,
      stars: gained,
      boxes: boxes,
      source: 'stageFirstClear',
    );
    return WordGuardEarnResult(
      candyDelta: candy,
      shardDelta: shards,
      message:
          '首通奖励 +$candy 糖果 · +$shards 碎片'
          '${boxes > 0 ? ' · +$boxes 进化盒' : ''}',
    );
  }

  /// 弹珠：20 糖一颗，今日上限 3 颗。
  Future<WordGuardEarnResult> buyMarble({int count = 1}) async {
    WordGuardCollectiblesState cur = _rollDay(state);
    int bought = 0;
    for (int i = 0; i < count; i++) {
      if (cur.marblesBoughtToday >= 3) break;
      if (cur.candy < WordGuardCollectiblesState.marblePrice) break;
      cur = cur.copyWith(
        candy: cur.candy - WordGuardCollectiblesState.marblePrice,
        marbles: cur.marbles + 1,
        marblesBoughtToday: cur.marblesBoughtToday + 1,
      );
      bought++;
    }
    if (bought == 0) {
      return const WordGuardEarnResult(message: '糖果不足或今日已买满 3 颗');
    }
    await _persist(cur);
    _emitReward(source: 'shop', marbles: bought);
    return WordGuardEarnResult(message: '兑换 $bought 颗弹珠');
  }

  /// 糖果买进化盒：12 糖一盒。
  Future<WordGuardEarnResult> buyBoxes({int count = 1}) async {
    const int price = 12;
    int bought = 0;
    WordGuardCollectiblesState cur = state;
    for (int i = 0; i < count; i++) {
      if (cur.candy < price) break;
      cur = cur.copyWith(candy: cur.candy - price, boxes: cur.boxes + 1);
      bought++;
    }
    if (bought == 0) {
      return const WordGuardEarnResult(message: '糖果不足（12 糖 / 盒）');
    }
    await _persist(cur);
    _emitReward(source: 'shop', boxes: bought);
    return WordGuardEarnResult(message: '进化盒 +$bought');
  }

  Future<bool> spendMarble() async {
    if (state.marbles <= 0) return false;
    await _persist(state.copyWith(marbles: state.marbles - 1));
    return true;
  }

  /// 弹珠台 / 关卡结算的通用发奖。
  Future<String> recordEndless(int waves) async {
    final day = _todayKey();
    final previous = state.endlessDay == day ? state.endlessBest : 0;
    final best = waves > previous ? waves : previous;
    final reward = await grantRewards(
      candy: (best - previous) * 2,
      boxes: best ~/ 5 - previous ~/ 5,
      endlessBest: best,
    );
    return '守住 $waves 波 · 今日最佳 $best 波 · 糖果 +${reward.candyDelta} · 进化盒 +${best ~/ 5 - previous ~/ 5}';
  }

  Future<WordGuardEarnResult> grantRewards({
    int? endlessBest,
    int candy = 0,
    int shards = 0,
    int boxes = 0,
    int marbles = 0,
    bool useMarble = false,
    void Function(Iterable<RewardEvent>)? present,
    String message = '',
  }) async {
    WordGuardCollectiblesState next = _rollDay(state);
    final int room =
        (WordGuardCollectiblesState.dailyCandyCap - next.candyEarnedToday)
            .clamp(0, candy);
    if (useMarble && next.marbles <= 0) throw StateError('没有可用弹珠');
    if (useMarble && candy > 0 && room == 0 && boxes == 0 && shards == 0)
      shards = 1;
    next = next.copyWith(
      endlessDay: endlessBest == null ? null : _todayKey(),
      endlessBest: endlessBest,
      candy: next.candy + room,
      shards: next.shards + shards,
      boxes: next.boxes + boxes,
      marbles: next.marbles + marbles - (useMarble ? 1 : 0),
      lifetimeCandy: next.lifetimeCandy + room,
      lifetimeShards: next.lifetimeShards + shards,
      candyEarnedToday: next.candyEarnedToday + room,
    );
    await _persist(next);
    _emitReward(
      present: present,
      source: useMarble ? 'pachinko' : 'battle',
      candy: room,
      shards: shards,
      boxes: boxes,
      marbles: marbles,
    );
    return WordGuardEarnResult(
      candyDelta: room,
      shardDelta: shards,
      message: message,
    );
  }

  /// 升星：10 碎片升 1 星，每只最多 2 星（+24% 攻击）。
  Future<WordGuardEarnResult> starUpPet(WordGuardPetId id) async {
    if (!state.isPetUnlocked(id)) {
      return const WordGuardEarnResult(message: '还没有这只伙伴');
    }
    if (starOfPetSafe(id) >= 2) {
      return const WordGuardEarnResult(message: '已经满星');
    }
    const int cost = 10;
    if (state.shards < cost) {
      return const WordGuardEarnResult(message: '碎片不足（需要 $cost）');
    }
    final Map<String, int> stars = Map<String, int>.from(state.petStars);
    stars[id.name] = starOfPetSafe(id) + 1;
    await _persist(
      state.copyWith(shards: state.shards - cost, petStars: stars),
    );
    _emitReward(source: 'petStar', stars: 1);
    return WordGuardEarnResult(message: '${petDef(id).name} 升星成功');
  }

  int starOfPetSafe(WordGuardPetId id) =>
      (state.petStars[id.name] ?? 0).clamp(0, 2);

  Future<WordGuardEarnResult> unlockPetWithShards(WordGuardPetId id) async {
    final WordGuardPetDef def = petDef(id);
    if (def.starter || state.isPetUnlocked(id)) {
      return const WordGuardEarnResult(message: '已拥有该宠物');
    }
    if (state.shards < def.shardCost) {
      return WordGuardEarnResult(message: '碎片不足（需要 ${def.shardCost}）');
    }
    final Set<String> pets = Set<String>.from(state.unlockedPets)..add(id.name);
    await _persist(
      state.copyWith(
        shards: state.shards - def.shardCost,
        unlockedPets: pets,
        equippedPetId: id.name,
      ),
    );
    _bus.emit(
      RewardEvent(
        kind: RewardKind.pet,
        amount: 1,
        label: def.name,
        source: 'bag',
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
      return WordGuardEarnResult(message: '糖果不足（需要 ${def.candyCost}）');
    }
    final Set<String> pets = Set<String>.from(state.unlockedPets)..add(id.name);
    await _persist(
      state.copyWith(
        candy: state.candy - def.candyCost,
        unlockedPets: pets,
        equippedPetId: id.name,
      ),
    );
    _bus.emit(
      RewardEvent(
        kind: RewardKind.pet,
        amount: 1,
        label: def.name,
        source: 'bag',
      ),
    );
    return WordGuardEarnResult(message: '兑换 ${def.emoji} ${def.name}！');
  }

  Future<WordGuardEarnResult> buyItem(WordGuardItemId id) async {
    final WordGuardItemDef def = itemDef(id);
    if (state.candy < def.candyCost) {
      return WordGuardEarnResult(message: '糖果不足（需要 ${def.candyCost}）');
    }
    final Map<String, int> items = Map<String, int>.from(state.items);
    items[id.name] = (items[id.name] ?? 0) + 1;
    await _persist(
      state.copyWith(candy: state.candy - def.candyCost, items: items),
    );
    _bus.emit(
      RewardEvent(
        kind: RewardKind.item,
        amount: 1,
        label: def.name,
        source: 'bag',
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

  /// 进化是双料消耗：形态碎片 + 进化道具（进化盒），两者都从弹珠台抽。
  ///
  /// T1→T2：碎片 20 + 进化盒 1；T2→T3：碎片 60 + 进化盒 3。
  static int evolutionShardCost(int tier) => switch (tier) {
    1 => 20,
    2 => 60,
    _ => 0,
  };

  static int evolutionBoxCost(int tier) => switch (tier) {
    1 => 1,
    2 => 3,
    _ => 0,
  };

  /// 兼容旧调用点：返回进化盒数量。
  static int evolutionCost(int tier) => evolutionBoxCost(tier);

  /// 进化：先落盘形态，再由界面播演出（避免动画中途被杀导致形态丢失）。
  Future<WordGuardEvolutionOutcome> evolvePet(WordGuardPetId id) async {
    if (!state.isPetUnlocked(id)) {
      return const WordGuardEvolutionOutcome(ok: false, message: '还没有这只伙伴');
    }
    final int tier = state.tierOf(id);
    if (tier >= 3) {
      return const WordGuardEvolutionOutcome(ok: false, message: '已经是最终形态');
    }
    final int boxCost = evolutionBoxCost(tier);
    final int shardCost = evolutionShardCost(tier);
    if (state.boxes < boxCost) {
      return WordGuardEvolutionOutcome(
        ok: false,
        message: '进化道具不足（需要 $boxCost 个，弹珠台可抽）',
      );
    }
    if (state.shards < shardCost) {
      return WordGuardEvolutionOutcome(
        ok: false,
        message: '形态碎片不足（需要 $shardCost，弹珠台可抽）',
      );
    }
    final before = state.profileFor(id);
    final Map<String, int> tiers = Map<String, int>.from(state.petTiers);
    tiers[id.name] = tier + 1;
    await _persist(
      state.copyWith(
        boxes: state.boxes - boxCost,
        shards: state.shards - shardCost,
        petTiers: tiers,
      ),
    );
    return WordGuardEvolutionOutcome(
      ok: true,
      fromTier: tier,
      toTier: tier + 1,
      atkBefore: before.atk,
      atkAfter: state.profileFor(id).atk,
      hpBefore: before.hp,
      hpAfter: state.profileFor(id).hp,
      message: '进化成功',
    );
  }
}

/// 进化结果，供界面播演出。
class WordGuardEvolutionOutcome {
  const WordGuardEvolutionOutcome({
    required this.ok,
    this.fromTier = 1,
    this.toTier = 1,
    this.atkBefore = 0,
    this.atkAfter = 0,
    this.hpBefore = 0,
    this.hpAfter = 0,
    this.message = '',
  });

  final bool ok;
  final int fromTier;
  final int toTier;
  final int atkBefore;
  final int atkAfter;
  final int hpBefore;
  final int hpAfter;
  final String message;
}
