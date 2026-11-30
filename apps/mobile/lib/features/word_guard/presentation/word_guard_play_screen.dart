import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fsrs/fsrs.dart' as fsrs;

import '../../daily_review/domain/daily_review.dart';
import '../../daily_review/domain/memory_item.dart';
import '../../daily_review/presentation/daily_review_provider.dart';
import '../../shared/data/word_pronunciation_service.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../words/domain/syllabus_book.dart';
import '../../words/domain/word_review_settings.dart';
import '../../words/presentation/syllabus_books_provider.dart';
import '../../words/presentation/word_book_provider.dart';
import '../domain/word_guard_assets.dart';
import '../domain/word_guard_collectibles.dart';
import '../domain/word_guard_models.dart';
import '../domain/word_guard_td.dart';
import 'word_guard_bag_sheet.dart';
import 'word_guard_collectibles_provider.dart';
import 'word_guard_result_screen.dart';

/// Real-time lane TD: monsters leave 词汇之门; floating answers fire pet skills.
/// Quiz never pauses the match — chips sit on the battlefield.
class WordGuardPlayScreen extends ConsumerStatefulWidget {
  const WordGuardPlayScreen({
    this.forcedDeck,
    this.bookTitle = '',
    this.miniMode = false,
    super.key,
  });

  final List<WordGuardCard>? forcedDeck;
  final String bookTitle;

  /// Post-learning / review mini-game: no bag, no cultivation, larger type.
  final bool miniMode;

  static const int defaultWordCount = 10;
  static const int breachPenalty = 22;

  @override
  ConsumerState<WordGuardPlayScreen> createState() =>
      _WordGuardPlayScreenState();
}

