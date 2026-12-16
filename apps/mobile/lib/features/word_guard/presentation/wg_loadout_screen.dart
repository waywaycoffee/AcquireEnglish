import '../domain/forest_team.dart';
import 'game/forest_monkey.dart';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:fsrs/fsrs.dart' as fsrs;
import '../../daily_review/domain/daily_review.dart';
import '../../daily_review/presentation/daily_review_provider.dart';
import '../../exam/data/exam_error_book_store.dart';
import '../domain/forest_learning.dart';
import '../domain/word_guard_collectibles.dart';
import 'word_guard_collectibles_provider.dart';
import 'forest_cinema.dart';
import 'fx/mochu_media.dart';
import 'game/wg_pet_actor.dart';
import '../../words/domain/syllabus_book.dart';
import '../../words/presentation/syllabus_books_provider.dart';
import '../../words/presentation/word_book_provider.dart';
import '../domain/word_guard_models.dart';
import '../domain/word_guard_stages.dart';
import '../domain/wg_stage_tier.dart';
import 'game/wg_skin.dart';
import 'wg_rush_battle_screen.dart';

/// 进关前的「今日弹药」：从词库里挑 6–20 个词带上战场。
///
/// 这一局挂铭牌的词怪、首领六题都只从选中的词里出，词卡袋收到的也是这些词。
class WgLoadoutScreen extends ConsumerStatefulWidget {
  const WgLoadoutScreen({required this.stage, this.bookTitle = '', super.key});

  final WordGuardStage stage;
  final String bookTitle;

  @override
  ConsumerState<WgLoadoutScreen> createState() => _WgLoadoutScreenState();
}

class _WgLoadoutScreenState extends ConsumerState<WgLoadoutScreen> {
  static const int minWords = 6;
  static const int maxWords = 20;

