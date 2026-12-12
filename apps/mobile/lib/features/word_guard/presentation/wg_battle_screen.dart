import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../boss_speak/domain/boss_speak_loop.dart';
import '../../boss_speak/presentation/boss_speak_sheet.dart';
import '../../words/domain/syllabus_book.dart';
import '../../words/presentation/syllabus_books_provider.dart';
import '../../words/presentation/word_book_provider.dart';
import '../domain/word_guard_assets.dart';
import '../domain/word_guard_collectibles.dart';
import '../domain/word_guard_fx_atlas.dart';
import '../domain/word_guard_models.dart';
import '../domain/word_guard_stages.dart';
import '../domain/word_guard_td.dart';
import 'boss_quiz_sheet.dart';
import 'word_guard_bag_sheet.dart';
import 'fx/ink_red_intro.dart';
import 'game/wg_pet_actor.dart';
import 'game/wg_skin.dart';
import 'word_guard_collectibles_provider.dart';
import 'word_guard_result_screen.dart';

/// 单词守卫森林 · 原生塔防战斗。
///
/// 玩法：怪物沿林间小路推进，宠物自动攻击；答对题触发全体强击并掉落糖果，
/// 答错屏障受损且前排怪物加速；最后一波的首领需要两段六题放大招。
class WgBattleScreen extends ConsumerStatefulWidget {
  const WgBattleScreen({
    required this.stage,
    this.forcedDeck,
    this.bookTitle = '',
    super.key,
  });

  final WordGuardStage stage;
  final List<WordGuardCard>? forcedDeck;
  final String bookTitle;

  @override
  ConsumerState<WgBattleScreen> createState() => _WgBattleScreenState();
}