class _WordGuardPlayScreenState extends ConsumerState<WordGuardPlayScreen>
    with SingleTickerProviderStateMixin {
  final Random _rng = Random();
  late final Ticker _ticker;

  List<WordGuardCard> _deck = <WordGuardCard>[];
  int _spawnIndex = 0;
  int _clearedWords = 0;
  int _correct = 0;
  int _barrier = 100;
  int _barrierMax = 100;
  WordGuardCombatProfile? _combat;
  String _bookTitle = '';
  String? _loadError;
  bool _loading = true;
  bool _finished = false;
  bool _speaking = false;
  bool _picking = false;
  String? _picked;
  bool _pickedCorrect = false;
  List<String> _options = <String>[];

  final List<WordGuardMonster> _monsters = <WordGuardMonster>[];
  final List<WordGuardProjectile> _shots = <WordGuardProjectile>[];
  Duration _lastTick = Duration.zero;
  double _spawnCooldown = 0.6;
  int _idSeq = 0;
  String? _fxText;
  Color _fxColor = AppDesignTokens.brandGreen;

  WordGuardMonster? get _focusMonster {
    final List<WordGuardMonster> alive = _monsters
        .where((WordGuardMonster m) => !m.dead && !m.answered)
        .toList(growable: false);
    if (alive.isEmpty) return null;
    alive.sort(
      (WordGuardMonster a, WordGuardMonster b) =>
          b.progress.compareTo(a.progress),
    );
    return alive.first;
  }

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick)..start();
    unawaited(_bootstrap());
  }

  void _applyCombatFromBag() {
    final WordGuardCombatProfile combat = widget.miniMode
        ? wordGuardMiniCombatProfile()
        : ref.read(wordGuardCollectiblesProvider).combatProfile;
    _combat = combat;
    _barrierMax = combat.barrierMax;
    _barrier = combat.barrierMax;
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    final List<WordGuardCard>? forced = widget.forcedDeck;
    if (forced != null && forced.isNotEmpty) {
      final List<WordGuardCard> deck = List<WordGuardCard>.from(forced)
        ..shuffle(_rng);
      _applyCombatFromBag();
      setState(() {
        _deck = deck;
        _bookTitle = widget.bookTitle.isEmpty ? '错题复盘' : widget.bookTitle;
        _loading = false;
      });
      _spawnNext(force: true);
      return;
    }

    final SyllabusBooksState syllabus = ref.read(syllabusBooksProvider);
    final SyllabusBook? book = syllabus.activeBook;
    final List<WordGuardCard> pool = <WordGuardCard>[];

    if (book != null && book.words.isNotEmpty) {
      for (final SyllabusWord w in book.words) {
        final String lemma = normalizeWord(w.word);
        if (lemma.isEmpty) continue;
        pool.add(
          WordGuardCard(
            lemma: lemma,
            gloss: w.gloss,
            audioUrl: w.preferredAudioUrl,
          ),
        );
      }
      _bookTitle = book.title;
    }

    if (pool.length < 4) {
      for (final WordEntry entry in ref.read(wordBookProvider)) {
        final String lemma = normalizeWord(entry.word);
        if (lemma.isEmpty) continue;
        if (pool.any((WordGuardCard c) => c.lemma == lemma)) continue;
        final String gloss = (entry.definitionCn ??
                entry.offlineDefinitionCn ??
                entry.definitionEn ??
                '')
            .trim();
        pool.add(WordGuardCard(lemma: lemma, gloss: gloss));
      }
      if (_bookTitle.isEmpty) _bookTitle = '我的单词本';
    }

    if (pool.length < 4) {
      pool.addAll(_fallbackDeck());
      if (_bookTitle.isEmpty) _bookTitle = '入门词库';
    }

    pool.shuffle(_rng);
    final int take =
        min(WordGuardPlayScreen.defaultWordCount, max(4, pool.length));
    final List<WordGuardCard> deck = pool.take(take).toList(growable: false);

    if (!mounted) return;
    _applyCombatFromBag();
    setState(() {
      _deck = deck;
      _loading = false;
      _loadError = deck.length < 4 ? '词太少，请先选词书或收藏单词' : null;
    });
    if (_loadError == null) {
      _spawnNext(force: true);
    }
  }

  List<WordGuardCard> _fallbackDeck() {
    const List<(String, String)> seed = <(String, String)>[
      ('apple', '苹果'),
      ('apply', '申请；应用'),
      ('apron', '围裙'),
      ('ample', '充足的'),
      ('forest', '森林'),
      ('guard', '守卫'),
      ('listen', '听'),
      ('word', '单词'),
      ('brave', '勇敢的'),
      ('green', '绿色的'),
      ('portal', '大门；传送门'),
      ('shield', '盾牌；屏障'),
    ];
    return <WordGuardCard>[
      for (final (String w, String g) in seed)
        WordGuardCard(lemma: w, gloss: g),
    ];
  }

  List<String> _buildOptions(String target) {
    final Set<String> opts = <String>{target};
    final List<String> pool = _deck
        .map((WordGuardCard c) => c.lemma)
        .where((String w) => w != target)
        .toList(growable: false)
      ..shuffle(_rng);
    // Keep choices light — game first, not a vocab exam.
    for (final String w in pool) {
      if (opts.length >= 3) break;
      opts.add(w);
    }
    for (final String pad in <String>[
      '${target}s',
      '${target}ed',
      'un$target',
    ]) {
      if (opts.length >= 3) break;
      if (pad != target && pad.length > 2) opts.add(pad);
    }
    final List<String> list = opts.toList(growable: false)..shuffle(_rng);
    return list.take(3).toList(growable: false);
  }

  void _refreshOptionsForFocus() {
    final WordGuardMonster? m = _focusMonster;
    if (m == null) {
      _options = <String>[];
      return;
    }
    if (_picking && _picked != null) return;
    _options = _buildOptions(m.card.lemma);
  }

  void _spawnNext({bool force = false}) {
    if (_finished || _spawnIndex >= _deck.length) return;
    final int unanswered =
        _monsters.where((WordGuardMonster m) => !m.dead && !m.answered).length;
    if (!force && unanswered >= 2) return;

    final WordGuardCard card = _deck[_spawnIndex++];
    final double speed = 0.038 + _rng.nextDouble() * 0.02 + (_spawnIndex * 0.002);
    _monsters.add(
      WordGuardMonster(
        id: 'm${_idSeq++}',
        card: card,
        speed: speed.clamp(0.035, 0.09),
        hp: 1,
        maxHp: 1,
      ),
    );
    _spawnCooldown = 1.8 + _rng.nextDouble() * 1.2;
    _refreshOptionsForFocus();
    unawaited(_speakFocus());
  }

  Future<void> _speakFocus() async {
    final WordGuardMonster? m = _focusMonster;
    if (m == null || _speaking) return;
    setState(() => _speaking = true);
    try {
      await ref.read(wordPronunciationServiceProvider).speak(
            m.card.lemma,
            recordedUrl: m.card.audioUrl.isEmpty ? null : m.card.audioUrl,
            forceCloud: true,
          );
    } catch (_) {}
    if (mounted) setState(() => _speaking = false);
  }

  void _onTick(Duration elapsed) {
    if (_loading || _loadError != null || _finished) return;
    final Duration delta = elapsed - _lastTick;
    _lastTick = elapsed;
    final double dt = (delta.inMicroseconds / 1e6).clamp(0.0, 0.05);
    if (dt <= 0) return;

    bool dirty = false;

    _spawnCooldown -= dt;
    if (_spawnCooldown <= 0) {
      _spawnNext();
      dirty = true;
    }

    for (final WordGuardMonster m in List<WordGuardMonster>.from(_monsters)) {
      if (m.dead) continue;
      m.progress += m.speed * dt;
      if (m.progress >= 1.0) {
        m.progress = 1.0;
        unawaited(_onBreach(m));
        dirty = true;
      } else {
        dirty = true;
      }
    }

      for (final WordGuardProjectile p in List<WordGuardProjectile>.from(_shots)) {
      p.t += dt * 2.8;
      if (p.t >= 1.0) {
        final WordGuardMonster? target = _monsterById(p.targetId);
        if (target != null && !target.dead) {
          target.hp -= p.power;
          if (target.hp <= 0) {
            target.hp = 0;
            _clearedWords += 1;
            _showFx('击败！', AppDesignTokens.brandGreen);
          }
        }
        _shots.remove(p);
        dirty = true;
      } else {
        dirty = true;
      }
    }

    _monsters.removeWhere((WordGuardMonster m) => m.dead);

    if (_spawnIndex >= _deck.length &&
        _monsters.isEmpty &&
        _shots.isEmpty &&
        !_finished) {
      _finish(cleared: _barrier > 0);
      return;
    }

    if (dirty && mounted) setState(() {});
  }

  WordGuardMonster? _monsterById(String id) {
    for (final WordGuardMonster m in _monsters) {
      if (m.id == id) return m;
    }
    return null;
  }

  final List<WordGuardCard> _wrong = <WordGuardCard>[];

  Future<void> _onBreach(WordGuardMonster m) async {
    if (m.dead || m.answered) {
      m.hp = 0;
      return;
    }
    m.answered = true;
    m.hp = 0;
    final bool shielded = await ref
        .read(wordGuardCollectiblesProvider.notifier)
        .consumeItem(WordGuardItemId.shieldCharm);
    if (!mounted || _finished) return;
    final WordGuardCombatProfile combat =
        _combat ?? ref.read(wordGuardCollectiblesProvider).combatProfile;
    final int raw = WordGuardPlayScreen.breachPenalty;
    final int hit = combat.absorbBreach(raw);
    setState(() {
      _wrong.add(m.card);
      if (!shielded) {
        _barrier = (_barrier - hit).clamp(0, _barrierMax);
      }
      _showFx(
        shielded ? '护盾抵挡！' : '屏障 -$hit',
        shielded ? AppDesignTokens.brandGreen : AppDesignTokens.dangerText,
      );
      _refreshOptionsForFocus();
    });
    unawaited(_gradeListen(m.card, good: false));
    if (_barrier <= 0) {
      _finish(cleared: false);
    }
  }

  void _showFx(String text, Color color) {
    _fxText = text;
    _fxColor = color;
    Future<void>.delayed(const Duration(milliseconds: 700), () {
      if (!mounted) return;
      if (_fxText == text) setState(() => _fxText = null);
    });
  }

  Future<void> _onPick(String option) async {
    if (_picking || _finished) return;
    final WordGuardMonster? m = _focusMonster;
    if (m == null) return;

    final bool ok =
        option.trim().toLowerCase() == m.card.lemma.trim().toLowerCase();
    setState(() {
      _picking = true;
      _picked = option;
      _pickedCorrect = ok;
    });

    final WordGuardCombatProfile combat =
        _combat ?? ref.read(wordGuardCollectiblesProvider).combatProfile;

    if (ok) {
      m.answered = true;
      m.speed = 0;
      _correct += 1;
      // Lead pet always fires; collected supports join in — power from daily bag.
      _shots.add(
        WordGuardProjectile(
          id: 'p${_idSeq++}',
          fromLeft: true,
          targetId: m.id,
          power: combat.atk,
          emoji: '🔥',
        ),
      );
      for (int i = 0; i < combat.supportPets.length; i++) {
        final WordGuardPetDef s = combat.supportPets[i];
        _shots.add(
          WordGuardProjectile(
            id: 'p${_idSeq++}',
            fromLeft: i.isEven,
            targetId: m.id,
            power: s.baseAtk ~/ 2,
            emoji: s.emoji,
          ),
        );
      }
      _showFx('${combat.pet.emoji} ${combat.stageLabel}出击！', AppDesignTokens.brandGreen);
      unawaited(_gradeListen(m.card, good: true));
    } else {
      // Miss = pure game pressure (speed), light chip; armor from daily pets.
      m.speed = (m.speed * 1.45).clamp(0.035, 0.14);
      final int chip = combat.absorbBreach(10);
      setState(() {
        _barrier = (_barrier - chip).clamp(0, _barrierMax);
        _showFx('冲刺！屏障 -$chip', AppDesignTokens.dangerText);
      });
      if (!_wrong.any((WordGuardCard c) => c.lemma == m.card.lemma)) {
        _wrong.add(m.card);
      }
      unawaited(_gradeListen(m.card, good: false));
      if (_barrier <= 0) {
        _finish(cleared: false);
        return;
      }
    }

    await Future<void>.delayed(const Duration(milliseconds: 380));
    if (!mounted || _finished) return;
    setState(() {
      _picking = false;
      _picked = null;
      _pickedCorrect = false;
      _refreshOptionsForFocus();
    });
    if (_focusMonster != null) unawaited(_speakFocus());
  }

  Future<void> _gradeListen(WordGuardCard card, {required bool good}) async {
    final String lemma = normalizeWord(card.lemma);
    if (lemma.isEmpty) return;
    try {
      await ref.read(dailyReviewProvider.notifier).ingestMemoryItem(
            MemoryItem(
              key: vocabFsrsKey(lemma, WordPracticeMode.listen),
              kind: ReviewKind.word,
              question: lemma,
              answer: card.gloss.isEmpty ? lemma : card.gloss,
              english: lemma,
              chinese: card.gloss,
              sourceLabel: '单词守卫森林 · $_bookTitle',
              origin: 'word_guard_forest',
            ),
            markLearned: good,
            softGrade: good ? fsrs.Rating.good : fsrs.Rating.again,
          );
    } catch (_) {
      try {
        if (!good) {
          ref.read(wordBookProvider.notifier).enrollForReview(lemma);
        }
      } catch (_) {}
    }
  }

  void _finish({required bool cleared}) {
    if (_finished) return;
    _finished = true;
    _ticker.stop();
    final WordGuardResult result = WordGuardResult(
      total: _deck.length,
      correctCount: _correct,
      wrongWords: List<WordGuardCard>.from(_wrong),
      barrierHp: _barrier,
      barrierMax: _barrierMax,
      cleared: cleared && _barrier > 0,
      bookTitle: _bookTitle,
    );
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => WordGuardResultScreen(result: result),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final WordGuardCollectiblesState bag =
        ref.watch(wordGuardCollectiblesProvider);
    final WordGuardCombatProfile combat = _combat ??
        (widget.miniMode
            ? wordGuardMiniCombatProfile()
            : bag.combatProfile);
    final WordGuardMonster? focus = _focusMonster;

    return Scaffold(
      backgroundColor: AppDesignTokens.softWhite,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null
              ? _ErrorBody(message: _loadError!)
              : Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    _Battlefield(
                      monsters: _monsters,
                      shots: _shots,
                      combat: combat,
                    ),
                    SafeArea(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
                        child: _HudBar(
                          barrier: _barrier,
                          barrierMax: _barrierMax,
                          cleared: _clearedWords,
                          total: _deck.length,
                          combat: combat,
                          miniMode: widget.miniMode,
                          onBack: () => Navigator.of(context).maybePop(),
                          onBag: widget.miniMode
                              ? null
                              : () => unawaited(
                                    showWordGuardBagSheet(context),
                                  ),
                        ),
                      ),
                    ),
                    if (_fxText != null)
                      Align(
                        alignment: const Alignment(0, -0.15),
                        child: IgnorePointer(
                          child: AnimatedOpacity(
                            opacity: 1,
                            duration: const Duration(milliseconds: 120),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: _fxColor.withValues(alpha: 0.92),
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Text(
                                _fxText!,
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w900,
                                  fontSize: widget.miniMode ? 24 : 18,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    // Floating quiz — overlaid on battlefield, no modal interrupt.
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: SafeArea(
                        child: _FloatingQuiz(
                          glossHint: focus?.card.gloss ?? '',
                          options: _options,
                          speaking: _speaking,
                          picked: _picked,
                          pickedCorrect: _pickedCorrect,
                          locked: _picking || focus == null,
                          largeType: widget.miniMode,
                          onPlay: () => unawaited(_speakFocus()),
                          onPick: (String o) => unawaited(_onPick(o)),
                        ),
                      ),
                    ),
                  ],
                ),
    );
  }
}