  List<WordGuardCard> _pool = const <WordGuardCard>[];
  final Set<String> _picked = <String>{};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    final List<WordGuardCard> pool = _buildPool();
    _pool = pool;
    // 默认带前 6 个，玩家可以再勾到 20 个。
    for (final WordGuardCard c in pool.take(minWords)) {
      _picked.add(c.lemma);
    }
    _party = forestWings(ref.read(wordGuardCollectiblesProvider), null);
    _loading = false;
  }

  late List<WordGuardPetId?> _party;

  List<WordGuardCard> _buildPool() {
    final now = DateTime.now();
    final records = ref.read(dailyReviewProvider).records;
    final due = <WordGuardCard>[];
    final missed = <WordGuardCard>[];
    final recent = <WordGuardCard>[];
    final book = <WordGuardCard>[];
    final favorites = {
      for (final e in ref.read(wordBookProvider))
        if (e.favorite) e.word.toLowerCase(): e,
    };
    final errors = ref.read(examErrorBookProvider).take(40);
    final weak = <String>{};
    for (final error in errors) {
      final wrong = error.wrongAnswer
          .toLowerCase()
          .split(RegExp(r'[^a-z]+'))
          .toSet();
      weak.addAll(
        error.correctAnswer
            .toLowerCase()
            .split(RegExp(r'[^a-z]+'))
            .where((w) => w.length >= 3 && !wrong.contains(w)),
      );
    }
    for (final src in ref.read(reviewSourcesProvider)) {
      if (src.kind != ReviewKind.word || src.answer.trim().isEmpty) continue;
      final lemma = src.question.trim();
      final entry = favorites[lemma.toLowerCase()];
      final r = records[src.key];
      final wrong =
          weak.contains(lemma.toLowerCase()) ||
          r?.lastRating == fsrs.Rating.again.index;
      final ready = r != null && !r.isNew && !r.card.due.isAfter(now);
      final origin = entry?.occurrences.lastOrNull?.course ?? src.sourceLabel;
      final label = wrong
          ? '再练'
          : ready
          ? '到期'
          : entry != null
          ? '收藏'
          : '词书';
      final card = WordGuardCard(
        lemma: lemma,
        gloss: src.answer,
        reviewKey: src.key,
        source: origin.isEmpty ? label : '$label · $origin',
        example: src.english,
        audioUrl: src.audioUrl,
      );
      if (wrong) {
        missed.add(card);
      } else if (ready) {
        due.add(card);
      } else if (entry != null) {
        recent.add(card);
      } else {
        book.add(card);
      }
    }
    recent.sort(
      (a, b) => (favorites[b.lemma.toLowerCase()]?.collectedAtMs ?? 0)
          .compareTo(favorites[a.lemma.toLowerCase()]?.collectedAtMs ?? 0),
    );
    due.sort(
      (a, b) => records[a.reviewKey]!.card.due.compareTo(
        records[b.reviewKey]!.card.due,
      ),
    );
    final SyllabusBook? active = ref.read(syllabusBooksProvider).activeBook;
    if (active != null && !active.isPatternBook) {
      final seen = {
        for (final c in [...book, ...recent, ...due, ...missed])
          c.lemma.toLowerCase(),
      };
      for (final w in active.words) {
        if (seen.add(w.word.toLowerCase()))
          book.add(
            WordGuardCard(
              lemma: w.word,
              gloss: w.gloss,
              source: active.title,
              example: w.example,
            ),
          );
      }
    }
    return forestDeck(
      due: due,
      missed: missed,
      recent: recent,
      book: book,
      rng: Random(),
    );
  }

  List<WordGuardCard> get _selectedCards => <WordGuardCard>[
    for (final WordGuardCard c in _pool)
      if (_picked.contains(c.lemma)) c,
  ];

  void _toggle(WordGuardCard card) {
    setState(() {
      if (_picked.contains(card.lemma)) {
        _picked.remove(card.lemma);
      } else if (_picked.length < maxWords) {
        _picked.add(card.lemma);
      } else {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('最多带 20 个词，先取消一个再选')));
      }
    });
  }

  void _randomPick() {
    final List<WordGuardCard> shuffled = List<WordGuardCard>.from(_pool)
      ..shuffle();
    final int want = min(maxWords, max(minWords, _picked.length));
    setState(() {
      _picked
        ..clear()
        ..addAll(shuffled.take(want).map((WordGuardCard c) => c.lemma));
    });
  }

  void _start() {
    final List<WordGuardCard> deck = _selectedCards;
    if (deck.length < minWords) return;
    Navigator.of(context).pushReplacement<void, void>(
      MaterialPageRoute<void>(
        builder: (_) => WgRushBattleScreen(
          stage: widget.stage,
          forcedDeck: deck,
          party: _party,
          bookTitle: widget.bookTitle,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(wordGuardCollectiblesProvider).combatProfile;
    final int count = _picked.length;
    final bool canStart = count >= minWords && count <= maxWords;
    return Scaffold(
      backgroundColor: WgPalette.night,
      body: WgBackdrop(
        asset: WgLaneArt.ofZone(widget.stage.zoneId),
        scrim: 0.34,
        child: SafeArea(
          child: Column(
            children: <Widget>[
              _header(count),
              SizedBox(
                height: 58,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: [
                    Center(
                      child: ForestPortrait(
                        id: '${profile.pet.id.name}_attack',
                        size: 48,
                        fallback: WgPetActor(
                          petId: profile.pet.id,
                          size: 48,
                          action: WgPetAction.play,
                        ),
                      ),
                    ),
                    Center(
                      child: Text(
                        ' 主战 · ${profile.pet.name}  ',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    ..._chips(
                      ref.watch(wordGuardCollectiblesProvider),
                      _party,
                      setState,
                    ),
                  ],
                ),
              ),
              Text(
                petTalent(profile.pet.id),
                style: const TextStyle(color: Colors.white, fontSize: 12),
              ),
              Text(
                '上阵 ${_party.length + 1}/5 · 每 4 发协射一次',
                style: const TextStyle(color: WgPalette.gold, fontSize: 12),
              ),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(12, 2, 12, 12),
                        itemCount: _pool.length + 1,
                        separatorBuilder: (_, __) => const SizedBox(height: 6),
                        itemBuilder: (BuildContext context, int i) {
                          if (i == 0) return _filmLine(profile.pet.id);
                          final WordGuardCard c = _pool[i - 1];
                          return _WordRow(
                            card: c,
                            selected: _picked.contains(c.lemma),
                            onTap: () => _toggle(c),
                          );
                        },
                      ),
              ),
              _startBar(count, canStart),
            ],
          ),
        ),
      ),
    );
  }

  Widget _filmLine(WordGuardPetId pet) {
    return Material(
      color: Colors.black38,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: <Widget>[
            for (final String id in <String>[
              pet.name,
              ...widget.stage.enemyPool,
              'boss${widget.stage.zoneId}',
            ])
              Expanded(
                child: InkWell(
                  onTap: () => openForestCinema(context, initial: id),
                  child: Column(
                    children: <Widget>[
                      ForestPortrait(
                        id: id,
                        size: 46,
                        fallback: SizedBox.square(
                          dimension: 46,
                          child: ForestFilm.byId(id).poster(46),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          const Icon(
                            Icons.play_arrow_rounded,
                            size: 13,
                            color: WgPalette.gold,
                          ),
                          Flexible(
                            child: Text(
                              ForestFilm.byId(id).title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _header(int count) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Material(
                color: Colors.black38,
                shape: const CircleBorder(),
                child: IconButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(
                    Icons.arrow_back_rounded,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Text(
                      '今日弹药',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        shadows: <Shadow>[
                          Shadow(color: Colors.black54, blurRadius: 3),
                        ],
                      ),
                    ),
                    Text(
                      '${zoneOf(widget.stage.zoneId).name} · 第 ${widget.stage.indexInZone} 关',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                onPressed: _randomPick,
                icon: const Icon(
                  Icons.casino_rounded,
                  size: 16,
                  color: Colors.white,
                ),
                label: const Text(
                  '随机',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.34),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Text(
              '推荐 3 个到期词、2 个薄弱词、1 个收藏词，不足自动补齐。可选 6–20 个，长按看例句。',
              style: TextStyle(
                color: Colors.white,
                fontSize: 11,
                height: 1.4,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _startBar(int count, bool canStart) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      color: Colors.black.withValues(alpha: 0.36),
      child: Row(
        children: <Widget>[
          Text(
            '$count / $maxWords',
            style: TextStyle(
              color: canStart ? Colors.white : const Color(0xFFFFC9A8),
              fontSize: 14,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            canStart ? '已带弹' : '至少选 $minWords 个',
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
          const Spacer(),
          SizedBox(
            width: 168,
            child: WgButton(
              label: '带弹出发',
              icon: const Icon(Icons.play_arrow_rounded, size: 18),
              height: 46,
              onPressed: canStart ? _start : null,
            ),
          ),
        ],
      ),
    );
  }
}

class _WordRow extends StatelessWidget {
  const _WordRow({
    required this.card,
    required this.selected,
    required this.onTap,
  });

  final WordGuardCard card;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? const Color(0xFF3E6B44) : const Color(0xCC1B241C),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        onLongPress: () => showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(card.lemma),
            content: SingleChildScrollView(
              child: Text(
                [
                  card.gloss,
                  card.example,
                  card.source,
                ].where((v) => v.isNotEmpty).join('\n\n'),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('知道了'),
              ),
            ],
          ),
        ),

        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? WgPalette.gold : Colors.white24,
              width: selected ? 1.6 : 1,
            ),
          ),
          child: Row(
            children: <Widget>[
              Icon(
                selected
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked,
                size: 20,
                color: selected ? WgPalette.gold : Colors.white38,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      card.lemma,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      '${card.gloss}  ·  ${card.source}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Words that enter a run: today's new cards, words saved today, and due cards.
List<WordGuardCard> todayBattleDeck(WidgetRef ref) {
  final DateTime now = ref.read(reviewClockProvider)();
  final DailyReviewState state = ref.read(dailyReviewProvider);
  final List<ReviewSource> sources = ref.read(reviewSourcesProvider);
  final Map<String, ReviewSource> byKey = <String, ReviewSource>{
    for (final ReviewSource source in sources) source.key: source,
  };
  final ReviewPlan plan = state.plan(sources, now);
  WordGuardCard? word(ReviewSource? source, String label) {
    if (source == null || source.kind != ReviewKind.word) return null;
    final String lemma = source.question.trim();
    final String gloss = source.answer.trim();
    if (lemma.isEmpty || gloss.isEmpty) return null;
    return WordGuardCard(
      lemma: lemma,
      gloss: gloss,
      reviewKey: source.key,
      source: label,
      example: source.english,
      audioUrl: source.audioUrl,
    );
  }

  final DateTime start = DateTime(now.year, now.month, now.day);
  final DateTime end = start.add(const Duration(days: 1));
  final List<WordGuardCard> collected = <WordGuardCard>[];
  for (final WordEntry entry in ref.read(wordBookProvider)) {
    final int? ms = entry.collectedAtMs;
    if (!entry.favorite || ms == null) continue;
    final DateTime at = DateTime.fromMillisecondsSinceEpoch(ms);
    if (at.isBefore(start) || !at.isBefore(end)) continue;
    final String gloss =
        (entry.definitionCn ??
                entry.offlineDefinitionCn ??
                entry.definitionEn ??
                '')
            .trim();
    if (entry.word.trim().isEmpty || gloss.isEmpty) continue;
    collected.add(
      WordGuardCard(lemma: entry.word.trim(), gloss: gloss, source: '今天收藏'),
    );
  }
  return assembleTodayBattle(
    due: <WordGuardCard>[
      for (final ReviewRecord record in plan.due)
        if (word(byKey[record.key], '到期') case final WordGuardCard card) card,
    ],
    toLearn: <WordGuardCard>[
      for (final ReviewRecord record in plan.waiting.take(plan.newAvailable))
        if (word(byKey[record.key], '今天要背') case final WordGuardCard card) card,
    ],
    collectedToday: collected,
  );
}

void openTodayBattle(
  BuildContext context,
  WidgetRef ref,
  WordGuardStage stage, {
  WgStageTier tier = WgStageTier.normal,
  bool replace = false,
  bool endless = false,
}) async {
  final List<WordGuardCard> deck = todayBattleDeck(ref);
  if (deck.isEmpty) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('今天还没有要背、刚收藏或到期的词')));
    return;
  }
  final state = ref.read(wordGuardCollectiblesProvider);
  if (endless && !state.canSurvive) return;
  final party = forestWings(state, null);
  if (party.length > 1 || state.hasMonkey || endless) {
    final ready = await showModalBottomSheet<bool>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheet) => StatefulBuilder(
        builder: (_, update) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  endless
                      ? '每日无尽 · ${stage.bossName}'
                      : '第 ${stage.id} 关 · ${stage.bossName}',
                  style: Theme.of(sheet).textTheme.titleLarge,
                ),
                if (endless)
                  Text('今日最佳 ${state.bestOn(DateTime.now())} 波 · 每 5 波挑战首领'),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final id in (endless ? forestKinds : stage.enemyPool))
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ForestPortrait(
                            id: id,
                            size: 48,
                            fallback: Image.asset(
                              forestEnemies[id]!.$2,
                              width: 48,
                            ),
                          ),
                          Text(forestEnemies[id]!.$1),
                        ],
                      ),
                  ],
                ),
                const Divider(),
                Text(
                  '主战 · ${state.combatProfile.pet.name}    上阵 ${party.length + 1}/5',
                ),
                Wrap(spacing: 6, children: _chips(state, party, update)),
                for (final id in party)
                  Text(
                    id == null
                        ? '孙猴子 · 每 12 发召唤两个金影，连续协射 1.25 秒'
                        : petTalent(id),
                  ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => Navigator.pop(sheet, true),
                    child: const Text('出战'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!context.mounted || ready != true) return;
  }
  final Route<void> route = MaterialPageRoute<void>(
    builder: (_) => WgRushBattleScreen(
      stage: stage,
      forcedDeck: deck,
      tier: tier,
      party: party,
      endless: endless,
    ),
  );
  if (replace) {
    Navigator.of(context).pushReplacement<void, void>(route);
  } else {
    Navigator.of(context).push<void>(route);
  }
}

List<Widget> _chips(
  WordGuardCollectiblesState state,
  List<WordGuardPetId?> party,
  StateSetter update,
) => [
  for (final id in <WordGuardPetId?>[
    if (state.hasMonkey) null,
    for (final p in state.combatProfile.supportPets) p.id,
  ])
    FilterChip(
      selected: party.contains(id),
      avatar: id == null ? const ForestMonkey(size: 24) : null,
      label: Text(id == null ? '孙猴子' : petDef(id).name),
      onSelected: party.length >= 4 && !party.contains(id)
          ? null
          : (on) => update(() {
              if (on) {
                party.add(id);
              } else {
                party.remove(id);
              }
            }),
    ),
];