class _WgBattleScreenState extends ConsumerState<WgBattleScreen>
    with SingleTickerProviderStateMixin {
  static const int _barrierMax = 100;

  final Random _rng = Random();
  Ticker? _ticker;
  Duration _last = Duration.zero;
  double _acc = 0;

  List<WordGuardCard> _deck = <WordGuardCard>[];
  int _deckIndex = 0;
  int _correct = 0;
  int _asked = 0;
  final List<WordGuardCard> _wrong = <WordGuardCard>[];

  WgPetAction _petAction = WgPetAction.idle;
  int _petSeq = 0;

  final FlutterTts _tts = FlutterTts();
  final List<WgWordCard> _speakQueue = <WgWordCard>[];
  Timer? _speakTimer;
  final Set<String> _spokenWords = <String>{};
  final List<_FlyingCard> _flyCards = <_FlyingCard>[];
  String _killBanner = '';
  int _killBannerSeq = 0;
  Size _arena = const Size(360, 520);
  final List<WordGuardCard> _markQueue = <WordGuardCard>[];

  /// 只改字段，调用点都在已有的 setState 里，避免嵌套 setState。
  void _playPet(WgPetAction action) {
    _petAction = action;
    _petSeq++;
  }

  final List<WordGuardMonster> _monsters = <WordGuardMonster>[];
  final List<WordGuardProjectile> _shots = <WordGuardProjectile>[];

  int _barrier = _barrierMax;
  int _wave = 1;
  int _spawned = 0;
  int _waveSize = 3;
  double _attackClock = 0;
  double _spawnClock = 0;
  double _waveGap = 0;
  int _kills = 0;
  bool _bossQuizBusy = false;
  bool _bossPhase2Done = false;
  bool _bossPhase1Done = false;
  bool _finishing = false;
  bool _loading = true;
  String? _loadError;
  int _lootCandy = 0;
  int _lootShards = 0;
  int _fxSeq = 0;
  String _fxKey = '';

  WordGuardFxAtlas? _atlas;

  int get _maxWaves => widget.stage.waveCount;
  bool get _isBossWave => _wave == _maxWaves;
  WordGuardMonster? _findMonster(String id) {
    for (final WordGuardMonster m in _monsters) {
      if (m.id == id) return m;
    }
    return null;
  }

  WordGuardMonster? get _boss {
    for (final WordGuardMonster m in _monsters) {
      if (m.id.startsWith('boss')) return m;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _tts
      ..setSpeechRate(0.42)
      ..setVolume(1.0)
      ..awaitSpeakCompletion(true);
    unawaited(_bootstrap());
    _ticker = createTicker(_onTick)..start();
  }

  @override
  void dispose() {
    _ticker?.dispose();
    _speakTimer?.cancel();
    unawaited(_tts.stop());
    super.dispose();
  }

  Future<void> _bootstrap() async {
    try {
      _atlas = await WordGuardFxAtlas.load();
    } catch (_) {}
    final List<WordGuardCard> deck = _loadDeck();
    if (!mounted) return;
    setState(() {
      _deck = deck;
      _loading = false;
      _loadError = deck.length < 4 ? '词库太少，先去选一本词书' : null;
      if (_loadError == null) {
        _markQueue
          ..clear()
          ..addAll(deck.take(6));
        _startWave(reset: true);
      }
    });
  }

  List<WordGuardCard> _loadDeck() {
    final List<WordGuardCard>? forced = widget.forcedDeck;
    if (forced != null && forced.length >= 4) {
      return List<WordGuardCard>.from(forced)..shuffle(_rng);
    }
    final List<WordGuardCard> pool = <WordGuardCard>[];
    final SyllabusBooksState syllabus = ref.read(syllabusBooksProvider);
    final SyllabusBook? book = syllabus.activeBook;
    if (book != null) {
      for (final SyllabusWord w in book.words) {
        final String lemma = w.word.trim();
        if (lemma.isEmpty) continue;
        pool.add(WordGuardCard(lemma: lemma, gloss: w.gloss));
      }
    }
    if (pool.length < 6) {
      try {
        for (final WordEntry entry in ref.read(wordBookProvider)) {
          final String lemma = entry.word.trim();
          if (lemma.isEmpty) continue;
          if (pool.any((WordGuardCard c) => c.lemma == lemma)) continue;
          final String gloss = (entry.definitionCn ??
                  entry.offlineDefinitionCn ??
                  entry.definitionEn ??
                  '')
              .trim();
          if (gloss.isEmpty) continue;
          pool.add(WordGuardCard(lemma: lemma, gloss: gloss));
        }
      } catch (_) {}
    }
    if (pool.length < 4) {
      pool.addAll(const <WordGuardCard>[
        WordGuardCard(lemma: 'forest', gloss: '森林'),
        WordGuardCard(lemma: 'guard', gloss: '守卫'),
        WordGuardCard(lemma: 'candy', gloss: '糖果'),
        WordGuardCard(lemma: 'shield', gloss: '护盾'),
        WordGuardCard(lemma: 'brave', gloss: '勇敢的'),
        WordGuardCard(lemma: 'whisper', gloss: '低语'),
      ]);
    }
    pool.shuffle(_rng);
    return pool.take(min(14, pool.length)).toList(growable: false);
  }

  /// 词库里的释义常带词性、多个义项，选项里只留最前的一个短语。
  static String _shortGloss(String raw) {
    String t = raw.trim();
    for (final String sep in <String>[
      ' vt.', ' vi.', ' v.', ' n.', ' a.', ' ad.', ' adj.', ' adv.',
      ' prep.', ' conj.', ' pron.', '；', ';', '。', '\n',
    ]) {
      final int i = t.indexOf(sep);
      if (i > 0) t = t.substring(0, i);
    }
    for (final String sep in <String>['，', ',']) {
      final int i = t.indexOf(sep);
      if (i > 0 && i <= 8) t = t.substring(0, i);
    }
    return t.length > 14 ? '${t.substring(0, 14)}…' : t;
  }

  void _startWave({bool reset = false}) {
    if (reset) {
      _wave = 1;
      _monsters.clear();
      _shots.clear();
    }
    _spawned = 0;
    _spawnClock = 0;
    _waveGap = reset ? 0.6 : 1.6;
    _waveSize = 2 + _wave + (_isBossWave ? 1 : 0);
  }

  void _spawnMonster() {
    final bool boss = _isBossWave && _spawned == _waveSize - 1;
    final bool marked = !boss &&
        _markQueue.isNotEmpty &&
        (_spawned == 0 || _spawned == 3 || _monsters.isEmpty);
    final WordGuardCard card = marked
        ? _markQueue.removeAt(0)
        : _deck[(_spawned + _wave) % _deck.length];
    final double hpMul = zoneOf(widget.stage.zoneId).hpMul;
    final List<String> pool = widget.stage.enemyPool;
    final String poolWord = pool[_spawned % pool.length];
    final WordGuardMonsterKind kind = boss
        ? WordGuardMonsterKind.boss
        : switch (poolWord) {
            'flyer' => WordGuardMonsterKind.flyer,
            'shield' => WordGuardMonsterKind.shield,
            'split' => WordGuardMonsterKind.split,
            'heal' => WordGuardMonsterKind.heal,
            'summon' => WordGuardMonsterKind.summon,
            _ => WordGuardMonsterKind.slime,
          };
    // 数值口径对齐设计文档：小怪 100 × 区内台阶（每关 +10%）× 区倍率 × 波内 +6%。
    final int step = (widget.stage.indexInZone - 1).clamp(0, 4);
    final int baseHp =
        (100 * (1 + 0.1 * step) * hpMul * (1 + 0.06 * _wave)).round();
    final int hp = boss
        ? (1500 * hpMul * (1 + 0.1 * step)).round()
        : (kind == WordGuardMonsterKind.slime
            ? baseHp
            : (baseHp * 1.3).round());
    final double speed = boss
        ? 0.016
        : (0.021 + _wave * 0.0018) *
            switch (kind) {
              WordGuardMonsterKind.flyer => 1.35,
              WordGuardMonsterKind.shield => 0.8,
              WordGuardMonsterKind.heal => 0.85,
              _ => 1.0,
            };
    _monsters.add(
      WordGuardMonster(
        id: '${boss ? 'boss' : 'm'}$_wave$_spawned',
        card: card,
        kind: kind,
        hp: hp,
        maxHp: hp,
        speed: speed,
        marked: marked,
      ),
    );
  }

  /// 分裂怪死亡：原地裂成两只小史莱姆。
  void _splitMonster(WordGuardMonster dead) {
    for (int i = 0; i < 2; i++) {
      final int hp = max(2, dead.maxHp ~/ 3);
      _monsters.add(
        WordGuardMonster(
          id: '${dead.id}s$i${DateTime.now().microsecondsSinceEpoch}',
          card: dead.card,
          progress: dead.progress + (i == 0 ? -0.04 : 0.04),
          hp: hp,
          maxHp: hp,
          speed: dead.speed * 1.1,
        ),
      );
    }
  }

  void _onTick(Duration elapsed) {
    if (_loading || _finishing || _loadError != null) {
      _last = elapsed;
      return;
    }
    final double dt =
        ((elapsed - _last).inMicroseconds / 1000000).clamp(0.0, 0.05);
    _last = elapsed;
    if (dt <= 0) return;
    _acc += dt;
    if (_acc < 0.033) return;
    final double step = _acc;
    _acc = 0;
    _simulate(step);
  }

  void _simulate(double dt) {
    if (_bossQuizBusy) return;
    setState(() {
      _waveGap -= dt;
      if (_waveGap <= 0 && _spawned < _waveSize) {
        _spawnClock -= dt;
        if (_spawnClock <= 0) {
          _spawnMonster();
          _spawned++;
          _spawnClock = 1.55;
        }
      }

      final List<WordGuardMonster> leaked = <WordGuardMonster>[];
      for (final WordGuardMonster m in _monsters) {
        if (m.dead) continue;
        m.age += dt;
        m.progress += m.speed * dt;
        if (m.kind == WordGuardMonsterKind.heal &&
            m.age > 2.4 &&
            m.age % 2.4 < dt) {
          for (final WordGuardMonster other in _monsters) {
            if (other == m || other.dead || other.hp >= other.maxHp) continue;
            if ((other.progress - m.progress).abs() > 0.22) continue;
            other.hp = (other.hp + 2).clamp(0, other.maxHp);
          }
        }
        if (m.kind == WordGuardMonsterKind.summon &&
            m.age > 3.0 &&
            m.age % 3.0 < dt &&
            _monsters.length < 5) {
          _monsters.add(
            WordGuardMonster(
              id: '${m.id}n${DateTime.now().microsecondsSinceEpoch}',
              card: m.card,
              progress: (m.progress - 0.06).clamp(0.02, 0.98),
              hp: max(2, m.maxHp ~/ 2),
              maxHp: max(2, m.maxHp ~/ 2),
              speed: m.speed * 1.15,
            ),
          );
        }
        if (m.progress >= 1) leaked.add(m);
      }
      for (final WordGuardMonster m in leaked) {
        _monsters.remove(m);
        if (m.marked) _wrong.add(m.card);
        final int dmg = m.id.startsWith('boss') ? 34 : 8;
        _barrier = (_barrier - dmg).clamp(0, _barrierMax);
      }

      for (final _FlyingCard c in List<_FlyingCard>.from(_flyCards)) {
        c.t += dt * 1.6;
        if (c.t >= 1) _flyCards.remove(c);
      }

      _attackClock -= dt;
      if (_attackClock <= 0 && _monsters.isNotEmpty) {
        _attackClock = 0.85;
        _petVolley();
      }

      for (final WordGuardProjectile p in List<WordGuardProjectile>.from(_shots)) {
        p.t += dt * 2.4;
        if (p.t >= 1) {
          _shots.remove(p);
          final WordGuardMonster? target = _findMonster(p.targetId);
          if (target != null) {
            target.damage(p.power);
            if (target.dead) _onKill(target);
          }
        }
      }

      final WordGuardMonster? boss = _boss;
      if (boss != null) {
        final double ratio = boss.hp / boss.maxHp;
        if (!_bossPhase1Done) {
          _bossPhase1Done = true;
          unawaited(_runBossSegment(phase: 1));
        } else if (ratio <= 0.5 && !_bossPhase2Done) {
          _bossPhase2Done = true;
          unawaited(_runBossSegment(phase: 2));
        }
      }

      if (_spawned >= _waveSize &&
          _monsters.isEmpty &&
          _waveGap <= 0 &&
          leaked.isEmpty) {
        if (_wave >= _maxWaves) {
          unawaited(_finish(cleared: true));
        } else {
          _wave++;
          _startWave();
        }
      }

      if (_barrier <= 0) {
        unawaited(_finish(cleared: false));
      }
    });
  }

  void _petVolley() {
    final WordGuardCombatProfile profile =
        ref.read(wordGuardCollectiblesProvider).combatProfile;
    final List<WordGuardMonster> alive =
        _monsters.where((WordGuardMonster m) => !m.dead).toList()
          ..sort((WordGuardMonster a, WordGuardMonster b) =>
              b.progress.compareTo(a.progress));
    if (alive.isEmpty) return;
    _playPet(WgPetAction.attack);
    final WordGuardMonster target = alive.first;
    final int hits = max(1, profile.supportPets.length + 1);
    for (int i = 0; i < hits; i++) {
      _shots.add(
        WordGuardProjectile(
          id: 'p${_shots.length}-$i-${DateTime.now().microsecondsSinceEpoch}',
          fromLeft: i.isEven,
          targetId: target.id,
          power: max(1, (profile.atk * 0.22).round()),
        ),
      );
    }
  }

  void _onKill(WordGuardMonster m) {
    if (m.kind == WordGuardMonsterKind.split) _splitMonster(m);
    _monsters.remove(m);
    _kills++;
    if (m.marked) _collectWord(m);
    final int candy = _kills ~/ 3;
    final int shards = _kills ~/ 10;
    if (candy > _lootCandy || shards > _lootShards) {
      _lootCandy = max(_lootCandy, candy);
      _lootShards = max(_lootShards, shards);
      _fxSeq++;
      _fxKey = 'candy';
    }
  }

  /// 标记怪死亡：朗读单词 + 中文，并收进词卡袋。
  void _collectWord(WordGuardMonster m) {
    final WordGuardCard card = m.card;
    final String word = card.lemma.trim();
    if (word.isEmpty) return;
    final double x = _arena.width * 0.5 +
        sin(m.progress.clamp(0.0, 1.0) * pi * 1.4) * _arena.width * 0.18;
    final double y =
        _arena.height * (0.06 + m.progress.clamp(0.0, 1.0) * 0.62);
    setState(() {
      _killBannerSeq++;
      _killBanner = '${card.lemma}  ${_shortGloss(card.gloss)}';
      _flyCards.add(_FlyingCard(
        lemma: card.lemma,
        gloss: _shortGloss(card.gloss),
        from: Offset(x, y),
        to: Offset(_arena.width - 46, _arena.height - 26),
      ));
    });
    unawaited(ref
        .read(wordGuardCollectiblesProvider.notifier)
        .collectWordCard(card.lemma, card.gloss));
    if (_spokenWords.add(word.toLowerCase())) {
      _speakQueue.add(WgWordCard(lemma: card.lemma, gloss: card.gloss));
      _speakTimer?.cancel();
      // 0.4 秒内连续击杀合并成一次朗读，避免排队卡住战斗节奏。
      _speakTimer = Timer(const Duration(milliseconds: 400), _flushSpeak);
    }
  }

  Future<void> _flushSpeak() async {
    final List<WgWordCard> batch = List<WgWordCard>.from(_speakQueue);
    _speakQueue.clear();
    for (final WgWordCard c in batch) {
      try {
        await _tts.setLanguage('en-US');
        await _tts.speak(c.lemma);
        final String zh = _shortGloss(c.gloss);
        if (zh.isNotEmpty) {
          await _tts.setLanguage('zh-CN');
          await _tts.speak(zh);
        }
      } catch (_) {
        return;
      }
    }
  }

  /// 一段首领题 = 两道选择 + 一道口语跟读；三段平均分决定大招伤害。
  Future<void> _runBossSegment({required int phase}) async {
    if (_bossQuizBusy || !mounted) return;
    _bossQuizBusy = true;
    final List<BossQuizQuestion> questions = <BossQuizQuestion>[];
    final List<WordGuardCard> speakCards = <WordGuardCard>[];
    for (int i = 0; i < 2; i++) {
      final WordGuardCard card =
          _deck[(_deckIndex + phase * 2 + i) % _deck.length];
      final List<String> wrongs = <String>[
        for (final WordGuardCard c in _deck)
          if (c.lemma != card.lemma && c.gloss.trim().isNotEmpty) c.gloss,
      ]..shuffle(_rng);
      questions.add(
        BossQuizQuestion(
          lemma: card.lemma,
          gloss: card.gloss,
          options: <String>[card.gloss, ...wrongs.take(3)]..shuffle(_rng),
          correct: card.gloss,
          listen: false,
        ),
      );
    }
    speakCards.add(_deck[(_deckIndex + phase * 2 + 2) % _deck.length]);

    double earned = 0;
    int asked = 0;
    final BossQuizOutcome outcome = await showBossQuizSegment(
      context,
      questions: questions,
      onPlay: (String lemma) async {},
      title: phase == 1 ? '首领考验' : '首领再考',
    );
    asked += outcome.asked;
    earned += outcome.correct;
    if (!mounted) {
      _bossQuizBusy = false;
      return;
    }

    final WordGuardCard speakCard = speakCards.first;
    final BossSpeakState? speak = await BossSpeakSheet.show(
      context,
      turn: BossSpeakTurn(
        turnId:
            'wg-boss-w$_wave-p$phase-${DateTime.now().millisecondsSinceEpoch}',
        promptZh:
            '说出这个单词：${speakCard.gloss.isEmpty ? speakCard.lemma : speakCard.gloss}',
        modelSentence: speakCard.lemma,
        targetWord: speakCard.lemma,
        hintCue: speakCard.lemma.isEmpty
            ? ''
            : '${speakCard.lemma[0]}${'·' * (speakCard.lemma.length - 1).clamp(0, 8)}',
      ),
    );
    asked += 1;
    final BossGrade? grade = speak?.grade;
    if (grade != null && grade.isClean) {
      earned += 1;
    } else if (grade != null && grade.needsReadback) {
      earned += 0.7;
    } else if (grade != null && grade.meaningOk) {
      earned += 0.4;
    } else {
      _wrong.add(speakCard);
    }
    if (!mounted) {
      _bossQuizBusy = false;
      return;
    }

    final WordGuardMonster? boss = _boss;
    if (boss != null) {
      final double ratio =
          asked == 0 ? 0 : (earned / asked).clamp(0.0, 1.0);
      final double damage = 0.5 * (0.55 + 0.45 * ratio);
      setState(() {
        boss.damage((boss.maxHp * damage).round(), ability: true);
        _fxSeq++;
        _fxKey = 'ult';
        if (boss.dead) _onKill(boss);
      });
    }
    _bossQuizBusy = false;
  }

  Future<void> _finish({required bool cleared}) async {
    if (_finishing) return;
    _finishing = true;
    _ticker?.stop();
    final int stars = !cleared
        ? 0
        : _barrier >= _barrierMax * 0.8
            ? 3
            : _barrier >= _barrierMax * 0.4
                ? 2
                : 1;
    final WordGuardCollectiblesNotifier notifier =
        ref.read(wordGuardCollectiblesProvider.notifier);
    String hint = '';
    if (cleared) {
      await notifier.grantRewards(
        candy: _lootCandy,
        shards: _lootShards,
      );
      final WordGuardEarnResult first = await notifier.markStageCleared(
        stageId: widget.stage.key,
        candy: widget.stage.firstClearCandy,
        shards: widget.stage.isZoneFinal ? 2 : 1,
        boxes: widget.stage.firstClearBoxes,
        stars: stars,
      );
      hint = first.message.isEmpty
          ? '本局战利品 +$_lootCandy 糖果 · +$_lootShards 碎片'
          : first.message;
    }
    if (!mounted) return;
    await Navigator.of(context).pushReplacement<void, void>(
      MaterialPageRoute<void>(
        builder: (_) => WordGuardResultScreen(
          stage: widget.stage,
          result: WordGuardResult(
            total: max(_asked, 1),
            correctCount: _correct,
            wrongWords: _wrong,
            barrierHp: _barrier,
            barrierMax: _barrierMax,
            cleared: cleared,
            bookTitle: widget.bookTitle,
          ),
          earnHint: hint,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final WordGuardCollectiblesState state =
        ref.watch(wordGuardCollectiblesProvider);
    return Scaffold(
      backgroundColor: WgPalette.night,
      body: InkRedIntro(
        child: WgBackdrop(
        asset: WgLaneArt.ofZone(widget.stage.zoneId),
        scrim: 0.22,
        child: SafeArea(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _loadError != null
                  ? Center(child: Text(_loadError!, style: const TextStyle(color: Colors.white)))
                  : Column(
                      children: <Widget>[
                        _TopBar(
                          stage: widget.stage,
                          wave: _wave,
                          maxWaves: _maxWaves,
                          candy: state.candy,
                          marbles: state.marbles,
                          onQuit: () => Navigator.of(context).maybePop(),
                        ),
                        const SizedBox(height: 8),
                        _BarrierBar(value: _barrier / _barrierMax),
                        Expanded(
                          child: LayoutBuilder(
                            builder: (BuildContext context, BoxConstraints c) {
                              _arena = c.biggest;
                              return Stack(
                                clipBehavior: Clip.none,
                                children: <Widget>[
                                  for (final WordGuardMonster m in _monsters)
                                    _monsterView(m, c.biggest),
                                  for (final WordGuardProjectile p in _shots)
                                    _shotView(p, c.biggest),
                                  _petRow(c.biggest, state),
                                  for (final _FlyingCard fc in _flyCards)
                                    _flyingCardView(fc),
                                  Positioned(
                                    right: 6,
                                    bottom: 96,
                                    child: _MiniBagChip(
                                      count: state.wordCards.length,
                                      onTap: () => showWordGuardBagSheet(context),
                                    ),
                                  ),
                                  if (_killBanner.isNotEmpty)
                                    Positioned(
                                      left: 12,
                                      right: 12,
                                      top: 6,
                                      child: IgnorePointer(
                                        child: _KillBanner(
                                          key: ValueKey<int>(_killBannerSeq),
                                          text: _killBanner,
                                        ),
                                      ),
                                    ),
                                  if (_fxKey.isNotEmpty)
                                    Positioned.fill(
                                      child: IgnorePointer(
                                        child: _FxOverlay(
                                          key: ValueKey<int>(_fxSeq),
                                          atlas: _atlas,
                                          kind: _fxKey,
                                        ),
                                      ),
                                    ),
                                ],
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                    ),
        ),
        ),
      ),
    );
  }

  Widget _monsterView(WordGuardMonster m, Size size) {
    final bool boss = m.isBoss;
    final double t = m.progress.clamp(0.0, 1.0);
    final double y = size.height * (0.06 + t * 0.62);
    final double x =
        size.width * 0.5 + sin(t * pi * 1.4) * size.width * 0.18;
    final double side = boss ? 112 : 62;
    final bool low = m.hp / m.maxHp < 0.4;
    final String asset = boss
        ? 'assets/word_guard/boss_moss_golem.webp'
        : m.flying
            ? WordGuardAssets.enemyBatTypoIcon
            : 'assets/word_guard/mob_mushroom_puff.webp';
    final String badge = switch (m.kind) {
      WordGuardMonsterKind.shield => '🛡',
      WordGuardMonsterKind.heal => '＋',
      WordGuardMonsterKind.split => '✂',
      WordGuardMonsterKind.summon => '✨',
      WordGuardMonsterKind.flyer => '🪽',
      _ => '',
    };
    return Positioned(
      left: x - side / 2,
      top: y - side / 2,
      child: Column(
        children: <Widget>[
          if (m.marked && !boss)
            Container(
              margin: const EdgeInsets.only(bottom: 3),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: const Color(0xF2FFF8E1),
                borderRadius: BorderRadius.circular(7),
                border: Border.all(color: WgPalette.gold, width: 1.2),
              ),
              child: Text(
                m.card.lemma,
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w900,
                  color: WgPalette.ink,
                ),
              ),
            ),
          Container(
            width: side * 0.72,
            height: 5,
            decoration: BoxDecoration(
              color: Colors.black45,
              borderRadius: BorderRadius.circular(3),
            ),
            child: FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: (m.hp / m.maxHp).clamp(0.0, 1.0),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: low ? WgPalette.danger : WgPalette.leaf,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
          ),
          const SizedBox(height: 2),
          SizedBox(
            width: side,
            height: side,
            child: Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                Positioned.fill(
                  child: Image.asset(
                    asset,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => Center(
                      child: Text(
                        boss ? '👹' : '🍄',
                        style: TextStyle(fontSize: side * 0.6),
                      ),
                    ),
                  ),
                ),
                if (m.shielded)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: const Color(0xAA8FD6FF),
                            width: 3,
                          ),
                          color: const Color(0x228FD6FF),
                        ),
                      ),
                    ),
                  ),
                if (badge.isNotEmpty)
                  Positioned(
                    right: -2,
                    top: -2,
                    child: Container(
                      padding:
                          const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                      decoration: BoxDecoration(
                        color: const Color(0xE6FFFFFF),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        badge,
                        style: const TextStyle(fontSize: 10),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _flyingCardView(_FlyingCard c) {
    final Offset p = Offset.lerp(c.from, c.to, Curves.easeInOut.transform(c.t))!;
    return Positioned(
      left: p.dx - 24,
      top: p.dy - 15,
      child: IgnorePointer(
        child: Opacity(
          opacity: (1 - (c.t - 0.75).clamp(0.0, 1.0) * 3).clamp(0.0, 1.0),
          child: Transform.scale(
            scale: 1 - 0.35 * c.t,
            child: Container(
              width: 48,
              padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 3),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFDF2),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: WgPalette.gold, width: 1.2),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    c.lemma,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 8,
                      fontWeight: FontWeight.w900,
                      color: WgPalette.ink,
                    ),
                  ),
                  Text(
                    c.gloss,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 7,
                      color: WgPalette.inkSoft,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _shotView(WordGuardProjectile p, Size size) {
    final WordGuardMonster? target = _findMonster(p.targetId);
    final double startX = size.width * (p.fromLeft ? 0.18 : 0.82);
    final double startY = size.height * 0.86;
    final double endX = target == null
        ? size.width * 0.5
        : size.width * 0.5 +
            sin(target.progress.clamp(0.0, 1.0) * pi * 1.4) * size.width * 0.18;
    final double endY = target == null
        ? size.height * 0.3
        : size.height * (0.06 + target.progress.clamp(0.0, 1.0) * 0.62);
    final double x = startX + (endX - startX) * p.t;
    final double y = startY + (endY - startY) * p.t;
    return Positioned(
      left: x - 10,
      top: y - 10,
      child: Image.asset(
        'assets/word_guard/icon_thunder_orb.webp',
        width: 20,
        height: 20,
        errorBuilder: (_, __, ___) => const Text('✨', style: TextStyle(fontSize: 16)),
      ),
    );
  }

  Widget _petRow(Size size, WordGuardCollectiblesState state) {
    final WordGuardCombatProfile profile = state.combatProfile;
    final List<WordGuardPetDef> team = <WordGuardPetDef>[
      profile.pet,
      ...profile.supportPets.take(2),
    ];
    return Positioned(
      left: 8,
      right: 8,
      bottom: 8,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          for (final WordGuardPetDef pet in team)
            Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                WgPetActor(
                  petId: pet.id,
                  size: profile.pet.id == pet.id ? 68 : 56,
                  halo: profile.pet.id == pet.id,
                  action: _petAction,
                  actionSeq: _petSeq,
                ),
                const SizedBox(height: 3),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.42),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Text(
                    pet.name,
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.stage,
    required this.wave,
    required this.maxWaves,
    required this.candy,
    required this.marbles,
    required this.onQuit,
  });

  final WordGuardStage stage;
  final int wave;
  final int maxWaves;
  final int candy;
  final int marbles;
  final VoidCallback onQuit;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 0),
      child: Row(
        children: <Widget>[
          Material(
            color: Colors.black38,
            shape: const CircleBorder(),
            child: IconButton(
              onPressed: onQuit,
              icon: const Icon(Icons.close_rounded, color: Colors.white),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '${zoneOf(stage.zoneId).name} · 第 ${stage.id} 关',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                    shadows: <Shadow>[Shadow(color: Colors.black54, blurRadius: 3)],
                  ),
                ),
                Text(
                  '第 $wave / $maxWaves 波',
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          WgCurrencyChip(kind: WgCurrency.marble, value: marbles),
          const SizedBox(width: 6),
          WgCurrencyChip(kind: WgCurrency.candy, value: candy),
        ],
      ),
    );
  }
}

class _BarrierBar extends StatelessWidget {
  const _BarrierBar({required this.value});

  final double value;

  @override
  Widget build(BuildContext context) {
    final double v = value.clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Stack(
        children: <Widget>[
          Image.asset(
            WordGuardAssets.uiBarReward,
            height: 22,
            width: double.infinity,
            fit: BoxFit.fill,
            errorBuilder: (_, __, ___) => Container(
              height: 22,
              decoration: BoxDecoration(
                color: Colors.black38,
                borderRadius: BorderRadius.circular(11),
              ),
            ),
          ),
          Positioned.fill(
            child: FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: v,
              child: Container(
                margin: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: <Color>[Color(0xFF9BE27A), Color(0xFF4C9B3C)],
                  ),
                  borderRadius: BorderRadius.circular(9),
                ),
              ),
            ),
          ),
          Center(
            child: Text(
              '屏障 ${(v * 100).round()}%',
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w900,
                color: Colors.white,
                shadows: <Shadow>[Shadow(color: Colors.black54, blurRadius: 2)],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FlyingCard {
  _FlyingCard({
    required this.lemma,
    required this.gloss,
    required this.from,
    required this.to,
  });

  final String lemma;
  final String gloss;
  final Offset from;
  final Offset to;
  double t = 0;
}

class _MiniBagChip extends StatelessWidget {
  const _MiniBagChip({required this.count, required this.onTap});

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black.withValues(alpha: 0.42),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Text('🃏', style: TextStyle(fontSize: 12)),
              const SizedBox(width: 3),
              Text(
                '词卡袋 $count',
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _KillBanner extends StatefulWidget {
  const _KillBanner({required this.text, super.key});

  final String text;

  @override
  State<_KillBanner> createState() => _KillBannerState();
}

class _KillBannerState extends State<_KillBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (BuildContext context, Widget? child) {
        final double v = _c.value;
        // 前 35% 翻牌，后段上浮淡出。
        final double slide = v < 0.35 ? 0 : -(v - 0.35) / 0.65 * 18;
        final double opacity = v < 0.35 ? 1 : (1 - (v - 0.35) / 0.65);
        return Opacity(
          opacity: opacity.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, slide),
            child: child,
          ),
        );
      },
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: const Color(0xF7FFFDF5),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: WgPalette.gold, width: 1.4),
            boxShadow: const <BoxShadow>[
              BoxShadow(color: Colors.black26, blurRadius: 8, offset: Offset(0, 3)),
            ],
          ),
          child: Text(
            widget.text,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w900,
              color: WgPalette.ink,
            ),
          ),
        ),
      ),
    );
  }
}

class _FxOverlay extends StatefulWidget {
  const _FxOverlay({required this.atlas, required this.kind, super.key});

  final WordGuardFxAtlas? atlas;
  final String kind;

  @override
  State<_FxOverlay> createState() => _FxOverlayState();
}

class _FxOverlayState extends State<_FxOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..forward().whenComplete(() {
      if (mounted) setState(() {});
    });

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final WordGuardFxAtlas? atlas = widget.atlas;
    if (atlas == null) return const SizedBox.shrink();
    final String name = switch (widget.kind) {
      'candy' => 'candy-burst',
      'shield' => 'shield-on',
      'ult' => 'ult-charge',
      _ => 'candy-fly',
    };
    final WordGuardFxAnim? anim = atlas[name];
    if (anim == null) return const SizedBox.shrink();
    return Center(
      child: WordGuardFxSprite(anim: anim, height: 150, repeat: false),
    );
  }
}