class _HudBar extends StatelessWidget {
  const _HudBar({
    required this.barrier,
    required this.barrierMax,
    required this.cleared,
    required this.total,
    required this.combat,
    required this.onBack,
    required this.miniMode,
    this.onBag,
  });

  final int barrier;
  final int barrierMax;
  final int cleared;
  final int total;
  final WordGuardCombatProfile combat;
  final VoidCallback onBack;
  final bool miniMode;
  final VoidCallback? onBag;

  @override
  Widget build(BuildContext context) {
    final double ratio = barrierMax <= 0 ? 0 : barrier / barrierMax;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          children: <Widget>[
            IconButton(
              onPressed: onBack,
              icon: Icon(Icons.arrow_back_rounded,
                  color: AppDesignTokens.textPrimary),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    miniMode ? '守护屏障  $barrier/$barrierMax' : '森林屏障  $barrier/$barrierMax',
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      color: AppDesignTokens.textPrimary,
                      fontSize: miniMode ? 17 : 13,
                    ),
                  ),
                  const SizedBox(height: 4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: ratio.clamp(0.0, 1.0),
                      minHeight: miniMode ? 12 : 8,
                      backgroundColor: AppDesignTokens.softGray,
                      color: AppDesignTokens.brandGreen,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            _Chip(text: '${cleared}/$total'),
            if (onBag != null)
              IconButton(
                tooltip: '森林背包',
                onPressed: onBag,
                icon: Icon(Icons.inventory_2_outlined,
                    color: AppDesignTokens.textPrimary),
              ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(left: 48, right: 12),
          child: Row(
            children: <Widget>[
              WordGuardSprite(
                asset: WordGuardAssets.pet(combat.pet.id),
                size: miniMode ? 28 : 22,
                fallbackEmoji: combat.pet.emoji,
              ),
              const SizedBox(width: 6),
              Text(
                miniMode ? '守卫蛙出击' : combat.stageLabel,
                style: TextStyle(
                  fontWeight: FontWeight.w900,
                  color: AppDesignTokens.brandGreen,
                  fontSize: miniMode ? 15 : 12,
                ),
              ),
              const SizedBox(width: 10),
              Text(
                miniMode
                    ? '点选开火'
                    : 'ATK ${combat.atk} · HP ${combat.hp} · 甲 ${combat.armor}',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppDesignTokens.textSecondary,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontWeight: FontWeight.w800,
          color: AppDesignTokens.textPrimary,
          fontSize: 12,
        ),
      ),
    );
  }
}

class _Battlefield extends StatelessWidget {
  const _Battlefield({
    required this.monsters,
    required this.shots,
    required this.combat,
  });

  final List<WordGuardMonster> monsters;
  final List<WordGuardProjectile> shots;
  final WordGuardCombatProfile combat;

  @override
  Widget build(BuildContext context) {
    final bool dark = AppDesignTokens.isDark;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: dark
              ? const <Color>[Color(0xFF14261C), Color(0xFF0B1214)]
              : const <Color>[Color(0xFF9CCC65), Color(0xFFC8E6C9), Color(0xFFE8F5E9)],
        ),
      ),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints c) {
          final double w = c.maxWidth;
          final double h = c.maxHeight;
          final double laneTop = h * 0.18;
          final double laneBottom = h * 0.62;
          final double petY = h * 0.58;
          final double scale = combat.scale;
          final WordGuardPetDef? ally =
              combat.supportPets.isEmpty ? null : combat.supportPets.first;

          return Stack(
            fit: StackFit.expand,
            children: <Widget>[
              Positioned.fill(
                child: Opacity(
                  opacity: dark ? 0.55 : 0.72,
                  child: Image.asset(
                    WordGuardAssets.tdBg,
                    fit: BoxFit.cover,
                    alignment: const Alignment(0, -0.2),
                    errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                  ),
                ),
              ),
              Positioned(
                top: h * 0.06,
                left: w * 0.5 - 64,
                child: Column(
                  children: <Widget>[
                    WordGuardSprite(
                      asset: WordGuardAssets.portal,
                      size: 128,
                      fallbackEmoji: '🚪',
                    ),
                    Text(
                      '词汇之门',
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 15,
                        color: dark ? Colors.white : const Color(0xFF1B5E20),
                        shadows: const <Shadow>[
                          Shadow(blurRadius: 6, color: Colors.black26),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Positioned(
                top: laneTop,
                left: w * 0.5 - 28,
                child: Container(
                  width: 56,
                  height: laneBottom - laneTop,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(28),
                    color: Colors.brown.withValues(alpha: dark ? 0.25 : 0.18),
                  ),
                ),
              ),
              Positioned(
                top: laneBottom,
                left: w * 0.2,
                right: w * 0.2,
                child: Container(
                  height: 6,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(4),
                    color: AppDesignTokens.brandGreen.withValues(alpha: 0.85),
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: AppDesignTokens.brandGreen.withValues(alpha: 0.4),
                        blurRadius: 12,
                      ),
                    ],
                  ),
                ),
              ),
              Positioned(
                left: w * 0.08,
                top: petY,
                child: _PetActor(
                  asset: WordGuardAssets.pet(combat.pet.id),
                  emoji: combat.pet.emoji,
                  name: combat.pet.name,
                  hp: combat.hp,
                  armor: combat.armor,
                  scale: scale,
                  stageLabel: combat.stageLabel,
                ),
              ),
              if (ally != null)
                Positioned(
                  right: w * 0.08,
                  top: petY,
                  child: _PetActor(
                    asset: WordGuardAssets.pet(ally.id),
                    emoji: ally.emoji,
                    name: ally.name,
                    hp: ally.baseHp,
                    armor: ally.baseArmor,
                    scale: scale * 0.9,
                    stageLabel: '助战',
                  ),
                ),
              for (final WordGuardMonster m in monsters)
                if (!m.dead)
                  Positioned(
                    left: w * 0.5 - 28,
                    top: laneTop + (laneBottom - laneTop) * m.progress - 8,
                    child: _MonsterActor(
                      elite: m.speed > 0.07,
                      lemmaHint: m.answered ? '' : '?',
                    ),
                  ),
              for (final WordGuardProjectile p in shots)
                Builder(
                  builder: (BuildContext context) {
                    WordGuardMonster? target;
                    for (final WordGuardMonster m in monsters) {
                      if (m.id == p.targetId) {
                        target = m;
                        break;
                      }
                    }
                    final double ty = target == null
                        ? laneBottom
                        : laneTop + (laneBottom - laneTop) * target.progress;
                    final double sx = p.fromLeft ? w * 0.18 : w * 0.82;
                    final double sy = petY + 24;
                    final double ex = w * 0.5;
                    final double x = sx + (ex - sx) * p.t;
                    final double y = sy + (ty - sy) * p.t;
                    return Positioned(
                      left: x - 10,
                      top: y - 10,
                      child: Text(p.emoji, style: const TextStyle(fontSize: 20)),
                    );
                  },
                ),
            ],
          );
        },
      ),
    );
  }
}

