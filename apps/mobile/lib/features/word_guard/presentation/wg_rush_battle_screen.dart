import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../boss_speak/domain/boss_speak_loop.dart';
import '../../boss_speak/presentation/boss_speak_sheet.dart';
import '../../words/domain/syllabus_book.dart';
import '../../words/presentation/syllabus_books_provider.dart';
import '../../words/presentation/word_book_provider.dart';
import '../domain/word_guard_assets.dart';
import '../domain/word_guard_collectibles.dart';
import '../domain/word_guard_models.dart';
import '../domain/word_guard_stages.dart';
import '../domain/word_guard_td.dart';
import 'boss_quiz_sheet.dart';
import 'fx/ink_red_intro.dart';
import '../../../core/theme/brand_palette.dart';
import 'game/wg_skin.dart';
import 'word_guard_bag_sheet.dart';
import 'word_guard_collectibles_provider.dart';
import 'word_guard_result_screen.dart';

/// 单词守卫森林 · 小队拉锯战。
///
/// 玩法参考《末日小队》那类竖屏小队射击：小队守在下方，单词怪自上方压下来，
/// 宠物自动向上射击，玩家拖动小队走位躲避；答对题补能量并触发全场强击，
/// 攒满能量可以放词爆清场。最后一波首领仍是六题两段（两段选择 + 一段口语）判分放大招。
class WgRushBattleScreen extends ConsumerStatefulWidget {
  const WgRushBattleScreen({
    required this.stage,
    this.forcedDeck,
    this.bookTitle = '',
    super.key,
  });

  final WordGuardStage stage;
  final List<WordGuardCard>? forcedDeck;
  final String bookTitle;

  @override
  ConsumerState<WgRushBattleScreen> createState() => _WgRushBattleScreenState();
}

