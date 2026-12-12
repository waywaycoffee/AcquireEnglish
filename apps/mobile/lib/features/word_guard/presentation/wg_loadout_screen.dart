import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../words/domain/syllabus_book.dart';
import '../../words/presentation/syllabus_books_provider.dart';
import '../../words/presentation/word_book_provider.dart';
import '../domain/word_guard_models.dart';
import '../domain/word_guard_stages.dart';
import 'game/wg_skin.dart';
import 'wg_rush_battle_screen.dart';

/// 进关前的「今日弹药」：从词库里挑 6–20 个词带上战场。
///
/// 这一局挂铭牌的词怪、首领六题都只从选中的词里出，词卡袋收到的也是这些词。
class WgLoadoutScreen extends ConsumerStatefulWidget {
  const WgLoadoutScreen({
    required this.stage,
    this.bookTitle = '',
    super.key,
  });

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
    _loading = false;
  }

  List<WordGuardCard> _buildPool() {
    final List<WordGuardCard> out = <WordGuardCard>[];
    final Set<String> seen = <String>{};

    void add(String lemma, String gloss) {
      final String w = lemma.trim();
      final String g = gloss.trim();
      if (w.isEmpty || g.isEmpty) return;
      final String key = w.toLowerCase();
      if (!seen.add(key)) return;
      out.add(WordGuardCard(lemma: w, gloss: g));
    }

    try {
      final SyllabusBooksState syllabus = ref.read(syllabusBooksProvider);
      final SyllabusBook? book = syllabus.activeBook;
      if (book != null) {
        for (final SyllabusWord w in book.words) {
          add(w.word, w.gloss);
        }
      }
    } catch (_) {}

    if (out.length < maxWords) {
      try {
        for (final WordEntry e in ref.read(wordBookProvider)) {
          add(
            e.word,
            (e.definitionCn ?? e.offlineDefinitionCn ?? e.definitionEn ?? ''),
          );
        }
      } catch (_) {}
    }

    if (out.length < minWords) {
      add('forest', '森林');
      add('guard', '守卫');
      add('candy', '糖果');
      add('shield', '护盾');
      add('brave', '勇敢的');
      add('whisper', '低语');
    }
    final List<WordGuardCard> list = out.take(240).toList();
    list.shuffle(Random(DateTime.now().millisecondsSinceEpoch % 100000));
    return list;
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
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('最多带 20 个词，先取消一个再选')),
        );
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
          bookTitle: widget.bookTitle,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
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
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(12, 2, 12, 12),
                        itemCount: _pool.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 6),
                        itemBuilder: (BuildContext context, int i) {
                          final WordGuardCard c = _pool[i];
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
                  icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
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
                icon: const Icon(Icons.casino_rounded,
                    size: 16, color: Colors.white),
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
              '挑 6–20 个词带上战场。挂铭牌的单词怪、首领六题、收到的词卡都只出这些词。',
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
                      card.gloss,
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