class _PetActor extends StatelessWidget {
  const _PetActor({
    required this.asset,
    required this.emoji,
    required this.name,
    required this.hp,
    required this.armor,
    required this.scale,
    required this.stageLabel,
  });

  final String asset;
  final String emoji;
  final String name;
  final int hp;
  final int armor;
  final double scale;
  final String stageLabel;

  @override
  Widget build(BuildContext context) {
    final bool glow = stageLabel != '幼年' && stageLabel != '助战';
    return Transform.scale(
      scale: scale,
      child: Column(
        children: <Widget>[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: AppDesignTokens.appWhite.withValues(alpha: 0.9),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppDesignTokens.borderGray),
            ),
            child: Text(
              '$hp HP · $armor 甲',
              style: TextStyle(
                color: AppDesignTokens.textPrimary,
                fontWeight: FontWeight.w800,
                fontSize: 10,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: AppDesignTokens.brandGreen.withValues(alpha: 0.85),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              stageLabel,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w900,
                fontSize: 10,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Stack(
            alignment: Alignment.bottomCenter,
            children: <Widget>[
              WordGuardSprite(
                asset: WordGuardAssets.pedestal,
                size: 64,
                fallbackEmoji: '',
              ),
              Container(
                width: 84,
                height: 84,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppDesignTokens.appWhite.withValues(alpha: 0.55),
                  border: Border.all(
                    color: glow
                        ? AppDesignTokens.brandGreen
                        : AppDesignTokens.borderGray,
                    width: glow ? 3 : 1.5,
                  ),
                  boxShadow: glow
                      ? <BoxShadow>[
                          BoxShadow(
                            color: AppDesignTokens.brandGreen
                                .withValues(alpha: 0.45),
                            blurRadius: 16,
                          ),
                        ]
                      : null,
                ),
                child: WordGuardSprite(
                  asset: asset,
                  size: 72,
                  fallbackEmoji: emoji,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            name,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 12,
              color: AppDesignTokens.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

class _MonsterActor extends StatelessWidget {
  const _MonsterActor({
    required this.elite,
    required this.lemmaHint,
  });

  final bool elite;
  final String lemmaHint;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        if (lemmaHint.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: Colors.black54,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              lemmaHint,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 11,
              ),
            ),
          ),
        WordGuardSprite(
          asset: elite ? WordGuardAssets.mobElite : WordGuardAssets.mobSlime,
          size: elite ? 56 : 48,
          fallbackEmoji: elite ? '👾' : '🟢',
        ),
      ],
    );
  }
}

class _FloatingQuiz extends StatelessWidget {
  const _FloatingQuiz({
    required this.glossHint,
    required this.options,
    required this.speaking,
    required this.picked,
    required this.pickedCorrect,
    required this.locked,
    required this.largeType,
    required this.onPlay,
    required this.onPick,
  });

  final String glossHint;
  final List<String> options;
  final bool speaking;
  final String? picked;
  final bool pickedCorrect;
  final bool locked;
  final bool largeType;
  final VoidCallback onPlay;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(largeType ? 10 : 14, 0, largeType ? 10 : 14, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Material(
            color: AppDesignTokens.appWhite.withValues(alpha: 0.9),
            borderRadius: BorderRadius.circular(20),
            elevation: 6,
            shadowColor: Colors.black38,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                largeType ? 14 : 12,
                largeType ? 14 : 10,
                largeType ? 14 : 12,
                largeType ? 14 : 12,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Text(
                        '听音辨词',
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: largeType ? 22 : 15,
                          color: AppDesignTokens.textPrimary,
                        ),
                      ),
                      const Spacer(),
                      if (glossHint.isNotEmpty)
                        Flexible(
                          child: Text(
                            glossHint,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: largeType ? 15 : 12,
                              fontWeight: FontWeight.w700,
                              color: AppDesignTokens.textSecondary,
                            ),
                          ),
                        ),
                      IconButton(
                        onPressed: locked ? null : onPlay,
                        iconSize: largeType ? 32 : 24,
                        icon: Icon(
                          speaking
                              ? Icons.volume_up_rounded
                              : Icons.volume_up_outlined,
                          color: AppDesignTokens.brandGreen,
                        ),
                      ),
                    ],
                  ),
                  Text(
                    largeType ? '选对就开火！' : '点选开火 · 宠物体力看日常收集',
                    style: TextStyle(
                      fontSize: largeType ? 16 : 11,
                      fontWeight: FontWeight.w800,
                      color: AppDesignTokens.textSecondary,
                    ),
                  ),
                  SizedBox(height: largeType ? 12 : 8),
                  if (options.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        '等待下一波…',
                        style: TextStyle(
                          fontSize: largeType ? 18 : 14,
                          color: AppDesignTokens.textSecondary,
                        ),
                      ),
                    )
                  else
                    Wrap(
                      spacing: largeType ? 10 : 8,
                      runSpacing: largeType ? 10 : 8,
                      children: <Widget>[
                        for (final String o in options)
                          _FloatChip(
                            label: o,
                            selected: picked == o,
                            correct: picked == o && pickedCorrect,
                            wrong: picked == o && !pickedCorrect,
                            enabled: !locked,
                            largeType: largeType,
                            onTap: () => onPick(o),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FloatChip extends StatelessWidget {
  const _FloatChip({
    required this.label,
    required this.selected,
    required this.correct,
    required this.wrong,
    required this.enabled,
    required this.largeType,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool correct;
  final bool wrong;
  final bool enabled;
  final bool largeType;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    Color bg = AppDesignTokens.appWhite;
    Color border = AppDesignTokens.borderGray;
    Color fg = AppDesignTokens.textPrimary;
    if (correct) {
      bg = AppDesignTokens.brandGreen;
      border = AppDesignTokens.brandGreen;
      fg = Colors.white;
    } else if (wrong) {
      bg = AppDesignTokens.dangerText;
      border = AppDesignTokens.dangerText;
      fg = Colors.white;
    } else if (selected) {
      border = AppDesignTokens.brandGreen;
    }
    return Material(
      color: bg.withValues(alpha: 0.95),
      borderRadius: BorderRadius.circular(largeType ? 16 : 14),
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(largeType ? 16 : 14),
        child: Container(
          width: (MediaQuery.sizeOf(context).width - (largeType ? 44 : 52)) / 2,
          padding: EdgeInsets.symmetric(vertical: largeType ? 18 : 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(largeType ? 16 : 14),
            border: Border.all(color: border, width: largeType ? 2.5 : 1.5),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontWeight: FontWeight.w900,
              fontSize: largeType ? 22 : 16,
              color: fg,
            ),
          ),
        ),
      ),
    );
  }
}

class _ErrorBody extends StatelessWidget {
  const _ErrorBody({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppDesignTokens.textPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => Navigator.of(context).maybePop(),
              child: const Text('返回'),
            ),
          ],
        ),
      ),
    );
  }
}