class _WgRushBattleScreenState extends ConsumerState<WgRushBattleScreen>
    with SingleTickerProviderStateMixin {
  static const int _barrierMax = 100;
  static const double _fireInterval = 0.34;

  final Random _rng = Random();
  Ticker? _ticker;
  Duration _last = Duration.zero;
  double _acc = 0;

  List<WordGuardCard> _deck = <WordGuardCard>[];
  int _deckIndex = 0;
  int _correct = 0;
  int _asked = 0;
  final List<WordGuardCard> _wrong = <WordGuardCard>[];

  final FlutterTts _tts = FlutterTts();
  final List<WgWordCard> _speakQueue = <WgWordCard>[];
  Timer? _speakTimer;
  final Set<String> _spokenWords = <String>{};

  final List<WordGuardMonster> _enemies = <WordGuardMonster>[];
  final Map<String, double> _ex = <String, double>{};
  final List<_RushBullet> _bullets = <_RushBullet>[];
  final List<_FloatText> _floats = <_FloatText>[];
  final List<WordGuardCard> _markQueue = <WordGuardCard>[];

  double _squadX = 0.5;
  double _squadY = 0.78;

  int _barrier = _barrierMax;
  int _energy = 0;
  bool _shieldOn = false;
  double _shieldClock = 0;
  double _flash = 0;

  int _wave = 1;
  int _spawned = 0;
  int _waveSize = 3;
  double _spawnClock = 0;
  double _waveGap = 0.8;
  double _fireClock = 0;

  int _kills = 0;
  int _lootCandy = 0;
  int _lootShards = 0;
  bool _quizBusy = false;
  bool _bossPhase1Done = false;
  bool _bossPhase2Done = false;
  bool _finishing = false;
  bool _loading = true;
  String? _loadError;
  String _banner = '';
  int _bannerSeq = 0;
  WordGuardCombatProfile _profile = wordGuardMiniCombatProfile();

  int get _maxWaves => widget.stage.waveCount;
  bool get _isBossWave => _wave == _maxWaves;

  WordGuardMonster? get _boss {
    for (final WordGuardMonster m in _enemies) {
      if (m.isBoss && !m.dead) return m;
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
    final List<WordGuardCard> deck = _loadDeck();
    if (!mounted) return;
    setState(() {
      _profile = ref.read(wordGuardCollectiblesProvider).combatProfile;
      _barrier = _profile.barrierMax;
      _deck = deck;
      _loading = false;
      _loadError = deck.length < 4 ? '词库太少，先去选一本词书' : null;
      if (_loadError == null) {
        _markQueue
          ..clear()
          ..addAll(deck);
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
    return pool.take(min(16, pool.length)).toList(growable: false);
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
    return t.length > 12 ? '${t.substring(0, 12)}…' : t;
  }

  // ------------------------------------------------------------ 生成节奏

  void _startWave({bool reset = false}) {
    if (reset) {
      _wave = 1;
      _enemies.clear();
      _bullets.clear();
      _ex.clear();
    }
    _spawned = 0;
    _spawnClock = 0;
    _waveGap = reset ? 0.8 : 1.4;
    _waveSize = 3 + _wave + (_isBossWave ? 1 : 0);
  }

  void _spawnEnemy() {
    final bool boss = _isBossWave && _spawned == _waveSize - 1;
    // 配装词越多，挂铭牌的词怪越密：每波前 4 只轮流挂牌，保证 6–20 个词都出场。
    final bool marked = !boss &&
        _markQueue.isNotEmpty &&
        (_spawned < 4 || _enemies.isEmpty);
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
    final int step = (widget.stage.indexInZone - 1).clamp(0, 4);
    final int baseHp =
        (90 * (1 + 0.1 * step) * hpMul * (1 + 0.08 * _wave)).round();
    final int hp = boss
        ? (500 * hpMul * (1 + 0.1 * step)).round()
        : (kind == WordGuardMonsterKind.slime
            ? baseHp
            : (baseHp * 1.35).round());
    final double speed = boss
        ? 0.035
        : (0.052 + _wave * 0.004) *
            switch (kind) {
              WordGuardMonsterKind.flyer => 1.3,
              WordGuardMonsterKind.shield => 0.82,
              WordGuardMonsterKind.heal => 0.88,
              _ => 1.0,
            };
    const List<double> lanes = <double>[0.22, 0.5, 0.78];
    final String id = '${boss ? 'boss' : 'e'}_${_wave}_$_spawned';
    _enemies.add(
      WordGuardMonster(
        id: id,
        card: card,
        kind: kind,
        hp: hp,
        maxHp: hp,
        speed: speed,
        progress: -0.02,
        marked: marked,
      ),
    );
    _ex[id] = boss
        ? 0.5
        : (lanes[(_spawned + _wave) % 3] + (_rng.nextDouble() - 0.5) * 0.1)
            .clamp(0.12, 0.88);
  }

  // ------------------------------------------------------------ 主循环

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
    if (_quizBusy) return;
    setState(() {
      if (_flash > 0) _flash = max(0, _flash - dt * 2.4);
      if (_shieldOn) {
        _shieldClock -= dt;
        if (_shieldClock <= 0) _shieldOn = false;
      }

      _waveGap -= dt;
      if (_waveGap <= 0 && _spawned < _waveSize && _enemies.length < 9) {
        _spawnClock -= dt;
        if (_spawnClock <= 0) {
          _spawnEnemy();
          _spawned++;
          _spawnClock = _isBossWave ? 1.6 : 0.95;
        }
      }

      for (final WordGuardMonster m in List<WordGuardMonster>.from(_enemies)) {
        if (m.dead) continue;
        m.age += dt;
        m.progress += m.speed * dt * (_shieldOn ? 0.45 : 1.0);
        if (m.kind == WordGuardMonsterKind.summon &&
            m.age > 3.0 &&
            _enemies.length < 8) {
          final String nid =
              '${m.id}n${DateTime.now().microsecondsSinceEpoch}';
          m.age = 0;
          _enemies.add(
            WordGuardMonster(
              id: nid,
              card: m.card,
              progress: max(0.0, m.progress - 0.08),
              hp: max(2, m.maxHp ~/ 3),
              maxHp: max(2, m.maxHp ~/ 3),
              speed: m.speed * 1.15,
            ),
          );
          _ex[nid] = (_ex[m.id] ?? 0.5) + (_rng.nextDouble() - 0.5) * 0.2;
        }
        if (m.progress >= 0.94) {
          _enemies.remove(m);
          final double ex = _ex.remove(m.id) ?? 0.5;
          if (!_shieldOn) {
            _barrier = (_barrier - (m.isBoss ? 34 : 7)).clamp(0, _barrierMax);
          }
          _addFloat(
            x: ex,
            y: 0.88,
            text: m.isBoss ? '-34' : '-7',
            color: WgPalette.danger,
          );
        }
      }

      _fireClock -= dt;
      if (_fireClock <= 0 && _enemies.isNotEmpty) {
        _fireClock = _fireInterval;
        _fire();
      }

      for (final _RushBullet b in List<_RushBullet>.from(_bullets)) {
        b.y -= 1.15 * dt;
        if (b.y < 0.02) {
          _bullets.remove(b);
          continue;
        }
        for (final WordGuardMonster m in _enemies) {
          if (m.dead) continue;
          final double mx = _ex[m.id] ?? 0.5;
          final double hitR = m.isBoss ? 0.14 : 0.085;
          if ((mx - b.x).abs() <= hitR && (m.progress - b.y).abs() <= 0.05) {
            m.damage(b.power);
            _bullets.remove(b);
            if (m.dead) _onKill(m);
            break;
          }
        }
      }

      for (final _FloatText f in List<_FloatText>.from(_floats)) {
        f.life -= dt * 0.9;
        if (f.life <= 0) _floats.remove(f);
      }

      final WordGuardMonster? boss = _boss;
      if (boss != null) {
        if (!_bossPhase1Done) {
          _bossPhase1Done = true;
          unawaited(_runBossSegment(phase: 1));
        } else if (!_bossPhase2Done && boss.hp <= boss.maxHp * 0.5) {
          _bossPhase2Done = true;
          unawaited(_runBossSegment(phase: 2));
        }
      }

      if (_spawned >= _waveSize && _enemies.isEmpty && _waveGap <= 0) {
        if (_wave >= _maxWaves) {
          unawaited(_finish(cleared: true));
        } else {
          _wave++;
          _startWave();
        }
      }
      if (_barrier <= 0 && !_finishing) {
        unawaited(_finish(cleared: false));
      }
    });
  }

  void _fire() {
    WordGuardMonster? target;
    for (final WordGuardMonster m in _enemies) {
      if (m.dead) continue;
      if (target == null || m.progress > target.progress) target = m;
    }
    if (target == null) return;
    final int power = max(4, (_profile.atk * 0.45).round());
    final List<WordGuardPetDef> squad = <WordGuardPetDef>[
      _profile.pet,
      ..._profile.supportPets.take(2),
    ];
    for (int i = 0; i < squad.length; i++) {
      final double off = (i - (squad.length - 1) / 2) * 0.07;
      _bullets.add(
        _RushBullet(
          x: (_squadX + off).clamp(0.05, 0.95),
          y: _squadY - 0.045,
          power: power,
        ),
      );
    }
  }

  void _onKill(WordGuardMonster m) {
    _enemies.remove(m);
    final double x = _ex.remove(m.id) ?? 0.5;
    _kills++;
    _energy = min(100, _energy + (m.isBoss ? 0 : 2));
    if (m.marked) _collectWord(m);
    _addFloat(
      x: x,
      y: m.progress.clamp(0.1, 0.8),
      text: m.marked ? _shortGloss(m.card.gloss) : '+1',
      color: m.marked ? WgPalette.gold : Colors.white,
      big: m.marked,
    );
    _lootCandy = max(_lootCandy, _kills ~/ 3);
    _lootShards = max(_lootShards, _kills ~/ 10);
  }

  /// 标记怪被打死：单词与中文一起飘出，并朗读一遍。
  void _collectWord(WordGuardMonster m) {
    final WordGuardCard card = m.card;
    final String word = card.lemma.trim();
    if (word.isEmpty) return;
    _bannerSeq++;
    _banner = '${card.lemma}   ${_shortGloss(card.gloss)}';
    unawaited(ref
        .read(wordGuardCollectiblesProvider.notifier)
        .collectWordCard(card.lemma, card.gloss));
    if (_spokenWords.add(word.toLowerCase())) {
      _speakQueue.add(WgWordCard(lemma: card.lemma, gloss: card.gloss));
      _speakTimer?.cancel();
      _speakTimer = Timer(const Duration(milliseconds: 380), _flushSpeak);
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

  void _addFloat({
    required double x,
    required double y,
    required String text,
    required Color color,
    bool big = false,
  }) {
    _floats.add(_FloatText(x: x, y: y, text: text, color: color, big: big));
    if (_floats.length > 14) _floats.removeAt(0);
  }

  // ------------------------------------------------------------ 答题

  Future<void> _askQuestion({bool manual = false}) async {
    if (_quizBusy || !mounted || _finishing) return;
    _quizBusy = true;
    final WordGuardCard card = _deck[_deckIndex % _deck.length];
    _deckIndex++;
    final String right = _shortGloss(card.gloss);
    final List<String> wrongs = <String>[
      for (final WordGuardCard c in _deck)
        if (c.lemma != card.lemma && c.gloss.trim().isNotEmpty)
          _shortGloss(c.gloss),
    ]..shuffle(_rng);
    final BossQuizOutcome outcome = await showBossQuizSegment(
      context,
      questions: <BossQuizQuestion>[
        BossQuizQuestion(
          lemma: card.lemma,
          gloss: card.gloss,
          options: <String>[right, ...wrongs.take(3)]..shuffle(_rng),
          correct: right,
          listen: false,
        ),
      ],
      onPlay: (String lemma) async {},
      title: manual ? '词卡小考' : '路上遇到考官',
    );
    if (!mounted) {
      _quizBusy = false;
      return;
    }
    _asked += outcome.asked;
    _correct += outcome.correct;
    final bool ok = outcome.asked > 0 && outcome.correct >= outcome.asked;
    setState(() {
      if (ok) {
        _energy = min(100, _energy + 22);
        _barrier = (_barrier + 3).clamp(0, _barrierMax);
        _flash = 0.7;
        final int dmg = max(6, (_profile.atk * 1.6).round());
        for (final WordGuardMonster m in List<WordGuardMonster>.from(_enemies)) {
          m.damage(dmg, ability: true);
          if (m.dead) _onKill(m);
        }
        _addFloat(
          x: 0.5,
          y: 0.55,
          text: '答对！全场强击',
          color: WgPalette.gold,
          big: true,
        );
      } else {
        _wrong.add(card);
        _energy = min(100, _energy + 6);
        if (!_shieldOn) _barrier = (_barrier - 6).clamp(0, _barrierMax);
        _addFloat(
          x: 0.5,
          y: 0.55,
          text: '答错　屏障 -6',
          color: WgPalette.danger,
          big: true,
        );
      }
    });
    _quizBusy = false;
  }

  /// 一段首领题 = 两道选择 + 一道口语跟读；两段平均分决定大招伤害。
  Future<void> _runBossSegment({required int phase}) async {
    if (_quizBusy || !mounted) return;
    _quizBusy = true;
    final List<BossQuizQuestion> questions = <BossQuizQuestion>[];
    for (int i = 0; i < 2; i++) {
      final WordGuardCard card =
          _deck[(_deckIndex + phase * 2 + i) % _deck.length];
      final String right = _shortGloss(card.gloss);
      final List<String> wrongs = <String>[
        for (final WordGuardCard c in _deck)
          if (c.lemma != card.lemma && c.gloss.trim().isNotEmpty)
            _shortGloss(c.gloss),
      ]..shuffle(_rng);
      questions.add(
        BossQuizQuestion(
          lemma: card.lemma,
          gloss: card.gloss,
          options: <String>[right, ...wrongs.take(3)]..shuffle(_rng),
          correct: right,
          listen: false,
        ),
      );
    }
    final WordGuardCard speakCard =
        _deck[(_deckIndex + phase * 2 + 2) % _deck.length];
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
      _quizBusy = false;
      return;
    }

    final BossSpeakState? speak = await BossSpeakSheet.show(
      context,
      turn: BossSpeakTurn(
        turnId:
            'wg-rush-w$_wave-p$phase-${DateTime.now().millisecondsSinceEpoch}',
        promptZh:
            '说出这个单词：${speakCard.gloss.isEmpty ? speakCard.lemma : _shortGloss(speakCard.gloss)}',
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
      _quizBusy = false;
      return;
    }
    _asked += asked;
    _correct += earned.round();

    final WordGuardMonster? boss = _boss;
    if (boss != null) {
      final double ratio = asked == 0 ? 0 : (earned / asked).clamp(0.0, 1.0);
      final double damage = 0.5 * (0.55 + 0.45 * ratio);
      setState(() {
        _flash = 1;
        boss.damage((boss.maxHp * damage).round(), ability: true);
        if (boss.dead) _onKill(boss);
      });
    }
    _quizBusy = false;
  }

  // ------------------------------------------------------------ 技能

  void _castBurst() {
    if (_energy < 100 || _finishing) return;
    setState(() {
      _energy = 0;
      _flash = 1;
      final int dmg = max(10, (_profile.atk * 2.2).round());
      for (final WordGuardMonster m in List<WordGuardMonster>.from(_enemies)) {
        m.damage(m.isBoss ? dmg * 4 : dmg * 2, ability: true);
        if (m.dead) _onKill(m);
      }
      _addFloat(
        x: 0.5,
        y: 0.5,
        text: '词爆！',
        color: WgPalette.gold,
        big: true,
      );
    });
  }

  void _castShield() {
    if (_energy < 60 || _finishing) return;
    setState(() {
      _energy -= 60;
      _shieldOn = true;
      _shieldClock = 4;
      _addFloat(
        x: 0.5,
        y: 0.62,
        text: '护盾 4 秒',
        color: WgPalette.leaf,
        big: true,
      );
    });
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
      await notifier.grantRewards(candy: _lootCandy, shards: _lootShards);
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

  // ------------------------------------------------------------ 画面

  void _moveSquad(Offset local) {
    setState(() {
      _squadX = (local.dx / _arena.width).clamp(0.1, 0.9);
      _squadY = (local.dy / _arena.height).clamp(0.52, 0.88);
    });
  }

  Size _arena = const Size(360, 600);

  @override
  Widget build(BuildContext context) {
    final WordGuardCollectiblesState state =
        ref.watch(wordGuardCollectiblesProvider);
    final WordGuardMonster? boss = _boss;
    return Scaffold(
      backgroundColor: WgPalette.night,
      body: InkRedIntro(
        child: WgBackdrop(
          asset: WgLaneArt.ofZone(widget.stage.zoneId),
          scrim: 0.24,
          child: SafeArea(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _loadError != null
                    ? Center(
                        child: Text(
                          _loadError!,
                          style: const TextStyle(color: Colors.white),
                        ),
                      )
                    : Column(
                        children: <Widget>[
                          _TopBar(
                            stage: widget.stage,
                            wave: _wave,
                            maxWaves: _maxWaves,
                            candy: state.candy + _lootCandy,
                            onQuit: () => Navigator.of(context).maybePop(),
                          ),
                          if (boss != null) _BossBar(boss: boss),
                          Expanded(
                            child: LayoutBuilder(
                              builder:
                                  (BuildContext context, BoxConstraints c) {
                                _arena = c.biggest;
                                return GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onPanStart: (DragStartDetails d) =>
                                      _moveSquad(d.localPosition),
                                  onPanUpdate: (DragUpdateDetails d) =>
                                      _moveSquad(d.localPosition),
                                  child: Stack(
                                    clipBehavior: Clip.none,
                                    children: <Widget>[
                                      for (final WordGuardMonster m in _enemies)
                                        _enemyView(m, c.biggest),
                                      for (final _RushBullet b in _bullets)
                                        _bulletView(b, c.biggest),
                                      _squadView(c.biggest),
                                      if (_shieldOn)
                                        Positioned(
                                          left: _squadX * c.maxWidth - 62,
                                          top: _squadY * c.maxHeight - 62,
                                          child: IgnorePointer(
                                            child: Container(
                                              width: 124,
                                              height: 124,
                                              decoration: BoxDecoration(
                                                shape: BoxShape.circle,
                                                color: WgPalette.leaf
                                                    .withValues(alpha: 0.16),
                                                border: Border.all(
                                                  color: WgPalette.leaf
                                                      .withValues(alpha: 0.7),
                                                  width: 2,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      for (final _FloatText f in _floats)
                                        _floatView(f, c.biggest),
                                      if (_flash > 0)
                                        Positioned.fill(
                                          child: IgnorePointer(
                                            child: Container(
                                              color: WgPalette.gold.withValues(
                                                alpha: 0.10 * _flash,
                                              ),
                                            ),
                                          ),
                                        ),
                                      if (_banner.isNotEmpty)
                                        Positioned(
                                          left: 10,
                                          right: 10,
                                          top: 6,
                                          child: IgnorePointer(
                                            child: _KillBanner(
                                              key: ValueKey<int>(_bannerSeq),
                                              text: _banner,
                                            ),
                                          ),
                                        ),
                                      Positioned(
                                        left: 6,
                                        bottom: 10,
                                        child: _MiniBagChip(
                                          count: state.wordCards.length,
                                          onTap: () =>
                                              showWordGuardBagSheet(context),
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ),
                          _BottomBar(
                            barrier: _barrier / _barrierMax,
                            energy: _energy,
                            onQuiz: () => _askQuestion(manual: true),
                            onBurst: _castBurst,
                            onShield: _castShield,
                          ),
                        ],
                      ),
          ),
        ),
      ),
    );
  }

  Widget _enemyView(WordGuardMonster m, Size size) {
    final double x = (_ex[m.id] ?? 0.5) * size.width;
    final double y = m.progress.clamp(-0.05, 1.0) * size.height;
    final double side = m.isBoss ? 104 : 58;
    // 小怪用带透明通道的蘑菇，其余头像素材是黑底方图，统一裁成圆章。
    final String asset = m.isBoss
        ? WordGuardAssets.bossTreeForgetPortrait
        : m.flying
            ? WordGuardAssets.enemyBatTypoIcon
            : 'assets/word_guard/mob_mushroom_puff.webp';
    final bool circle = m.isBoss || m.flying;
    final bool low = m.hp / m.maxHp < 0.4;
    return Positioned(
      left: x - side / 2,
      top: y - side / 2,
      child: IgnorePointer(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: const Color(0xF2FFF8E1),
                borderRadius: BorderRadius.circular(6),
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
            if (!m.isBoss) ...<Widget>[
              const SizedBox(height: 2),
              SizedBox(
                width: side * 0.8,
                height: 4,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: LinearProgressIndicator(
                    value: (m.hp / m.maxHp).clamp(0.0, 1.0),
                    backgroundColor: Colors.black45,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      low ? WgPalette.danger : WgPalette.leaf,
                    ),
                  ),
                ),
              ),
            ],
            SizedBox(
              width: side,
              height: side,
              child: circle
                  ? ClipOval(
                      child: Image.asset(asset, fit: BoxFit.cover),
                    )
                  : Image.asset(asset, fit: BoxFit.contain),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bulletView(_RushBullet b, Size size) {
    return Positioned(
      left: b.x * size.width - 5,
      top: b.y * size.height - 10,
      child: IgnorePointer(
        child: Container(
          width: 10,
          height: 18,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(5),
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[Color(0xFFFFE9A8), BrandPalette.gold],
            ),
          ),
        ),
      ),
    );
  }

  Widget _squadView(Size size) {
    final List<WordGuardPetDef> squad = <WordGuardPetDef>[
      _profile.pet,
      ..._profile.supportPets.take(2),
    ];
    return Positioned(
      left: _squadX * size.width - 58,
      top: _squadY * size.height - 46,
      child: IgnorePointer(
        child: SizedBox(
          width: 116,
          height: 100,
          child: Stack(
            alignment: Alignment.bottomCenter,
            children: <Widget>[
              Container(
                width: 92,
                height: 26,
                margin: const EdgeInsets.only(bottom: 4),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  gradient: RadialGradient(
                    colors: <Color>[
                      BrandPalette.brandRed.withValues(alpha: 0.35),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  for (int i = 0; i < squad.length; i++)
                    Container(
                      width: i == 0 ? 68 : 42,
                      height: i == 0 ? 68 : 42,
                      margin: EdgeInsets.only(left: i == 0 ? 0 : 4),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: i == 0
                              ? BrandPalette.gold
                              : Colors.white.withValues(alpha: 0.7),
                          width: i == 0 ? 2 : 1.4,
                        ),
                      ),
                      child: ClipOval(
                        child: Image.asset(
                          WordGuardAssets.petIcon(squad[i].id),
                          fit: BoxFit.cover,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _floatView(_FloatText f, Size size) {
    final double t = f.life.clamp(0.0, 1.0);
    return Positioned(
      left: f.x * size.width - 40,
      top: (f.y - (1 - t) * 0.06) * size.height,
      child: IgnorePointer(
        child: Opacity(
          opacity: t,
          child: SizedBox(
            width: 80,
            child: Text(
              f.text,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: f.big ? 13 : 11,
                fontWeight: FontWeight.w900,
                color: f.color,
                shadows: const <Shadow>[
                  Shadow(color: Colors.black87, blurRadius: 4),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ 数据

class _RushBullet {
  _RushBullet({required this.x, required this.y, required this.power});

  final double x;
  double y;
  final int power;
}

class _FloatText {
  _FloatText({
    required this.x,
    required this.y,
    required this.text,
    required this.color,
    this.big = false,
  });

  final double x;
  final double y;
  final String text;
  final Color color;
  final bool big;
  double life = 1;
}

// ------------------------------------------------------------------ 组件

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.stage,
    required this.wave,
    required this.maxWaves,
    required this.candy,
    required this.onQuit,
  });

  final WordGuardStage stage;
  final int wave;
  final int maxWaves;
  final int candy;
  final VoidCallback onQuit;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
      child: Row(
        children: <Widget>[
          _RoundIcon(icon: Icons.close_rounded, onTap: onQuit),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '${zoneOf(stage.zoneId).name} · 第 ${stage.indexInZone} 关',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          value: wave / maxWaves,
                          minHeight: 6,
                          backgroundColor: Colors.white24,
                          valueColor: const AlwaysStoppedAnimation<Color>(
                            BrandPalette.brandRed,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '$wave/$maxWaves 波',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          const Icon(
            Icons.local_dining_rounded,
            size: 16,
            color: BrandPalette.candy,
          ),
          const SizedBox(width: 3),
          Text(
            '$candy',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _BossBar extends StatelessWidget {
  const _BossBar({required this.boss});

  final WordGuardMonster boss;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
      child: Column(
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(
                Icons.local_fire_department_rounded,
                size: 14,
                color: BrandPalette.danger,
              ),
              const SizedBox(width: 4),
              Text(
                '${boss.card.lemma}  首领',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: (boss.hp / boss.maxHp).clamp(0.0, 1.0),
              minHeight: 9,
              backgroundColor: Colors.black45,
              valueColor: const AlwaysStoppedAnimation<Color>(
                BrandPalette.danger,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.barrier,
    required this.energy,
    required this.onQuiz,
    required this.onBurst,
    required this.onShield,
  });

  final double barrier;
  final int energy;
  final VoidCallback onQuiz;
  final VoidCallback onBurst;
  final VoidCallback onShield;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
      child: Column(
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(
                Icons.shield_rounded,
                size: 14,
                color: Colors.white70,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: barrier.clamp(0.0, 1.0),
                    minHeight: 8,
                    backgroundColor: Colors.black45,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      barrier < 0.35 ? BrandPalette.danger : BrandPalette.leaf,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '能量 $energy',
                style: const TextStyle(
                  color: BrandPalette.gold,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              _SkillButton(
                label: '答题',
                icon: Icons.quiz_rounded,
                color: BrandPalette.brandRed,
                enabled: true,
                onTap: onQuiz,
              ),
              const SizedBox(width: 10),
              _SkillButton(
                label: '词爆',
                icon: Icons.flare_rounded,
                color: BrandPalette.candy,
                enabled: energy >= 100,
                onTap: onBurst,
              ),
              const SizedBox(width: 10),
              _SkillButton(
                label: '护盾',
                icon: Icons.verified_user_rounded,
                color: BrandPalette.leaf,
                enabled: energy >= 60,
                onTap: onShield,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SkillButton extends StatelessWidget {
  const _SkillButton({
    required this.label,
    required this.icon,
    required this.color,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color color;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: enabled ? onTap : null,
        child: Container(
          height: 58,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(BrandPalette.radiusCard),
            color: enabled ? color : Colors.white12,
            boxShadow: enabled
                ? <BoxShadow>[
                    BoxShadow(
                      color: color.withValues(alpha: 0.4),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : null,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(icon, color: Colors.white, size: 20),
              const SizedBox(height: 2),
              Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoundIcon extends StatelessWidget {
  const _RoundIcon({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 30,
        height: 30,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          color: Color(0x33000000),
        ),
        child: Icon(icon, size: 17, color: Colors.white),
      ),
    );
  }
}

class _MiniBagChip extends StatelessWidget {
  const _MiniBagChip({required this.count, required this.onTap});

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
          color: const Color(0xCC000000),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: Colors.white24),
        ),
        child: Row(
          children: <Widget>[
            const Icon(
              Icons.style_rounded,
              size: 13,
              color: Colors.white70,
            ),
            const SizedBox(width: 4),
            Text(
              '$count',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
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
    duration: const Duration(milliseconds: 1500),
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
        final double t = _c.value;
        return Opacity(
          opacity: t < 0.15 ? t / 0.15 : (1 - (t - 0.15) / 0.85).clamp(0.0, 1.0),
          child: Transform.translate(offset: Offset(0, -6 * t), child: child),
        );
      },
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color: const Color(0xE6000000),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: BrandPalette.gold.withValues(alpha: 0.6),
            ),
          ),
          child: Text(
            widget.text,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }
}
