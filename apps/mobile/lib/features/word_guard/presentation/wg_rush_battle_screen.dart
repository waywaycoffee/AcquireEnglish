import '../../shared/audio/reward_preferences.dart';
import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import '../../shared/data/aliyun_speech_service.dart';
import 'game_speech.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/brand_palette.dart';
import '../../boss_speak/domain/boss_speak_loop.dart';
import '../../boss_speak/presentation/boss_speak_sheet.dart';
import '../../shared/presentation/global_back_bubble.dart';
import '../../words/domain/syllabus_book.dart';
import '../../words/presentation/syllabus_books_provider.dart';
import '../../words/presentation/word_book_provider.dart';
import '../domain/word_guard_assets.dart';
import '../domain/word_guard_collectibles.dart';
import '../domain/word_guard_models.dart';
import '../domain/forest_boss_challenge.dart';
import '../domain/forest_learning.dart';
import '../domain/battle_motion.dart';
import '../../daily_review/domain/daily_review.dart';
import '../../daily_review/domain/memory_item.dart';
import '../../daily_review/presentation/daily_review_provider.dart';
import '../../authentication/presentation/account_storage.dart';
import '../domain/word_guard_stages.dart';
import '../domain/wg_stage_tier.dart';
import 'boss_quiz_sheet.dart';
import 'pet_shell_buddy.dart' show popShellPetQuiet, pushShellPetQuiet;
import 'fx/ink_red_intro.dart';
import 'fx/forest_burst.dart';
import 'fx/mochu_media.dart';
import 'fx/skill_motion.dart';
import 'game/wg_pet_actor.dart';
import 'game/forest_monkey.dart';
import '../domain/forest_team.dart';
import 'game/wg_skin.dart';
import 'word_guard_bag_sheet.dart';
import 'word_guard_collectibles_provider.dart';
import 'word_guard_result_screen.dart';
import 'wg_battle_audio.dart';
import 'wg_skills.dart';

part 'fx/wg_battle_fx.dart';

/// 单词守卫森林 · 潮涌守卫战。
///
/// 参考《僵尸开跑》那类竖屏割草：单词怪成潮从上方压下来，宠物固定在林道上
/// 自动开火，玩家不控走位——答对题换一张技能卡，再手动决定什么时候放技能。
/// 技能数值全部由宠物攻击 / 生命 / 护甲推导，养宠越强，同一张卡越狠。
class WgRushBattleScreen extends ConsumerStatefulWidget {
  const WgRushBattleScreen({
    required this.stage,
    this.tier = WgStageTier.normal,
    this.forcedDeck,
    this.prepareAssets,
    this.support,
    this.party,
    this.endless = false,
    this.bookTitle = '',
    super.key,
  });

  /// Optional preloader for hosts with an existing asset cache.
  final Future<void> Function(BuildContext, Set<String>)? prepareAssets;
  final WordGuardStage stage;

  /// 难度档位：同一关按档位放大怪物血量/移速/密度与漏怪惩罚。
  final WgStageTier tier;
  final List<WordGuardCard>? forcedDeck;
  final WordGuardPetId? support;
  final List<WordGuardPetId?>? party;
  final bool endless;
  final String bookTitle;

  @override
  ConsumerState<WgRushBattleScreen> createState() => _WgRushBattleScreenState();
}

class _WgRushBattleScreenState extends ConsumerState<WgRushBattleScreen>
    with SingleTickerProviderStateMixin {
  static const int _skillSlots = 4;
  static const double _quizManualCd = 12;
  static const int _maxAlive = 16;

  final Random _rng = Random();
  final WgBattleAudio _audio = WgBattleAudio.instance;

  Ticker? _ticker;
  Duration _last = Duration.zero;
  double _laneHeight = 600;
  double _targetY(_Mob m) => laneY(m.progress, _laneHeight, boss: m.boss);
  final BattleClock _motion = BattleClock();
  final List<_Impact> _impacts = <_Impact>[];
  double _lastHaptic = -1;
  double _lastKill = -10;
  int _chain = 0;
  int _quizRun = 0;
  final ValueNotifier<double> _fxTime = ValueNotifier<double>(0);
  late final _BattleFxPainter _effects = _BattleFxPainter(this);
  late final _SparkPainter _sparks = _SparkPainter(this);
  bool _quietFx = false;
  final Map<String, ui.Image> _sheets = <String, ui.Image>{};
  final ValueNotifier<int> _filmFrame = ValueNotifier<int>(0);
  final Set<String> _loadingSheets = <String>{};

  Future<void> _prepareSheet(String id) async {
    if (_quietFx || _sheets.containsKey(id) || !_loadingSheets.add(id)) return;
    final ui.Image? image = await ForestMedia.shared.sheet(id);
    _loadingSheets.remove(id);
    if (image == null) return;
    if (!mounted || _finishing) {
      image.dispose();
      return;
    }
    _sheets[id] = image;
    for (final _Mob mob in _mobs) {
      if (_filmId(mob) == id) mob.sprite = null;
    }
  }

  int _petActionSeq = 0;
  double _nextPetAttack = 0;
  WgPetAction _petAction = WgPetAction.idle;

  void _react(WgPetAction action) {
    if (_quietFx) return;
    _nextPetAttack = _clock + (action == WgPetAction.cheer ? 1.65 : .75);
    _petAction = action;
    _petActionSeq++;
  }

  bool _started = false;

  /// 战斗内部时钟，技能冷却都用它算。
  double _clock = 0;

  List<WordGuardCard> _deck = <WordGuardCard>[];
  int _deckIndex = 0;
  int _correct = 0;
  int _asked = 0;
  int _skipped = 0;
  bool _secondChance = true;
  double _chillUntil = 0;
  int _assistSeq = 0;
  late final String _account;
  bool _hasPet(WordGuardPetId id) =>
      _profile.pet.id == id || _wings.contains(id);
  bool _paired(ForestCombo c) => c.paired(_skills.map((s) => s.id));
  bool _spare() {
    if (!_secondChance || !_hasPet(WordGuardPetId.hamster)) return false;
    _secondChance = false;
    _assistSeq++;
    _bannerSeq++;
    _banner = '栗栗鼠帮忙 · 这次不扣屏障';
    return true;
  }

  Future<int> _queueMisses(List<WordGuardCard> cards) async {
    int saved = 0;
    for (final c in cards) {
      if (!mounted || ref.read(studyAccountProvider) != _account) break;
      try {
        final review = ref.read(dailyReviewProvider.notifier);
        final key = c.reviewKey.isEmpty
            ? 'forest:${c.lemma.toLowerCase()}'
            : c.reviewKey;
        if (c.reviewKey.isNotEmpty) {
          await review.reviewToday(key);
        } else {
          await review.ingestMemoryItem(
            MemoryItem(
              key: key,
              kind: ReviewKind.word,
              question: c.lemma,
              answer: c.gloss,
              english: c.example,
              chinese: c.gloss,
              sourceLabel: c.source,
              origin: 'forest',
            ),
            dueAfter: Duration.zero,
          );
        }
        if (!mounted) break;
        final state = ref.read(dailyReviewProvider);
        if (state.storageError == null && state.records.containsKey(key))
          saved++;
      } catch (e) {
        debugPrint('Forest review unavailable: $e');
      }
    }
    return saved;
  }

  final List<WordGuardCard> _wrong = <WordGuardCard>[];

  late final GameSpeech _speech;
  final Map<String, String> _bookClips = <String, String>{};
  bool _voiceWarningShown = false;
  final List<WgWordCard> _speakQueue = <WgWordCard>[];
  Timer? _speakTimer;
  final Set<String> _spokenWords = <String>{};

  final List<_Mob> _mobs = <_Mob>[];
  final List<_Bullet> _bullets = <_Bullet>[];
  final List<_FloatText> _floats = <_FloatText>[];
  final List<_Pulse> _pulses = <_Pulse>[];
  final List<_Beam> _beams = <_Beam>[];
  final List<WordGuardCard> _markQueue = <WordGuardCard>[];

  final List<WgSkillSlot> _skills = <WgSkillSlot>[];

  WordGuardCombatProfile _profile = wordGuardMiniCombatProfile();
  int _barrier = 100;
  int _barrierMax = 100;

  int _wave = 1;
  int _spawned = 0;
  int _waveSize = 6;
  double _spawnClock = 0;
  double _waveGap = 1.0;

  double _fireClock = 0;
  double _manualCd = 0;

  /// 炮塔持续开火，手指只负责把炮口掰过去：
  /// 按下并拖动 → 炮口实时跟随手指，满伤害；松手 → 炮口停在那一刻继续打，
  /// 随后缓慢回正到最近的威胁，伤害也随之衰减回自动档。
  Offset? _aimNorm;
  int? _aimPointer;

  /// 手动瞄准的有效期。松手后仍延续 [_aimGrace] 秒，之后炮口开始回正。
  double _aimHoldUntil = 0;
  static const double _aimGrace = 1.5;

  /// 炮口当前绝对角度（屏幕坐标系，朝上为 -pi/2）。
  double _turretAngle = -pi / 2;

  /// 词门事件：跑道中段出现左/右两扇门，门上是两个英文单词，
  /// 顶部给出中文题干，打中正确的那扇才算过关。
  _WordGate? _gate;
  double _gateClock = 0;
  int _gateUsed = 0;
  double _atkBuffUntil = 0;
  double _atkBuffMul = 1;

  double _shieldUntil = 0;
  double _rapidUntil = 0;
  double _thornUntil = 0;
  double _thornTick = 0;

  double _shake = 0;
  double _flash = 0;
  Color _flashColor = BrandPalette.gold;
  ForestBurst? _burst;
  double _lastFlash = -10;

  void _burstLight(Color tint) {
    if (_quietFx) return;
    _flashColor = tint;
    _shake = 1;
    _flash = 1;
    final now = _fxTime.value;
    if (now - _lastFlash >= 1.2) _lastFlash = now;
    _burst = ForestBurst(_fxTime, now, tint, _sheets, flashStart: _lastFlash);
  }

  int _kills = 0;
  int _leaks = 0;
  int _lootCandy = 0;
  int _lootShards = 0;
  bool _quizBusy = false;
  ForestBossChallenge _challenge = ForestBossChallenge();
  bool _finishing = false;
  bool _loading = true;
  String? _loadError;
  String _banner = '';
  int _bannerSeq = 0;

  WgTierRules get _rules => rulesOfTier(widget.tier);
  int get _maxWaves => widget.stage.waveCount;
  bool get _isBossWave => widget.endless ? _wave % 5 == 0 : _wave == _maxWaves;
  List<String> _pool = const [];
  List<WordGuardPetId?> _wings = const [];

  /// 三路出怪：左 / 中 / 右三条林道，每波把落点打乱后轮流派人。
  static const List<double> _laneXs = <double>[0.2, 0.5, 0.8];
  final List<int> _laneOrder = <int>[0, 1, 2];
  int _laneCursor = 0;

  _Mob? get _boss {
    for (final _Mob m in _mobs) {
      if (m.boss && !m.dead) return m;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _account = ref.read(studyAccountProvider);
    pushShellPetQuiet();
    _speech = GameSpeech(
      (String text) {
        final String key = text.trim().toLowerCase();
        final String? clip = _deck
            .where((WordGuardCard c) => c.lemma.trim().toLowerCase() == key)
            .map((WordGuardCard c) => c.audioUrl.trim())
            .where(
              (String url) =>
                  url.startsWith('https://') || url.startsWith('http://'),
            )
            .firstOrNull;
        return GameSpeech.audio(
          ref.read(aliyunSpeechServiceProvider),
          text,
          clip ?? _bookClips[key],
        );
      },
      () {
        if (!mounted || _voiceWarningShown) return;
        _voiceWarningShown = true;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('暂无可用的单词录音，请查看释义。')));
      },
    );
    _ticker = createTicker(_onTick);
    globalBackBubbleSuppressed.value = true;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool quiet =
        MediaQuery.disableAnimationsOf(context) || RewardPreferences.reduced;
    if (_quietFx != quiet) {
      for (final _Mob mob in _mobs) {
        mob.sprite = null;
      }
      _quietFx = quiet;
      if (quiet) _burst = null;
    }
    if (_started) return;
    _started = true;
    unawaited(_bootstrap());
  }

  @override
  void dispose() {
    globalBackBubbleSuppressed.value = false;
    popShellPetQuiet();
    _ticker?.dispose();
    _fxTime.dispose();
    _filmFrame.dispose();
    for (final ui.Image image in _sheets.values) {
      image.dispose();
    }
    _cancelSpeech();
    unawaited(_audio.stopMusic());
    super.dispose();
  }

  Future<void> _bootstrap() async {
    final List<WordGuardCard> deck = _loadDeck();
    final Set<String> needed = deck
        .where((WordGuardCard c) => c.audioUrl.trim().isEmpty)
        .map((WordGuardCard c) => c.lemma.trim().toLowerCase())
        .toSet();
    for (final SyllabusBook book in ref.read(syllabusBooksProvider).all) {
      if (needed.isEmpty) break;
      for (final SyllabusWord word in book.words) {
        final String url = (word.audioUs.isEmpty ? word.audioUk : word.audioUs)
            .trim();
        if (!url.startsWith('https://') && !url.startsWith('http://')) continue;
        final String key = word.word.trim().toLowerCase();
        if (needed.remove(key)) _bookClips[key] = url;
        if (needed.isEmpty) break;
      }
    }
    final Set<String> art = <String>{
      WgLaneArt.ofZone(widget.stage.zoneId),
      WordGuardAssets.bossForZone(widget.stage.zoneId),
      for (final String kind
          in (widget.endless ? forestKinds : widget.stage.enemyPool))
        _enemyArt(kind),
    };
    final Future<void> Function(BuildContext, Set<String>)? prepare =
        widget.prepareAssets;
    if (prepare != null) {
      await prepare(context, art);
    } else {
      await Future.wait<void>(<Future<void>>[
        _audio.prepare(),
        for (final String asset in art)
          precacheImage(
            AssetImage(asset),
            context,
            onError: (Object error, StackTrace? trace) {
              debugPrint('Battle art unavailable: $asset ($error)');
            },
          ),
      ]);
    }
    if (!mounted) return;
    setState(() {
      final inventory = ref.read(wordGuardCollectiblesProvider);
      _profile = inventory.combatProfile;
      _wings = forestWings(
        inventory,
        widget.party ?? (widget.support == null ? null : [widget.support]),
      );
      _barrierMax = (_profile.barrierMax * _rules.barrierMul).round().clamp(
        1,
        999,
      );
      _barrier = _barrierMax;
      _deck = deck;
      _loading = false;
      _loadError = widget.endless && !inventory.canSurvive
          ? '通关全部 30 关后开启无尽'
          : deck.length < 4
          ? '词库太少，先去选一本词书'
          : null;
      if (_loadError == null) {
        _markQueue
          ..clear()
          ..addAll(deck.take(10));
        _startWave(reset: true);
      }
    });
    if (_loadError == null) {
      _ticker?.start();
      unawaited(_audio.startMusic());
    }
  }

  List<WordGuardCard> _loadDeck() {
    final List<WordGuardCard>? forced = widget.forcedDeck;
    if (forced != null && forced.isNotEmpty) {
      return List<WordGuardCard>.from(forced)..shuffle(_rng);
    }
    final List<WordGuardCard> pool = <WordGuardCard>[];
    final SyllabusBooksState syllabus = ref.read(syllabusBooksProvider);
    final SyllabusBook? book = syllabus.activeBook;
    if (book != null) {
      for (final SyllabusWord w in book.words) {
        final String lemma = w.word.trim();
        if (lemma.isEmpty) continue;
        pool.add(
          WordGuardCard(
            lemma: lemma,
            gloss: w.gloss,
            audioUrl: w.audioUs.isNotEmpty ? w.audioUs : w.audioUk,
          ),
        );
      }
    }
    if (pool.length < 6) {
      try {
        for (final WordEntry entry in ref.read(wordBookProvider)) {
          final String lemma = entry.word.trim();
          if (lemma.isEmpty) continue;
          if (pool.any((WordGuardCard c) => c.lemma == lemma)) continue;
          final String gloss =
              (entry.definitionCn ??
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
    return pool.take(min(20, pool.length)).toList(growable: false);
  }

  /// 词库释义常带词性与多个义项，选项里只留最前的一个短语。
  static String _shortGloss(String raw) {
    String t = raw.trim();
    for (final String sep in <String>[
      ' vt.',
      ' vi.',
      ' v.',
      ' n.',
      ' a.',
      ' ad.',
      ' adj.',
      ' adv.',
      ' prep.',
      ' conj.',
      ' pron.',
      '；',
      ';',
      '。',
      '\n',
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

  // ------------------------------------------------------------ 波次

  void _startWave({bool reset = false}) {
    if (reset) {
      _wave = 1;
      _mobs.clear();
      _bullets.clear();
      _gateUsed = 0;
    }
    _pool = widget.endless
        ? forestPool(widget.stage, _wave)
        : widget.stage.enemyPool;
    if (widget.endless && _isBossWave) {
      _challenge = ForestBossChallenge();
      _deckIndex += 6;
    }
    // 词门允许跨波保留到自然超时；只在首领波收掉，避免和首领答题撞在一起。
    if (_isBossWave) _gate = null;
    if (_hasPet(WordGuardPetId.catSnow)) _chillUntil = _clock + 3;
    if (!reset && _hasPet(WordGuardPetId.gecko))
      _barrier = min(_barrierMax, _barrier + 6);
    _assistSeq++;
    if (reset) {
      _volley = 0;
      for (final ForestFilm effect in ForestFilm.effects) {
        unawaited(_prepareSheet(effect.id));
      }
    }
    if (reset || _isBossWave || widget.endless) {
      for (final String id in _pool) {
        unawaited(_prepareSheet(specialArt[id] ?? id));
      }
    }
    // Warm up one wave early. Retry missing clips when the boss wave begins.
    if (widget.endless
        ? _wave % 5 >= 4 || _isBossWave
        : _wave >= _maxWaves - 1) {
      unawaited(_prepareSheet(_bossId));
      unawaited(_prepareSheet(WgSkillId.wordBurst.name));
      for (final String clip in ForestFilm.bossActions.keys) {
        unawaited(_prepareSheet('${_bossId}_$clip'));
      }
    }
    if (widget.endless || widget.stage.id >= 16)
      unawaited(_prepareSheet('moth'));
    _gateClock = 0;
    _spawned = 0;
    _spawnClock = 0;
    _waveGap = reset ? 0.8 : 1.1;
    _waveSize =
        forestMobCount(_wave, bossWave: _isBossWave, endless: widget.endless) +
        (_isBossWave ? 1 : 0) +
        _rules.extraPerWave;
    _laneOrder.shuffle(_rng);
    _laneCursor = 0;
  }

  void _spawnMob() {
    final bool boss = _isBossWave && _spawned == _waveSize - 1;
    final bool marked =
        !boss &&
        _markQueue.isNotEmpty &&
        (_spawned == 0 || _spawned == 3 || _mobs.length < 3);
    final WordGuardCard card = marked
        ? _markQueue.removeAt(0)
        : _deck[(_spawned + _wave) % _deck.length];
    final List<String> pool = _pool;
    final String poolWord = pool[_spawned % pool.length];
    final _MobKind kind = boss
        ? _MobKind.boss
        : switch (poolWord) {
            'flyer' => _MobKind.flyer,
            'shield' => _MobKind.shield,
            'split' => _MobKind.split,
            'heal' => _MobKind.heal,
            'summon' => _MobKind.summon,
            _ => _MobKind.slime,
          };
    final WgTierRules r = _rules;
    final double strength = forestHp(
      attack: _profile.atk,
      wings: _wings.length,
      wave: _wave,
      stage: widget.stage.id,
      monkey: _wings.contains(null),
      endless: widget.endless,
    );
    final ranged =
        !boss &&
        forestRanged(
          stage: widget.stage.id,
          wave: _wave,
          spawn: _spawned,
          endless: widget.endless,
        );
    final factor = boss
        ? ForestBossChallenge.healthFactor(
            widget.stage.id,
            endless: widget.endless,
          )
        : ranged
        ? .9
        : forestHealthFactor(poolWord);
    final hp = (strength * factor * r.hpMul).round();
    final double speed =
        (boss
            ? 0.030
            : (0.055 + min(12, _wave) * 0.005) *
                  switch (kind) {
                    _MobKind.flyer => 1.28,
                    _MobKind.shield => 0.8,
                    _MobKind.heal => 0.86,
                    _ => 1.0,
                  }) *
        r.speedMul;
    // 三路出怪：按打乱后的列序轮流落位，首领居中。
    final double x = boss
        ? 0.5
        : _laneXs[_laneOrder[_laneCursor++ % _laneOrder.length]];
    _mobs.add(
      _Mob(
        id: '${boss ? 'boss' : 'm'}_${_wave}_$_spawned',
        card: card,
        kind: ranged ? _MobKind.moth : kind,
        ranged: ranged,
        hp: hp,
        maxHp: hp,
        speed: speed,
        x: x,
        progress: -0.04 - _rng.nextDouble() * 0.04,
        marked: marked,
      ),
    );
  }

  int _incoming({bool boss = false, bool ranged = false}) => forestDamage(
    stage: widget.stage.id,
    endless: widget.endless,
    boss: boss,
    ranged: ranged,
    armor: _profile.armor,
    multiplier: _rules.leakMul,
  );

  void _chargeShot(_Mob m, double dt, bool frozen) {
    if (m.fired || frozen) return;
    if (m.boss) {
      if (_challenge.phase < 2) return;
    } else if (!m.ranged || m.progress < .18) {
      return;
    }
    if (m.charge == 0) {
      _addFloat(
        x: m.x,
        y: _targetY(m),
        text: m.boss ? '首领蓄力 · 开盾格挡' : '远程蓄力',
        color: WgPalette.danger,
      );
    }
    m.charge += dt / (m.boss ? 2.4 : 2);
    if (m.charge < 1) return;
    m.fired = true;
    m.actionStart = m.age;
    final blocked = _shieldUntil > _clock;
    final damage = blocked ? 0 : _incoming(ranged: true) * (m.boss ? 2 : 1);
    _barrier = max(0, _barrier - damage);
    _beams.add(
      _Beam(
        x1: m.x,
        y1: _targetY(m),
        x2: _petAnchor.dx,
        y2: _petAnchor.dy,
        color: blocked ? WgPalette.leaf : WgPalette.danger,
      ),
    );
    _addFloat(
      x: .5,
      y: .8,
      text: blocked ? '格挡' : '远袭 -$damage',
      color: blocked ? WgPalette.leaf : WgPalette.danger,
    );
    if (!blocked) {
      _react(WgPetAction.hurt);
      _audio.play(WgSfx.breach);
    }
  }

  // ------------------------------------------------------------ 主循环

  void _onTick(Duration elapsed) {
    if (_loading || _finishing || _loadError != null) {
      _last = elapsed;
      return;
    }
    final double dt = ((elapsed - _last).inMicroseconds / 1000000).clamp(
      0.0,
      0.05,
    );
    _last = elapsed;
    if (dt <= 0 || _quizBusy) return;
    // Independent of the 30 Hz simulation. Notify even on the final tick
    // so the retained layer is cleared when the last effect disappears.
    _pulses.removeWhere((_Pulse p) => (p.life -= dt * 1.8) <= 0);
    _beams.removeWhere((_Beam b) => (b.life -= dt * 2.6) <= 0);
    _fxTime.value += dt;
    if (!_quietFx) _filmFrame.value = (_fxTime.value * 10).floor() % 25;
    _impacts.removeWhere(
      (_Impact hit) => _fxTime.value - hit.start >= hit.duration,
    );
    final double step = _motion.advance(dt);
    if (step > 0) _simulate(step);
  }

  void _simulate(double dt) {
    if (_quizBusy) return;
    setState(() {
      _clock += dt;
      if (_burst != null &&
          _fxTime.value - _burst!.start >= ForestBurst.duration) {
        _burst = null;
      }
      if (_shake > 0) _shake = max(0, _shake - dt * 3.2);
      if (_flash > 0) {
        _flash = max(0, _flash - dt * 2.6);
        if (_flash == 0) _flashColor = BrandPalette.gold;
      }
      if (_showDeath && _mobs.isEmpty) return;
      if (_manualCd > 0) _manualCd = max(0, _manualCd - dt);

      // 答题只走手动按钮，不再定时弹出：避免和词门抢时间。
      _waveGap -= dt;
      if (_waveGap <= 0 &&
          _spawned < _waveSize &&
          _mobs.where((_Mob m) => !m.boss).length < _maxAlive) {
        _spawnClock -= dt;
        if (_spawnClock <= 0) {
          _spawnMob();
          _spawned++;
          _spawnClock = _isBossWave ? 1.8 : 0.42 * _rules.spawnMul;
        }
      }

      // 词门：场上怪够多时才弹，每场最多 3 次，不打断首领战。
      final int alive = _mobs.where((_Mob m) => !m.boss).length;
      if (_gate != null) {
        if (_clock > _gate!.expire) {
          _gate = null;
          _addFloat(x: 0.5, y: 0.22, text: '词门溜走了', color: Colors.white70);
        }
      } else if ((widget.endless || _gateUsed < 4) &&
          alive >= 2 &&
          !_isBossWave) {
        _gateClock += dt;
        if (_gateClock >= 4.5) {
          _gateClock = 0;
          _openGate();
        }
      }

      for (final _Mob m in List<_Mob>.from(_mobs)) {
        m.age += dt;
        double factor = m.slowUntil > _clock || _chillUntil > _clock
            ? 0.45
            : 1.0;
        if (_shieldUntil > _clock) factor *= 0.55;
        _chargeShot(m, dt, m.slowUntil > _clock || _chillUntil > _clock);
        m.velocity = m.speed * factor;
        m.progress += m.velocity * dt;
        if (m.kind == _MobKind.heal && m.age >= 3.5) {
          m.age = 0;
          for (final ally in _mobs) {
            if (ally == m ||
                ally.boss ||
                ally.hp >= ally.maxHp ||
                (ally.progress - m.progress).abs() > .24)
              continue;
            m.actionStart = m.age;
            ally.hp = min(ally.maxHp, ally.hp + max(1, ally.maxHp ~/ 10));
            _pulses.add(
              _Pulse(
                skill: WgSkillId.healPulse,
                x: ally.x,
                y: _targetY(ally),
                color: WgPalette.leaf,
                radius: .12,
              ),
            );
            break;
          }
        }
        if (m.kind == _MobKind.summon &&
            m.age > 3.0 &&
            _mobs.length < _maxAlive + 4) {
          m.age = 0;
          _mobs.add(
            _Mob(
              id: '${m.id}n${DateTime.now().microsecondsSinceEpoch}',
              card: m.card,
              progress: max(0.0, m.progress - 0.1),
              hp: max(3, m.maxHp ~/ 3),
              maxHp: max(3, m.maxHp ~/ 3),
              speed: m.speed * 1.15,
              x: (m.x + (_rng.nextDouble() - 0.5) * 0.16).clamp(0.08, 0.92),
            ),
          );
        }
        if (m.progress >= 1.0) {
          _mobs.remove(m);
          final bool blocked = _shieldUntil > _clock;
          final dmg = _incoming(boss: m.boss);
          if (!blocked) {
            _leaks++;
            _barrier = (_barrier - dmg).clamp(0, _barrierMax);
            _audio.play(WgSfx.breach);
            _react(WgPetAction.hurt);
            _shake = max(_shake, 0.8);
            _flash = max(_flash, 0.5);
          }
          _addFloat(
            x: m.x,
            y: 0.9,
            text: blocked ? '挡下' : '-$dmg',
            color: blocked ? WgPalette.leaf : WgPalette.danger,
            big: true,
          );
        }
      }

      // 炮口转向由手指决定；没有手指时慢慢扫向最近的威胁。
      _updateTurret(dt);
      // 手动瞄准过期后清掉准星，方向已经交给自动回正了。
      if (_aimPointer == null &&
          _aimNorm != null &&
          _clock > _aimHoldUntil + 0.2) {
        _aimNorm = null;
      }

      // 宠物自动开火：射速受连珠影响；手指掰着炮口时射得更快。
      _fireClock -= dt;
      final double hold = _aimHold();
      final double interval = _rapidUntil > _clock
          ? (0.23 - 0.07 * hold)
          : (0.35 - 0.04 * hold);
      if (_fireClock <= 0 && _mobs.isNotEmpty) {
        _fireClock = interval;
        _fire();
      }

      for (final _Bullet b in List<_Bullet>.from(_bullets)) {
        b.x += b.vx * b.speed * dt;
        b.y += b.vy * b.speed * dt;
        if (b.x < -0.1 || b.x > 1.1 || b.y < -0.1 || b.y > 1.1) {
          _bullets.remove(b);
          continue;
        }
        // 词门优先判定：子弹先打门，再打怪。
        // 只有手动瞄准射出的子弹才能打开词门，避免自动弹道替玩家做选择。
        final _WordGate? gate = _gate;
        if (b.manual && gate != null && !gate.resolved) {
          final bool? side = gate.hitSide(b.x, b.y);
          if (side != null) {
            _bullets.remove(b);
            _resolveGate(gate, left: side);
            continue;
          }
        }
        for (final _Mob m in _mobs) {
          if (m.dead) continue;
          final double rx = m.boss ? 0.17 : 0.085;
          final double ry = m.boss ? 0.13 : 0.07;
          final double nx = (m.x - b.x) / rx;
          final double ny = (_targetY(m) - b.y) / ry;
          if (nx * nx + ny * ny <= 1) {
            // 手动瞄准的弹多打两成半，让"指过去"这件事有明确回报。
            _hit(m, b.manual ? (b.power * 1.2).round() : b.power);
            if (b.manual) _shake = max(_shake, 0.14);
            _bullets.remove(b);
            break;
          }
        }
      }

      // 刺环：贴身持续伤害。
      if (_thornUntil > _clock) {
        _thornTick -= dt;
        if (_thornTick <= 0) {
          _thornTick = 0.4;
          final int dmg = skillPower(
            WgSkillId.thornRing,
            _levelOf(WgSkillId.thornRing),
            _profile,
          ).damage;
          for (final _Mob m in List<_Mob>.from(_mobs)) {
            if (m.dead) continue;
            if ((m.x - 0.5).abs() < 0.2 && m.progress > 0.62) {
              _hit(m, dmg);
            }
          }
        }
      }

      _floats.removeWhere((_FloatText f) => (f.life -= dt * .85) <= 0);

      final _Mob? boss = _boss;
      if (boss != null) {
        final List<WordGuardCard>? round = _challenge.beginRound(
          hp: boss.hp,
          maxHp: boss.maxHp,
          deck: _deck,
          nextWord: _deckIndex,
        );
        if (round != null) {
          if (_challenge.phase == 1) {
            _audio.play(WgSfx.boss);
            _shake = 1;
          }
          unawaited(_runBossSegment(round, phase: _challenge.phase));
        }
      }

      if (!_showDeath &&
          _spawned >= _waveSize &&
          _mobs.isEmpty &&
          _waveGap <= 0) {
        if (_barrier <= 0) {
          unawaited(_finish(cleared: false));
          return;
        }
        if (!widget.endless && _wave >= _maxWaves) {
          // Let the impact land even if the boss death sheet is offline.
          if (_burst != null || _impacts.any((hit) => hit.strong)) return;
          unawaited(_finish(cleared: true));
        } else {
          if (widget.endless && _isBossWave) {
            _barrier = min(_barrierMax, _barrier + 12);
          }
          _wave++;
          _startWave();
          _addFloat(
            x: 0.5,
            y: 0.4,
            text: '第 $_wave 波',
            color: BrandPalette.gold,
            big: true,
          );
          // 波间强制抽考：技能槽没满就先答一道，答对才有大招可用。
          // 放在开波前，答完再接下一波，不会打断正在打的仗。
          if (_skills.length < _skillSlots) {
            unawaited(_openQuiz(auto: true));
          }
        }
      }
      if (_barrier <= 0 && !_finishing) {
        unawaited(_finish(cleared: false));
      }
    });
  }

  int _levelOf(WgSkillId id) {
    for (final WgSkillSlot s in _skills) {
      if (s.id == id) return s.level;
    }
    return 1;
  }

  /// 宠物固定站位（归一化坐标），子弹从这里射出。
  static const Offset _petAnchor = Offset(0.5, 0.82);

  /// 手动瞄准的强度：按着是 1，松手后按剩余时间线性衰减到 0。
  double _aimHold() {
    if (_aimPointer != null) return 1;
    final double left = _aimHoldUntil - _clock;
    if (left <= 0) return 0;
    return (left / _aimGrace).clamp(0.0, 1.0);
  }

  /// 手动瞄准时手指指向的方向（归一化）。
  Offset? _fingerDir() {
    final Offset? aim = _aimNorm;
    if (aim == null) return null;
    final Offset v = aim - _petAnchor;
    if (v.distance < 0.05) return null;
    return v / v.distance;
  }

  /// 漏怪扣屏障：前五关更轻（6 / 20），之后 8 / 28，再乘档位倍率。

  /// 当前瞄准目标：手机掰着炮口时取准星方向最近的那只，否则取离屏障最近的。
  /// 用于单词标签置顶与高亮，让玩家一眼看清自己在打哪个词。
  _Mob? _focusMob() {
    if (_mobs.isEmpty) return null;
    final double hold = _aimHold();
    if (hold > 0.02) {
      final Offset dir =
          _fingerDir() ?? Offset(cos(_turretAngle), sin(_turretAngle));
      _Mob? aimed;
      double bestScore = -1;
      for (final _Mob m in _mobs) {
        if (m.dead) continue;
        final Offset v = Offset(m.x, _targetY(m)) - _petAnchor;
        if (v.distance < 0.001) continue;
        final double cosA = (v.dx * dir.dx + v.dy * dir.dy) / v.distance;
        if (cosA < 0.94) continue;
        final double score = cosA + m.progress * 0.25;
        if (score > bestScore) {
          bestScore = score;
          aimed = m;
        }
      }
      if (aimed != null) return aimed;
    }
    _Mob? best;
    for (final _Mob m in _mobs) {
      if (m.dead) continue;
      if (best == null || m.progress > best.progress) best = m;
    }
    return best;
  }

  /// 自动瞄准：最靠近屏障的那只怪。没有怪时朝正前方。
  Offset? _autoDir([Offset origin = _petAnchor]) {
    if (_mobs.isEmpty) return null;
    _Mob? best;
    for (final _Mob m in _mobs) {
      if (m.dead) continue;
      if (best == null || m.progress > best.progress) best = m;
    }
    if (best == null) return null;
    final Offset v = Offset(best.x, _targetY(best)) - origin;
    if (v.distance < 0.02) return null;
    return v / v.distance;
  }

  /// 炮口转向：手指拨得很快，自动跟随很慢——这就是「要经常拨」的地方。
  void _updateTurret(double dt) {
    final double hold = _aimHold();
    Offset? target = hold > 0.02 ? _fingerDir() : null;
    target ??= _autoDir();
    if (target == null) return;
    final double want = atan2(target.dy, target.dx);
    final double rate = hold > 0.02 ? 14.0 : 1.2;
    double delta = want - _turretAngle;
    while (delta > pi) {
      delta -= 2 * pi;
    }
    while (delta < -pi) {
      delta += 2 * pi;
    }
    final double step = rate * dt;
    _turretAngle += delta.clamp(-step, step);
  }

  int _volley = 0;
  static const _positions = [
    Offset(.30, .855),
    Offset(.70, .855),
    Offset(.12, .81),
    Offset(.88, .81),
  ];
  static const _clones = [Offset(.21, .71), Offset(.79, .71)];
  double _cloneUntil = 0;
  void _assistShot(Offset from, int power) {
    final aim = _autoDir(from);
    if (aim == null) return;
    _bullets.add(
      _Bullet(
        x: from.dx,
        y: from.dy,
        vx: aim.dx,
        vy: aim.dy,
        power: power,
        speed: 1.5,
      ),
    );
  }

  void _fire() {
    if (_mobs.isEmpty) return;
    final double hold = _aimHold();
    final Offset dir = Offset(cos(_turretAngle), sin(_turretAngle));
    // 手动瞄准将基础火力从 50% 提至 100%。
    final bool manual = hold > 0.5;
    final double mul = _atkBuffUntil > _clock ? _atkBuffMul : 1.0;
    final int base = max(4, (_profile.atk * 0.45 * mul).round());
    final int power = max(3, (base * (0.5 + 0.5 * hold)).round());
    if (_clock >= _nextPetAttack) _react(WgPetAction.attack);
    _bullets.add(
      _Bullet(
        x: _petAnchor.dx,
        y: _petAnchor.dy,
        vx: dir.dx,
        vy: dir.dy,
        power: power,
        // 掰着炮口时弹速更快，更跟手。
        speed: 1.35 + 0.65 * hold,
        manual: manual,
      ),
    );
    if (_wings.isNotEmpty && ++_volley % 4 == 0) {
      _assistSeq++;
      for (int i = 0; i < _wings.length; i++) {
        _assistShot(_positions[i], max(2, (base * .42).round()));
      }
      if (_wings.contains(null) && _volley % 12 == 0) {
        _cloneUntil = _clock + 1.25;
        _banner = '孙猴子 · 金影分身';
        _bannerSeq++;
        if (!_quietFx) _shake = max(_shake, .38);
      }
    }
    if (_clock < _cloneUntil) {
      for (final pos in _clones) {
        _assistShot(pos, max(2, (base * .48).round()));
      }
    }
    _audio.play(WgSfx.shot);
  }

  void _updateAim(Offset local, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    // 左下角背包按钮不当作瞄准，避免点背包时顺手放一炮。
    if (local.dx < 150 && local.dy > size.height - 70) return;
    final Offset next = Offset(
      (local.dx / size.width).clamp(0.0, 1.0),
      (local.dy / size.height).clamp(0.0, 1.0),
    );
    if (_aimNorm != null && (_aimNorm! - next).distance < 0.003) {
      // 手指只是轻微挪动，也要把瞄准续上。
      _aimHoldUntil = _clock + _aimGrace;
      return;
    }
    _aimNorm = next;
    _aimHoldUntil = _clock + _aimGrace;
  }

  void _onAimDown(PointerDownEvent e, Size size) {
    if (_aimPointer != null) return;
    // 词门在场上时，点门就是选门：上半屏按左右各判一侧，不必等子弹打中。
    final _WordGate? gate = _gate;
    if (gate != null && !gate.resolved && size.width > 0 && size.height > 0) {
      final double nx = e.localPosition.dx / size.width;
      final double ny = e.localPosition.dy / size.height;
      if (ny > 0.05 && ny < 0.46) {
        setState(() => _resolveGate(gate, left: nx < 0.5));
        return;
      }
    }
    _aimPointer = e.pointer;
    setState(() => _updateAim(e.localPosition, size));
  }

  void _onAimMove(PointerMoveEvent e, Size size) {
    if (e.pointer != _aimPointer) return;
    _updateAim(e.localPosition, size);
  }

  void _onAimUp(PointerEvent e) {
    if (e.pointer != _aimPointer) return;
    _aimPointer = null;
    // 松手不清方向：炮口停在这儿继续打，[_aimGrace] 秒后慢慢回正。
    _aimHoldUntil = _clock + _aimGrace;
  }

  void _hit(_Mob m, int damage, {bool ability = false}) {
    if (m.dead) return;
    int taken = damage;
    if (m.kind == _MobKind.shield && m.hp > m.maxHp * 0.5) {
      taken = (taken * 0.55).ceil();
    }
    if (m.kind == _MobKind.flyer && !ability) {
      taken = (taken * 0.6).ceil();
    }
    m.hp = m.boss ? _challenge.remainingHp(m.hp, m.maxHp, taken) : m.hp - taken;
    m.lastHit = _fxTime.value;
    m.skillHit = ability;
    if (!_quietFx) {
      if (_impacts.length >= 10) _impacts.removeAt(0);
      _impacts.add(
        _Impact(
          m.x,
          m.progress,
          m.lastHit,
          boss: m.boss,
          strong: m.dead || ability,
        ),
      );
    }
    if (!m.dead) _audio.play(WgSfx.hit);
    // Keep the wordplate readable during repeated hits.
    if (m.dead || _clock - m.lastWord >= .85) {
      m.lastWord = _clock;
      _addFloat(
        x: m.x,
        y: _targetY(m).clamp(.16, .9),
        text: m.card.lemma,
        color: ability || m.dead ? BrandPalette.gold : Colors.white,
        small: !ability,
      );
    }
    if (m.dead) _kill(m);
  }

  String get _bossId => 'boss${widget.stage.zoneId}';
  double _deathStart = -100;
  static const double _deathDuration = 1.45;
  bool get _showDeath => !_quietFx && _clock - _deathStart < _deathDuration;

  Widget? _challengePortrait(int phase) {
    if (_quietFx) return null;
    final ui.Image? entry = phase == 1 ? _sheets['${_bossId}_enter'] : null;
    final ui.Image? charge = _sheets['${_bossId}_charge'];
    if (entry == null && charge == null) return null;
    final bool both = entry != null && charge != null;
    return TweenAnimationBuilder<double>(
      duration: Duration(milliseconds: both ? 2950 : 1650),
      tween: Tween<double>(begin: 0, end: 1),
      builder: (BuildContext context, double t, Widget? child) {
        final bool intro = entry != null && (charge == null || t < .43);
        final double progress = both ? (intro ? t / .43 : (t - .43) / .57) : t;
        return CustomPaint(
          size: const Size.square(68),
          painter: ForestActionFrame(
            intro ? entry : charge!,
            (progress * 25).floor(),
          ),
        );
      },
    );
  }

  void _kill(_Mob m) {
    if (m.boss && !_quietFx && _sheets.containsKey('${_bossId}_death')) {
      _deathStart = _clock;
    }
    _mobs.remove(m);
    if (m.kind == _MobKind.split && _mobs.length + 2 <= _maxAlive + 4) {
      final hp = max(1, m.maxHp ~/ 5);
      for (final dx in [-.09, .09]) {
        _mobs.add(
          _Mob(
            id: '${m.id}_$dx',
            card: m.card,
            fragment: true,
            hp: hp,
            maxHp: hp,
            speed: m.speed * 1.12,
            x: (m.x + dx).clamp(.08, .92),
            progress: max(0, m.progress - .1),
          ),
        );
      }
    }
    _kills++;
    _audio.play(WgSfx.kill);
    _chain = _clock - _lastKill <= 1.6 ? _chain + 1 : 1;
    _lastKill = _clock;
    if (_chain == 3 || _chain % 5 == 0) {
      _addFloat(
        x: .5,
        y: .28,
        text: '连击 ×$_chain',
        color: BrandPalette.gold,
        big: true,
      );
    }
    if (!_quietFx && _clock - _lastHaptic > .16) {
      _lastHaptic = _clock;
      unawaited(_audio.haptic(heavy: m.boss || _chain == 3));
    }
    _pulses.add(
      _Pulse(
        x: m.x,
        y: _targetY(m),
        color: BrandPalette.candy,
        radius: m.boss ? 0.3 : 0.1,
      ),
    );
    if (m.marked) _collectWord(m);
    _lootCandy = max(_lootCandy, _kills ~/ 4);
    _lootShards = max(_lootShards, _kills ~/ 12);
    if (m.boss) _shake = max(_shake, 1);
  }

  /// 标记怪被打死：英文与中文一起飘出，并朗读一遍。
  void _collectWord(_Mob m) {
    final WordGuardCard card = m.card;
    final String word = card.lemma.trim();
    if (word.isEmpty) return;
    _bannerSeq++;
    _banner = '${card.lemma}   ${_shortGloss(card.gloss)}';
    unawaited(
      ref
          .read(wordGuardCollectiblesProvider.notifier)
          .collectWordCard(card.lemma, card.gloss),
    );
    if (_spokenWords.add(word.toLowerCase())) {
      _speakQueue.add(WgWordCard(lemma: card.lemma, gloss: card.gloss));
      _speakTimer?.cancel();
      _speakTimer = Timer(const Duration(milliseconds: 360), _flushSpeak);
    }
  }

  void _cancelSpeech() {
    _speakTimer?.cancel();
    _speakQueue.clear();
    unawaited(_speech.cancel());
  }

  void _flushSpeak() {
    for (final WgWordCard c in _speakQueue) {
      unawaited(_speech.reward(c.lemma, _shortGloss(c.gloss)));
    }
    _speakQueue.clear();
  }

  void _addFloat({
    required double x,
    required double y,
    required String text,
    required Color color,
    bool big = false,
    bool small = false,
  }) {
    _floats.add(
      _FloatText(x: x, y: y, text: text, color: color, big: big, small: small),
    );
    if (_floats.length > 18) _floats.removeAt(0);
  }

  // ------------------------------------------------------------ 答题与选技能

  Future<void> _openQuiz({bool auto = false}) async {
    if (_quizBusy || !mounted || _finishing) return;
    if (!auto && _manualCd > 0) return;
    _quizBusy = true;
    _cancelSpeech();
    final WordGuardCard card = _deck[_deckIndex % _deck.length];
    _deckIndex++;
    // 看中文选英文：题干给中文释义，选项必须是英文单词本身。
    final String right = card.lemma;
    final Set<String> seen = <String>{right};
    final List<String> wrongs = <String>[
      for (final WordGuardCard c in _deck)
        if (c.lemma != card.lemma &&
            c.lemma.trim().isNotEmpty &&
            seen.add(c.lemma))
          c.lemma,
    ]..shuffle(_rng);
    final BossQuizOutcome outcome = await showBossQuizSegment(
      context,
      questions: <BossQuizQuestion>[
        BossQuizQuestion(
          lemma: card.lemma,
          gloss: card.gloss,
          options: <String>[right, ...wrongs.take(3)]..shuffle(_rng),
          correct: right,
          listen: auto && _wave.isEven,
        ),
      ],
      onPlay: (String lemma) async {
        try {
          await _speech.quiz(lemma);
        } catch (_) {
          if (mounted)
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(const SnackBar(content: Text("暂时无法播放，请切换到释义")));
        }
      },
      title: auto ? '路上遇到考官' : '主动抽考',
    );
    _cancelSpeech();
    if (!mounted) {
      _quizBusy = false;
      return;
    }
    if (outcome.asked == 0) {
      _skipped++;
      _quizBusy = false;
      return;
    }
    _asked += outcome.asked;
    _correct += outcome.correct;
    final bool ok = outcome.asked > 0 && outcome.correct >= outcome.asked;
    if (!auto) _manualCd = _quizManualCd;

    if (ok) {
      _quizRun++;
      final milestone = _quizRun % 3 == 0;
      _audio.play(milestone ? WgSfx.streak : WgSfx.correct);
      if (!_quietFx) unawaited(_audio.haptic(heavy: milestone));
      setState(() {
        _flash = 0.8;
        _barrier = (_barrier + 2).clamp(0, _barrierMax);
        final bool fire = _hasPet(WordGuardPetId.ember);
        final int dmg = max(8, (_profile.atk * 1.4).round());
        if (fire) {
          _assistSeq++;
          _pulses.add(
            _Pulse(x: .5, y: .57, color: const Color(0xFFFF863D), radius: .28),
          );
        }
        for (final _Mob m in List<_Mob>.from(_mobs)) {
          _hit(m, fire ? (dmg * 1.35).round() : dmg, ability: true);
        }
      });
      // 答对 → 三选一技能卡。
      final List<WgSkillChoice> choices = rollSkillChoices(
        owned: _skills,
        rng: _rng,
        maxSlots: _skillSlots,
      );
      if (!mounted) {
        _quizBusy = false;
        return;
      }
      final WgSkillChoice? picked = await _showSkillPicker(choices);
      if (picked != null && mounted) {
        setState(() => _applyChoice(picked));
      }
    } else {
      final spared = _spare();
      _quizRun = 0;
      _audio.play(WgSfx.wrong);
      setState(() {
        _wrong.add(card);
        if (!spared) _barrier = (_barrier - 8).clamp(0, _barrierMax);
        _shake = 0.7;
      });
      _addFloat(
        x: 0.5,
        y: 0.5,
        text: spared ? '再试一次' : '已记入错题 · 再练一次',
        color: WgPalette.danger,
        big: true,
      );
    }
    _quizBusy = false;
  }

  void _applyChoice(WgSkillChoice choice) {
    unawaited(_prepareSheet(choice.id.name));
    for (final WgSkillSlot s in _skills) {
      if (s.id == choice.id) {
        s.level = min(3, max(s.level + 1, choice.level));
        // 升级后立刻回一半冷却，避免升级卡只变成数字。
        s.readyAt = min(s.readyAt, _clock + s.def.cooldown * 0.5);
        return;
      }
    }
    if (_skills.length < _skillSlots) {
      final WgSkillSlot slot = WgSkillSlot(id: choice.id, level: choice.level);
      slot.readyAt = _clock + 1.2;
      _skills.add(slot);
    }
  }

  Future<WgSkillChoice?> _showSkillPicker(List<WgSkillChoice> choices) async {
    return showModalBottomSheet<WgSkillChoice>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (BuildContext ctx) {
        return _SkillPickerSheet(
          run: _quizRun,
          choices: choices,
          profile: _profile,
          owned: _skills,
        );
      },
    );
  }

  /// 一段首领题 = 两道选择 + 一道口语跟读；每段独立结算伤害。
  Future<void> _runBossSegment(
    List<WordGuardCard> round, {
    required int phase,
  }) async {
    if (_quizBusy || !mounted) return;
    _quizBusy = true;
    _cancelSpeech();
    final List<BossQuizQuestion> questions = <BossQuizQuestion>[];
    for (int i = 0; i < 2; i++) {
      final WordGuardCard card = round[i];
      // 同上：中文题干 → 英文选项。
      final String right = card.lemma;
      final Set<String> seen = <String>{right};
      final List<String> wrongs = <String>[
        for (final WordGuardCard c in _deck)
          if (c.lemma != card.lemma &&
              c.lemma.trim().isNotEmpty &&
              seen.add(c.lemma))
            c.lemma,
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
    final WordGuardCard speakCard = round.last;
    double earned = 0;
    int asked = 0;
    final BossQuizOutcome outcome = await showBossQuizSegment(
      context,
      questions: questions,
      portrait: _challengePortrait(phase),
      onPlay: (String lemma) async {
        try {
          await _speech.quiz(lemma);
        } catch (_) {
          if (mounted)
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(const SnackBar(content: Text("暂时无法播放，请切换到释义")));
        }
      },
      title: '${widget.stage.bossName} · 第 $phase 轮',
    );
    _cancelSpeech();
    _skipped += questions.length - outcome.asked;
    _wrong.addAll(_deck.where((c) => outcome.leaks.contains(c.lemma)));
    asked += outcome.asked;
    earned += outcome.correct;
    if (!mounted) {
      _quizBusy = false;
      return;
    }
    // 配乐会灌进麦克风，单词经常被判成没听清。开口前停掉，关面板后再开。
    await _audio.stopMusic();
    BossSpeakState? speak;
    try {
      speak = await BossSpeakSheet.show(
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
    } finally {
      if (mounted && !_finishing) unawaited(_audio.startMusic());
    }
    final BossGrade? grade = speak?.grade;
    if (grade == null || speak!.skipped || grade.kind == BossAnswerKind.empty) {
      _skipped++;
    } else {
      asked++;
      if (grade.isClean) {
        earned += 1;
      } else if (grade.needsReadback) {
        earned += 0.7;
      } else if (grade.meaningOk) {
        earned += 0.4;
      } else {
        _wrong.add(speakCard);
      }
    }
    if (!mounted) {
      _quizBusy = false;
      return;
    }
    _asked += asked;
    _correct +=
        outcome.correct +
        (grade != null &&
                grade.isClean &&
                grade.kind != BossAnswerKind.empty &&
                !speak!.skipped
            ? 1
            : 0);

    final _Mob? boss = _boss;
    if (boss != null) {
      final damage = ForestBossChallenge.quizFraction(earned);
      setState(() {
        _burstLight(BrandPalette.gold);
        _audio.play(WgSfx.skill);
        _react(WgPetAction.attack);
        _pulses.add(
          _Pulse(
            skill: WgSkillId.wordBurst,
            x: boss.x,
            y: _targetY(boss),
            color: BrandPalette.gold,
            radius: .36,
          ),
        );
        _hit(boss, max(1, (boss.maxHp * damage).round()), ability: true);
      });
    }
    _quizBusy = false;
  }

  // ------------------------------------------------------------ 技能释放

  void _cast(WgSkillSlot slot) {
    if (!slot.ready(_clock) || _finishing || _quizBusy) return;
    _react(
      slot.id == WgSkillId.healPulse ? WgPetAction.cheer : WgPetAction.attack,
    );
    unawaited(_prepareSheet(slot.id.name));
    final WgSkillPower p = skillPower(slot.id, slot.level, _profile);
    slot.readyAt = _clock + slot.def.cooldown;
    _audio.play(WgSfx.skill);
    if (!_quietFx) unawaited(_audio.haptic(heavy: true));
    setState(() {
      _flash = max(_flash, 0.55);
      _shake = max(_shake, 0.6);
      _flashColor = slot.def.color;
      final active = ForestCombo.values
          .where((c) => _paired(c) && c.triggers(slot.id))
          .toList();
      if (active.isNotEmpty) {
        _bannerSeq++;
        _banner = active.map((c) => c.title).join(' · ');
        _assistSeq++;
      }
      if (slot.id == WgSkillId.rapidFire ||
          slot.id == WgSkillId.guardShield ||
          slot.id == WgSkillId.chainBolt) {
        _pulses.add(
          _Pulse(
            skill: slot.id,
            x: .5,
            y: .82,
            color: slot.def.color,
            radius: .19,
          ),
        );
      }
      switch (slot.id) {
        case WgSkillId.frostNova:
          for (final _Mob m in List<_Mob>.from(_mobs)) {
            m.slowUntil = _clock + p.duration;
            _hit(m, p.damage, ability: true);
          }
          _pulses.add(
            _Pulse(
              skill: slot.id,
              x: 0.5,
              y: 0.5,
              color: const Color(0xFF6FC3F7),
              radius: 0.78,
            ),
          );
        case WgSkillId.chainBolt:
          final List<_Mob> alive = List<_Mob>.from(_mobs)
            ..sort((_Mob a, _Mob b) => b.progress.compareTo(a.progress));
          int jumped = 0;
          double fx = 0.5;
          double fy = 0.8;
          for (final _Mob m in alive) {
            if (jumped >= p.targets + (_paired(ForestCombo.iceBolt) ? 2 : 0))
              break;
            if (_paired(ForestCombo.iceBolt))
              m.slowUntil = max(m.slowUntil, _clock + 2);
            _pulses.add(
              _Pulse(
                skill: slot.id,
                x: m.x,
                y: _targetY(m),
                color: const Color(0xFFB49BFF),
                radius: .15,
              ),
            );
            _beams.add(
              _Beam(
                x1: fx,
                y1: fy,
                x2: m.x,
                y2: _targetY(m),
                color: const Color(0xFF8654FF),
                chain: true,
              ),
            );
            fx = m.x;
            fy = _targetY(m);
            _hit(m, p.damage, ability: true);
            jumped++;
          }
        case WgSkillId.meteor:
          if (_paired(ForestCombo.shower))
            _rapidUntil = max(_rapidUntil, _clock + 3);
          // 找怪物最多的一格落下，不砸空地。
          double bestX = 0.5;
          int best = -1;
          for (int i = 0; i < 6; i++) {
            final double cx = 0.12 + i * 0.15;
            int cnt = 0;
            for (final _Mob m in _mobs) {
              if ((m.x - cx).abs() < 0.13) cnt++;
            }
            if (cnt > best) {
              best = cnt;
              bestX = cx;
            }
          }
          double bestY = 0;
          if (_mobs.isNotEmpty) {
            for (final _Mob m in _mobs) {
              if ((m.x - bestX).abs() < .22 && _targetY(m) > bestY)
                bestY = _targetY(m);
            }
          }
          for (final _Mob m in List<_Mob>.from(_mobs)) {
            if ((m.x - bestX).abs() < 0.22)
              _hit(
                m,
                p.damage *
                    (_paired(ForestCombo.shatter) &&
                            max(m.slowUntil, _chillUntil) > _clock
                        ? 2
                        : 1),
                ability: true,
              );
          }
          _pulses.add(
            _Pulse(
              skill: slot.id,
              x: bestX,
              y: bestY > 0 ? bestY : .4,
              color: const Color(0xFFFF8A5B),
              radius: 0.34,
            ),
          );
        case WgSkillId.healPulse:
          if (_paired(ForestCombo.life))
            _shieldUntil = max(_shieldUntil, _clock + 3);
          _barrier = (_barrier + p.heal).clamp(0, _barrierMax);
          _pulses.add(
            _Pulse(
              skill: slot.id,
              x: 0.5,
              y: 0.8,
              color: const Color(0xFF7ED99A),
              radius: 0.25,
            ),
          );
        case WgSkillId.guardShield:
          if (_paired(ForestCombo.thorns))
            _thornUntil = max(_thornUntil, _clock + p.duration);
          _shieldUntil = _clock + p.duration;
        case WgSkillId.rapidFire:
          _rapidUntil = _clock + p.duration;
        case WgSkillId.wordBurst:
          _burstLight(slot.def.color);
          if (_paired(ForestCombo.letters)) {
            _skills.firstWhere((s) => s.id == WgSkillId.chainBolt).readyAt =
                _clock;
          }
          final enhanced = _paired(ForestCombo.flood) && _rapidUntil > _clock;
          for (final _Mob m in List<_Mob>.from(_mobs)) {
            _hit(
              m,
              enhanced ? (p.damage * 1.5).round() : p.damage,
              ability: true,
            );
          }
          _pulses.add(
            _Pulse(
              skill: slot.id,
              x: 0.5,
              y: 0.5,
              color: BrandPalette.candy,
              radius: 0.9,
            ),
          );
        case WgSkillId.thornRing:
          _thornUntil = _clock + p.duration;
          _pulses.add(
            _Pulse(
              skill: slot.id,
              x: 0.5,
              y: 0.78,
              color: const Color(0xFFE86FA6),
              radius: 0.3,
            ),
          );
      }
    });
  }

  Future<void> _finish({required bool cleared}) async {
    if (_finishing) return;
    _finishing = true;
    _cancelSpeech();
    _ticker?.stop();
    await _audio.stopMusic();
    final misses = forestMisses(_wrong);
    final saved = await _queueMisses(misses);
    if (!mounted) return;
    if (_account != ref.read(studyAccountProvider)) {
      Navigator.of(context).maybePop();
      return;
    }
    final int stars = WgStarRules.starsFor(
      cleared: cleared,
      barrierHp: _barrier,
      barrierMax: _barrierMax,
      leaks: _leaks,
      asked: _asked,
      correct: _correct,
    );
    final WordGuardCollectiblesNotifier notifier = ref.read(
      wordGuardCollectiblesProvider.notifier,
    );
    String hint = '';
    if (widget.endless) {
      hint = await notifier.recordEndless(_wave - 1);
    } else if (cleared) {
      final WordGuardEarnResult loot = await notifier.grantRewards(
        candy: _lootCandy,
        shards: _lootShards,
      );
      final WordGuardEarnResult first = await notifier.markStageCleared(
        stageId: widget.tier.starKeyFor(widget.stage.key),
        candy: widget.stage.firstClearCandy,
        shards: widget.stage.isZoneFinal ? 2 : 1,
        boxes: widget.stage.firstClearBoxes,
        stars: stars,
      );
      hint = <String>[
        if (loot.candyDelta > 0) '糖果 +${loot.candyDelta}',
        if (loot.shardDelta > 0) '碎片 +${loot.shardDelta}',
        if (first.message.isNotEmpty) first.message,
      ].join(' · ');
    }
    if (!mounted) return;
    if (cleared) _audio.play(WgSfx.victory);
    await Navigator.of(context).pushReplacement<void, void>(
      MaterialPageRoute<void>(
        builder: (_) => WordGuardResultScreen(
          stage: widget.stage,
          tier: widget.tier,
          endlessSummary: widget.endless ? hint : null,
          result: WordGuardResult(
            total: _asked,
            queued: saved,
            stars: stars,
            skipped: _skipped,
            correctCount: _correct,
            wrongWords: misses,
            barrierHp: _barrier,
            barrierMax: _barrierMax,
            cleared: cleared,
            leaks: _leaks,
            bookTitle: widget.bookTitle,
          ),
          earnHint: hint,
        ),
      ),
    );
  }

  // ------------------------------------------------------------ 画面

  @override
  Widget build(BuildContext context) {
    final WordGuardCollectiblesState state = ref.watch(
      wordGuardCollectiblesProvider,
    );
    final _Mob? boss = _boss;
    final _Mob? focus = _focusMob();
    return Scaffold(
      backgroundColor: WgPalette.night,
      body: InkRedIntro(
        child: WgBackdrop(
          asset: WgLaneArt.ofZone(widget.stage.zoneId),
          scrim: 0.26,
          child: _battleLayers(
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
                        maxWaves: widget.endless ? 0 : _maxWaves,
                        candy: state.candy + _lootCandy,
                        onQuit: () => widget.endless && _wave > 1
                            ? unawaited(_finish(cleared: false))
                            : unawaited(Navigator.of(context).maybePop()),
                      ),
                      if (boss != null)
                        _BossBar(boss: boss, name: widget.stage.bossName),
                      Expanded(
                        child: LayoutBuilder(
                          builder: (BuildContext context, BoxConstraints c) {
                            _laneHeight = c.maxHeight;
                            return Listener(
                              behavior: HitTestBehavior.translucent,
                              onPointerDown: (PointerDownEvent e) =>
                                  _onAimDown(e, c.biggest),
                              onPointerMove: (PointerMoveEvent e) =>
                                  _onAimMove(e, c.biggest),
                              onPointerUp: _onAimUp,
                              onPointerCancel: _onAimUp,
                              child: ClipRect(
                                child: Stack(
                                  clipBehavior: Clip.none,
                                  children: <Widget>[
                                    Transform.translate(
                                      offset: !_quietFx && _shake > 0
                                          ? Offset(
                                              sin(_clock * 92) * 7 * _shake,
                                              cos(_clock * 71) * 5 * _shake,
                                            )
                                          : Offset.zero,
                                      child: Stack(
                                        clipBehavior: Clip.none,
                                        children: <Widget>[
                                          Positioned.fill(
                                            child: IgnorePointer(
                                              child: RepaintBoundary(
                                                child: CustomPaint(
                                                  painter: _effects,
                                                ),
                                              ),
                                            ),
                                          ),
                                          Positioned.fill(
                                            child: IgnorePointer(
                                              child: RepaintBoundary(
                                                child: Flow(
                                                  delegate: _MobMotion(this),
                                                  children: <Widget>[
                                                    for (final _Mob m
                                                        in _mobs) ...<Widget>[
                                                      m.sprite ??= _sprite(m),
                                                      _plate(
                                                        m,
                                                        focused: identical(
                                                          m,
                                                          focus,
                                                        ),
                                                      ),
                                                    ],
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ),
                                          _petView(c.biggest),
                                          if (_showDeath)
                                            Positioned.fill(
                                              child: IgnorePointer(
                                                child: Align(
                                                  alignment: const Alignment(
                                                    0,
                                                    -.24,
                                                  ),
                                                  child: Opacity(
                                                    opacity:
                                                        ((_deathDuration -
                                                                    (_clock -
                                                                        _deathStart)) /
                                                                .32)
                                                            .clamp(0.0, 1.0),
                                                    child: CustomPaint(
                                                      size: Size.square(
                                                        min(
                                                          184.0,
                                                          c.maxWidth * .55,
                                                        ),
                                                      ),
                                                      painter: ForestActionFrame(
                                                        _sheets['${_bossId}_death']!,
                                                        ((_clock - _deathStart) *
                                                                25 /
                                                                _deathDuration)
                                                            .floor(),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          for (
                                            int i = 0;
                                            i < _wings.length;
                                            i++
                                          )
                                            _wingView(
                                              c.biggest,
                                              _positions[i],
                                              _wings[i],
                                            ),
                                          if (_clock < _cloneUntil)
                                            for (final pos in _clones)
                                              _wingView(
                                                c.biggest,
                                                pos,
                                                null,
                                                clone: true,
                                              ),
                                          if (_atkBuffUntil > _clock)
                                            _buffBadgeView(c.biggest),
                                          if (_impacts.isNotEmpty ||
                                              _floats.isNotEmpty)
                                            Positioned.fill(
                                              child: IgnorePointer(
                                                child: RepaintBoundary(
                                                  child: CustomPaint(
                                                    painter: _sparks,
                                                    child: Flow(
                                                      delegate: _WordMotion(
                                                        this,
                                                      ),
                                                      children: <Widget>[
                                                        for (final _FloatText f
                                                            in _floats)
                                                          f.label ??=
                                                              _floatView(f),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          if (_gate != null)
                                            _gateView(c.biggest),
                                          if (_aimNorm != null)
                                            _aimView(c.biggest),
                                        ],
                                      ),
                                    ),
                                    if (_flash > 0 && !_quietFx)
                                      Positioned.fill(
                                        child: IgnorePointer(
                                          child: DecoratedBox(
                                            decoration: BoxDecoration(
                                              border: Border.all(
                                                width: 2,
                                                color: _flashColor.withValues(
                                                  alpha: .7 * _flash,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    if (_banner.isNotEmpty)
                                      Positioned(
                                        left: 10,
                                        right: 10,
                                        top: 4,
                                        child: IgnorePointer(
                                          child: _KillBanner(
                                            key: ValueKey<int>(_bannerSeq),
                                            text: _banner,
                                          ),
                                        ),
                                      ),
                                    Positioned(
                                      left: 8,
                                      bottom: 8,
                                      child: _MiniBagChip(
                                        count: state.wordCards.length,
                                        onTap: () =>
                                            showWordGuardBagSheet(context),
                                      ),
                                    ),
                                    if (_clock > 0.6 && _clock < 11)
                                      Positioned(
                                        left: 0,
                                        right: 0,
                                        bottom: 12,
                                        child: IgnorePointer(
                                          child: Center(
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 12,
                                                    vertical: 6,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: const Color(0xCC000000),
                                                borderRadius:
                                                    BorderRadius.circular(999),
                                              ),
                                              child: const Text(
                                                '炮台自己打，拖一下屏幕把炮口掰到该打的方向',
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w700,
                                                  color: Colors.white,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      _BottomBar(
                        skills: _skills,
                        slots: _skillSlots,
                        clock: _clock,
                        barrier: _barrier / _barrierMax,
                        manualCd: _manualCd,
                        manualMax: _quizManualCd,
                        onCast: _cast,
                        onQuiz: () => _openQuiz(auto: false),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  Widget _wingView(
    Size lane,
    Offset slot,
    WordGuardPetId? id, {
    bool clone = false,
  }) {
    final side = min(clone ? 34.0 : 46.0, lane.width * .145);
    return Positioned(
      left: lane.width * slot.dx - side / 2,
      top: lane.height * slot.dy - side / 2,
      child: IgnorePointer(
        child: id == null
            ? Opacity(
                opacity: clone ? .68 : 1,
                child: ForestMonkey(size: side, attack: _assistSeq),
              )
            : WgPetActor(
                petId: id,
                size: side,
                showDisc: false,
                animateIdle: !_quietFx,
                action: _quietFx ? WgPetAction.idle : WgPetAction.attack,
                actionSeq: _assistSeq,
              ),
      ),
    );
  }

  Widget _battleLayers({required Widget child}) => Stack(
    fit: StackFit.expand,
    children: [
      RepaintBoundary(child: CustomPaint(painter: _burst)),
      SafeArea(child: child),
      if (_burst case final burst?)
        IgnorePointer(
          child: RepaintBoundary(
            child: CustomPaint(painter: ForestFlash(burst)),
          ),
        ),
    ],
  );

  String _enemyArt(String kind) =>
      (forestEnemies[kind] ?? forestEnemies['slime']!).$2;

  String _filmId(_Mob m) => m.boss
      ? _bossId
      : m.fragment
      ? 'twins'
      : specialArt[m.kind.name] ?? m.kind.name;

  Widget _sprite(_Mob m) {
    final double side = m.boss
        ? 150
        : m.fragment
        ? 52
        : 78;
    final id = _filmId(m);
    final special = specialArt.values.contains(id);
    final String asset = special
        ? 'assets/word_guard/mob_$id.webp'
        : m.boss
        ? WordGuardAssets.bossForZone(widget.stage.zoneId)
        : _enemyArt(m.kind.name);
    // All monsters of a species share one decoded sheet and the battle clock.
    final ui.Image? sheet = _quietFx ? null : _sheets[_filmId(m)];
    return SizedBox.square(
      key: ObjectKey(m),
      dimension: side,
      child: sheet != null
          ? RepaintBoundary(
              child: CustomPaint(
                painter: special
                    ? _SpecialFrame(sheet, m, _filmFrame)
                    : ForestFramePainter(
                        sheet,
                        _filmFrame,
                        id: _filmId(m),
                        offset: (m.x * 25).floor(),
                      ),
              ),
            )
          : Image.asset(asset, fit: BoxFit.contain),
    );
  }

  Widget _plate(_Mob m, {bool focused = false}) {
    if (m.plateHp == m.hp && m.plateFocus == focused && m.plate != null) {
      return m.plate!;
    }
    m.plateHp = m.hp;
    m.plateFocus = focused;
    const double side = 78;
    final bool low = m.hp / m.maxHp < .4;
    final bool lit = m.marked || focused;
    return m.plate = Column(
      key: ValueKey<_Mob>(m),
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 156),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: lit ? const Color(0xFFFFF3C4) : const Color(0xFAFFFFFF),
              borderRadius: BorderRadius.circular(7),
              border: focused
                  ? Border.all(color: BrandPalette.gold, width: 2.2)
                  : m.marked
                  ? Border.all(color: BrandPalette.gold, width: 1.6)
                  : null,
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: focused
                      ? const Color(0xAA000000)
                      : const Color(0x66000000),
                  blurRadius: focused ? 9 : 5,
                ),
              ],
            ),
            child: Text(
              m.card.lemma,
              maxLines: 1,
              softWrap: false,
              style: const TextStyle(
                fontSize: 15,
                height: 1.1,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.2,
                color: WgPalette.ink,
              ),
            ),
          ),
        ),
        if (!m.boss) ...<Widget>[
          const SizedBox(height: 1),
          SizedBox(
            width: side * 0.86,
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
      ],
    );
  }

  Widget _aimView(Size size) {
    final Offset aim = _aimNorm!;
    final double x1 = _petAnchor.dx * size.width;
    final double y1 = _petAnchor.dy * size.height;
    final double x2 = aim.dx * size.width;
    final double y2 = aim.dy * size.height;
    final double dx = x2 - x1;
    final double dy = y2 - y1;
    final double len = sqrt(dx * dx + dy * dy);
    final double angle = atan2(dy, dx);
    // 松手后瞄准在衰减：整组准星跟着变淡，提示该再拨一下了。
    final double k = 0.3 + 0.7 * _aimHold();
    return Positioned.fill(
      child: IgnorePointer(
        child: Stack(
          children: <Widget>[
            Positioned(
              left: x1,
              top: y1 - 1.5,
              child: Transform.rotate(
                angle: angle,
                alignment: Alignment.centerLeft,
                child: Container(
                  width: len,
                  height: 4,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(2),
                    gradient: LinearGradient(
                      colors: <Color>[
                        BrandPalette.gold.withValues(alpha: 0.05 * k),
                        BrandPalette.gold.withValues(alpha: 0.32 * k),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: x2 - 32,
              top: y2 - 32,
              child: Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: BrandPalette.gold.withValues(
                    alpha: (0.05 + 0.05 * (0.5 + 0.5 * sin(_clock * 7))) * k,
                  ),
                ),
              ),
            ),
            Positioned(
              left: x2 - 20,
              top: y2 - 1,
              child: Container(
                width: 40,
                height: 2,
                color: BrandPalette.gold.withValues(alpha: 0.65 * k),
              ),
            ),
            Positioned(
              left: x2 - 1,
              top: y2 - 20,
              child: Container(
                width: 2,
                height: 40,
                color: BrandPalette.gold.withValues(alpha: 0.65 * k),
              ),
            ),
            Positioned(
              left: x2 - 23,
              top: y2 - 23,
              child: Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: BrandPalette.gold.withValues(alpha: 0.85 * k),
                    width: 2,
                  ),
                ),
                child: Center(
                  child: Container(
                    width: 6,
                    height: 6,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: BrandPalette.gold,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------ 词门

  /// 词门题干：从释义里截出第一段中文，去掉音标、词性前缀。
  String _gatePrompt(WordGuardCard card) {
    final String raw = card.gloss;
    final int zh = raw.indexOf(RegExp(r'[\u4e00-\u9fa5]'));
    if (zh >= 0) {
      final String t = raw
          .substring(zh)
          .split(RegExp(r'[\n;；,，、]'))
          .first
          .trim();
      if (t.isNotEmpty) {
        return t.length > 12 ? '${t.substring(0, 12)}…' : t;
      }
    }
    final String fallback = _shortGloss(raw).replaceAll('/', '');
    return fallback.length > 12 ? '${fallback.substring(0, 12)}…' : fallback;
  }

  void _openGate() {
    if (_deck.isEmpty) return;
    final WordGuardCard card = _deck[_gateUsed % _deck.length];
    String other = '';
    for (int i = 1; i <= _deck.length; i++) {
      final String cand = _deck[(_gateUsed + i) % _deck.length].lemma;
      if (cand.trim().toLowerCase() != card.lemma.trim().toLowerCase()) {
        other = cand;
        break;
      }
    }
    if (other.trim().isEmpty) return;
    final bool leftIsAnswer = _rng.nextBool();
    _gate = _WordGate(
      card: card,
      leftText: leftIsAnswer ? card.lemma : other,
      rightText: leftIsAnswer ? other : card.lemma,
      leftIsAnswer: leftIsAnswer,
      expire: _clock + 12,
    );
    _gateUsed++;
    _bannerSeq++;
    _banner = '词门 · 打出对应的英文';
    _addFloat(
      x: 0.5,
      y: 0.08,
      text: '词门：打中正确的那扇',
      color: BrandPalette.gold,
      big: true,
    );
  }

  void _resolveGate(_WordGate gate, {required bool left}) {
    if (gate.resolved) return;
    gate.resolved = true;
    final bool ok = left == gate.leftIsAnswer;
    gate.ok = ok;
    _asked++;
    if (ok) {
      _correct++;
      if (_hasPet(WordGuardPetId.catNight)) {
        _rapidUntil = max(_rapidUntil, _clock + 4);
        _assistSeq++;
      }
    } else {
      _wrong.add(gate.card);
    }
    if (ok) {
      _atkBuffUntil = _clock + 10;
      _atkBuffMul = 1.25;
      _barrier = (_barrier + 6).clamp(0, _barrierMax);
      _flash = max(_flash, 0.55);
      _shake = max(_shake, 0.4);
      _pulses.add(
        _Pulse(
          x: left ? 0.25 : 0.75,
          y: 0.24,
          color: BrandPalette.gold,
          radius: 0.62,
        ),
      );
      _pulses.add(
        _Pulse(x: 0.5, y: 0.24, color: BrandPalette.gold, radius: 0.42),
      );
      _addFloat(
        x: 0.5,
        y: 0.24,
        text: '答对了！攻击 +25%',
        color: BrandPalette.gold,
        big: true,
      );
      final String word = gate.card.lemma.trim();
      if (word.isNotEmpty && _spokenWords.add(word.toLowerCase())) {
        _speakQueue.add(
          WgWordCard(lemma: gate.card.lemma, gloss: gate.card.gloss),
        );
        _speakTimer?.cancel();
        _speakTimer = Timer(const Duration(milliseconds: 360), _flushSpeak);
      }
    } else {
      if (!_spare()) _barrier = (_barrier - 8).clamp(0, _barrierMax);
      _shake = max(_shake, 0.5);
      _flash = max(_flash, 0.35);
      _addFloat(
        x: 0.5,
        y: 0.22,
        text: '正确答案 ${gate.card.lemma}',
        color: WgPalette.danger,
        big: true,
      );
    }
    gate.expire = _clock + 1.2;
  }

  Widget _gateView(Size size) {
    final _WordGate g = _gate!;
    return Positioned.fill(
      child: IgnorePointer(
        child: Stack(
          children: <Widget>[
            Positioned(
              left: 20,
              right: 20,
              top: size.height * 0.012,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xF2111A16),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: BrandPalette.gold.withValues(alpha: 0.8),
                      width: 1.4,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      const Icon(
                        Icons.login_rounded,
                        size: 14,
                        color: BrandPalette.gold,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        _gatePrompt(g.card).isEmpty
                            ? '打出 “${g.card.lemma}”'
                            : '选出 “${_gatePrompt(g.card)}” 的英文',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            _gateDoor(g, size, left: true),
            _gateDoor(g, size, left: false),
          ],
        ),
      ),
    );
  }

  Widget _gateDoor(_WordGate g, Size size, {required bool left}) {
    final bool answer = left == g.leftIsAnswer;
    Color edge = BrandPalette.gold.withValues(alpha: 0.75);
    Color fill = const Color(0xB3101A14);
    if (g.resolved) {
      if (answer) {
        edge = WgPalette.leaf;
        fill = const Color(0x5523A06E);
      } else if (g.ok == false) {
        edge = WgPalette.danger.withValues(alpha: 0.85);
        fill = const Color(0x55A01E2E);
      } else {
        edge = Colors.white24;
      }
    }
    final double w = size.width * 0.3;
    final double h = size.height * 0.2;
    final double top = size.height * 0.14;
    return Positioned(
      left: (left ? 0.09 : 0.61) * size.width,
      top: top,
      width: w,
      height: h,
      child: Container(
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: edge, width: 2),
          boxShadow: <BoxShadow>[
            BoxShadow(color: edge.withValues(alpha: 0.28), blurRadius: 14),
          ],
        ),
        alignment: Alignment.center,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Text(
            left ? g.leftText : g.rightText,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: (left ? g.leftText : g.rightText).length > 9 ? 15 : 21,
              fontWeight: FontWeight.w900,
              color: Colors.white,
              letterSpacing: 0.2,
            ),
          ),
        ),
      ),
    );
  }

  /// 词门奖励的可视化：攻击加成还在生效时，宠物上方挂一个倒计时胶囊。
  Widget _buffBadgeView(Size size) {
    final double left = (_atkBuffUntil - _clock).clamp(0.0, 10.0);
    final double mul = (_atkBuffMul - 1) * 100;
    return Positioned(
      left: size.width * 0.5 - 78,
      top: size.height * 0.735,
      width: 156,
      child: IgnorePointer(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xF2FFF8E1),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: BrandPalette.gold, width: 1.4),
                boxShadow: const <BoxShadow>[
                  BoxShadow(color: Color(0x66FFC94A), blurRadius: 10),
                ],
              ),
              child: Text(
                '攻击 +${mul.round()}% · ${left.ceil()}s',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w900,
                  color: Color(0xFF6B4A00),
                ),
              ),
            ),
            const SizedBox(height: 3),
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                value: (left / 10).clamp(0.0, 1.0),
                minHeight: 3,
                backgroundColor: Colors.black26,
                valueColor: const AlwaysStoppedAnimation<Color>(
                  BrandPalette.gold,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _petView(Size size) {
    return Positioned(
      left: .5 * size.width - 43,
      top: .82 * size.height - 43,
      child: IgnorePointer(
        child: WgPetActor(
          petId: _profile.pet.id,
          size: 86,
          combat: true,
          animateIdle: !_quietFx,
          action: _quietFx ? WgPetAction.idle : _petAction,
          actionSeq: _petActionSeq,
        ),
      ),
    );
  }

  Widget _floatView(_FloatText f) => SizedBox(
    key: ObjectKey(f),
    width: 154,
    child: Text(
      f.text,
      textAlign: TextAlign.center,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: f.big ? 19 : (f.small ? 15 : 17),
        fontWeight: FontWeight.w900,
        color: f.color,
        shadows: const <Shadow>[Shadow(color: Colors.black87, blurRadius: 3)],
      ),
    ),
  );
}

// ------------------------------------------------------------------ 数据

enum _MobKind { moth, slime, flyer, shield, split, heal, summon, boss }

class _Mob {
  _Mob({
    required this.id,
    required this.card,
    required this.hp,
    required this.maxHp,
    required this.speed,
    required this.x,
    this.kind = _MobKind.slime,
    this.progress = 0,
    this.marked = false,
    this.fragment = false,
    this.ranged = false,
  });

  final String id;
  final WordGuardCard card;
  final _MobKind kind;
  final double x;
  final double speed;
  bool get boss => kind == _MobKind.boss;
  final bool marked;
  final bool fragment;
  final bool ranged;
  double charge = 0;
  bool fired = false;
  double actionStart = -10;
  final int maxHp;
  int hp;
  double progress;
  double age = 0;
  Widget? sprite;
  Widget? plate;
  int? plateHp;
  bool? plateFocus;
  double velocity = 0;
  double lastHit = -1;
  bool skillHit = false;
  double lastWord = -1;
  double slowUntil = 0;

  bool get dead => hp <= 0;
}

/// Mochu special moves use 3x3 transparent sheets. Never play the firing
/// frame while idle or frozen, even if another unit acts at the same time.
class _SpecialFrame extends CustomPainter {
  _SpecialFrame(this.image, this.mob, ValueNotifier<int> tick)
    : super(repaint: tick);
  final ui.Image image;
  final _Mob mob;

  @override
  void paint(Canvas canvas, Size size) {
    final elapsed = mob.age - mob.actionStart;
    int frame = const [0, 1, 2, 1][(mob.age * 5).floor() % 4];
    if (mob.ranged) {
      if (mob.fired && elapsed < .4) {
        frame = elapsed < .2 ? 7 : 8;
      } else if (!mob.fired && mob.charge > 0) {
        frame = 2 + (mob.charge * 5).floor().clamp(0, 4);
      } else {
        frame = (mob.age * 5).floor() % 2;
      }
    } else if (mob.kind == _MobKind.heal && elapsed < 1.2) {
      frame = 3 + (elapsed * 5).floor();
    } else if (mob.kind == _MobKind.split && mob.hp * 2 <= mob.maxHp) {
      frame = 3 + (mob.age * 5).floor() % 2;
    } else if (mob.fragment && mob.age < .36) {
      frame = mob.age < .18 ? 6 : 7;
    }
    canvas.drawImageRect(
      image,
      specialFrame(image, frame),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.low,
    );
  }

  @override
  bool shouldRepaint(_SpecialFrame oldDelegate) =>
      oldDelegate.mob != mob || oldDelegate.image != image;
}

class _Bullet {
  _Bullet({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.power,
    this.speed = 1.35,
    this.manual = false,
  });

  double x;
  double y;
  final double vx;
  final double vy;
  final int power;
  final double speed;
  final bool manual;
}

/// 词门：跑道中段左右各一扇门，门上是两个候选英文单词。
class _WordGate {
  _WordGate({
    required this.card,
    required this.leftText,
    required this.rightText,
    required this.leftIsAnswer,
    required this.expire,
  });

  final WordGuardCard card;
  final String leftText;
  final String rightText;
  final bool leftIsAnswer;
  double expire;
  bool resolved = false;
  bool? ok;

  /// 命中判定：返回 true 表示打中左门，false 表示打中右门，null 表示未命中。
  bool? hitSide(double x, double y) {
    if (resolved) return null;
    if (y < 0.14 || y > 0.34) return null;
    if (x > 0.09 && x < 0.39) return true;
    if (x > 0.61 && x < 0.91) return false;
    return null;
  }
}

class _FloatText {
  Widget? label;
  _FloatText({
    required this.x,
    required this.y,
    required this.text,
    required this.color,
    this.big = false,
    this.small = false,
  });

  final double x;
  final double y;
  final String text;
  final Color color;
  final bool big;
  final bool small;
  double life = 1;
}

class _Pulse {
  _Pulse({
    required this.x,
    required this.y,
    required this.color,
    required this.radius,
    this.skill,
  });

  final WgSkillId? skill;

  final double x;
  final double y;
  final Color color;
  final double radius;
  double life = 1;
}

class _Beam {
  _Beam({
    required this.x1,
    required this.y1,
    required this.x2,
    required this.y2,
    required this.color,
    this.chain = false,
  });

  final double x1;
  final double y1;
  final double x2;
  final double y2;
  final Color color;
  final bool chain;
  double life = 1;
}

// ------------------------------------------------------------------ 组件

class _SkillPickerSheet extends StatelessWidget {
  final int run;
  const _SkillPickerSheet({
    required this.run,
    required this.choices,
    required this.profile,
    required this.owned,
  });

  final List<WgSkillChoice> choices;
  final WordGuardCombatProfile profile;
  final List<WgSkillSlot> owned;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.all(10),
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
        decoration: BoxDecoration(
          color: const Color(0xF7FFFCF3),
          borderRadius: BorderRadius.circular(BrandPalette.radiusSheet),
          boxShadow: const <BoxShadow>[
            BoxShadow(color: Color(0x66000000), blurRadius: 24),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                const Icon(
                  Icons.auto_awesome_rounded,
                  size: 18,
                  color: BrandPalette.brandRed,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    run > 1 ? '连对 $run 次，选技能！' : '答对了，选一张技能',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                      color: WgPalette.ink,
                    ),
                  ),
                ),
                Text(
                  '${owned.length}/4 已解锁',
                  style: const TextStyle(
                    fontSize: 11,
                    color: Color(0xFF7A8578),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            for (final WgSkillChoice c in choices)
              _SkillCard(
                choice: c,
                combos: ForestCombo.values
                    .where(
                      (pair) =>
                          pair.paired([...owned.map((s) => s.id), c.id]) &&
                          (pair.a == c.id || pair.b == c.id),
                    )
                    .toList(),
                power: skillPower(c.id, c.level, profile),
                onTap: () => Navigator.of(context).pop(c),
              ),
          ],
        ),
      ),
    );
  }
}

class _SkillPreview extends StatelessWidget {
  const _SkillPreview(this.skill, this.size, {this.ready = true});
  final WgSkillDef skill;
  final double size;
  final bool ready;
  @override
  Widget build(BuildContext context) {
    final Widget icon = skill.art == null
        ? Icon(
            skill.icon,
            size: size * .52,
            color: ready ? skill.color : Colors.white54,
          )
        : Padding(
            padding: const EdgeInsets.all(6),
            child: Image.asset(skill.art!, fit: BoxFit.contain),
          );
    return DecoratedBox(
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        color: Color(0xff152437),
      ),
      child: TickerMode(
        enabled: ready,
        child: Stack(
          alignment: Alignment.center,
          fit: StackFit.expand,
          children: <Widget>[
            Opacity(opacity: ready ? .55 : .8, child: icon),
            if (ready)
              ForestPortrait(
                id: skill.id.name,
                size: size,
                fallback: const SizedBox.shrink(),
              ),
          ],
        ),
      ),
    );
  }
}

class _SkillCard extends StatelessWidget {
  final List<ForestCombo> combos;
  const _SkillCard({
    required this.combos,
    required this.choice,
    required this.power,
    required this.onTap,
  });

  final WgSkillChoice choice;
  final WgSkillPower power;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final WgSkillDef d = skillDef(choice.id);
    final List<String> bits = <String>[
      if (power.damage > 0) '伤害 ${power.damage}',
      if (power.heal > 0) '回血 ${power.heal}',
      if (power.duration > 0) '持续 ${power.duration.toStringAsFixed(1)}s',
      '冷却 ${d.cooldown.toStringAsFixed(0)}s',
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(BrandPalette.radiusCard),
            border: Border.all(
              color: choice.isUpgrade
                  ? BrandPalette.gold.withValues(alpha: 0.9)
                  : d.color.withValues(alpha: 0.5),
              width: 1.6,
            ),
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: d.color.withValues(alpha: 0.18),
                ),
                child: _SkillPreview(d, 42),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Text(
                          choice.title,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w900,
                            color: WgPalette.ink,
                          ),
                        ),
                        if (choice.isUpgrade) ...<Widget>[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: BrandPalette.gold.withValues(alpha: 0.22),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: const Text(
                              '强化',
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF8A6B12),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      combos.isEmpty
                          ? choice.subtitle
                          : combos
                                .map((c) => '${c.title} · ${c.effect}')
                                .join(' / '),
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFF5C6B5B),
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      bits.join(' · '),
                      style: const TextStyle(
                        fontSize: 10,
                        color: Color(0xFF8B958A),
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: Color(0xFF9AA396)),
            ],
          ),
        ),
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
                          value: maxWaves == 0
                              ? ((wave - 1) % 5 + 1) / 5
                              : wave / maxWaves,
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
                      maxWaves == 0 ? '无尽 · 第 $wave 波' : '$wave/$maxWaves 波',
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
  const _BossBar({required this.boss, required this.name});
  final String name;

  final _Mob boss;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 4),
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
                '$name · ${(boss.hp * 100 / boss.maxHp).ceil()}%',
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
    required this.skills,
    required this.slots,
    required this.clock,
    required this.barrier,
    required this.manualCd,
    required this.manualMax,
    required this.onCast,
    required this.onQuiz,
  });

  final List<WgSkillSlot> skills;
  final int slots;
  final double clock;
  final double barrier;
  final double manualCd;
  final double manualMax;
  final void Function(WgSkillSlot slot) onCast;
  final VoidCallback onQuiz;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[Color(0x00000000), Color(0x99000000)],
        ),
      ),
      child: Column(
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(Icons.shield_rounded, size: 13, color: Colors.white70),
              const SizedBox(width: 6),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: barrier.clamp(0.0, 1.0),
                    minHeight: 8,
                    backgroundColor: Colors.black54,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      barrier < 0.35 ? BrandPalette.danger : BrandPalette.leaf,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              for (int i = 0; i < slots; i++)
                if (i < skills.length)
                  _SkillButton(
                    slot: skills[i],
                    clock: clock,
                    onTap: () => onCast(skills[i]),
                  )
                else
                  const _EmptySkillSlot(),
              const SizedBox(width: 2),
              _QuizButton(cd: manualCd, max: manualMax, onTap: onQuiz),
            ],
          ),
        ],
      ),
    );
  }
}

class _SkillButton extends StatelessWidget {
  const _SkillButton({
    required this.slot,
    required this.clock,
    required this.onTap,
  });

  final WgSkillSlot slot;
  final double clock;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final WgSkillDef d = slot.def;
    final bool ready = slot.ready(clock);
    final double p = slot.progress(clock);
    return GestureDetector(
      onTap: ready ? onTap : null,
      child: SizedBox(
        width: 56,
        height: 66,
        child: Column(
          children: <Widget>[
            Stack(
              alignment: Alignment.center,
              children: <Widget>[
                SizedBox(
                  width: 48,
                  height: 48,
                  child: CircularProgressIndicator(
                    value: ready ? 1 : p,
                    strokeWidth: 3.4,
                    backgroundColor: Colors.white24,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      ready ? d.color : Colors.white38,
                    ),
                  ),
                ),
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: ready ? d.color : const Color(0xFF3A3F44),
                  ),
                  child: _SkillPreview(d, 38, ready: ready),
                ),
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 0.5,
                    ),
                    decoration: BoxDecoration(
                      color: BrandPalette.gold,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      'L${slot.level}',
                      style: const TextStyle(
                        fontSize: 8,
                        fontWeight: FontWeight.w900,
                        color: Color(0xFF3A2A00),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              d.name,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                color: ready ? Colors.white : Colors.white54,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptySkillSlot extends StatelessWidget {
  const _EmptySkillSlot();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 56,
      height: 66,
      child: Column(
        children: <Widget>[
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white24, width: 1.4),
              color: Colors.black26,
            ),
            child: const Icon(
              Icons.add_rounded,
              size: 20,
              color: Colors.white30,
            ),
          ),
          const SizedBox(height: 2),
          const Text(
            '答题解锁',
            style: TextStyle(fontSize: 9, color: Colors.white38),
          ),
        ],
      ),
    );
  }
}

class _QuizButton extends StatelessWidget {
  const _QuizButton({required this.cd, required this.max, required this.onTap});

  final double cd;
  final double max;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bool ready = cd <= 0;
    return GestureDetector(
      onTap: ready ? onTap : null,
      child: SizedBox(
        width: 64,
        height: 66,
        child: Stack(
          alignment: Alignment.center,
          children: <Widget>[
            SizedBox(
              width: 60,
              height: 60,
              child: CircularProgressIndicator(
                value: ready ? 1 : (1 - cd / max).clamp(0.0, 1.0),
                strokeWidth: 4,
                backgroundColor: Colors.white24,
                valueColor: AlwaysStoppedAnimation<Color>(
                  ready ? BrandPalette.brandRed : Colors.white30,
                ),
              ),
            ),
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: ready ? BrandPalette.brandRed : const Color(0xFF3A3F44),
                boxShadow: ready
                    ? <BoxShadow>[
                        BoxShadow(
                          color: BrandPalette.brandRed.withValues(alpha: 0.5),
                          blurRadius: 14,
                        ),
                      ]
                    : null,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Icon(
                    Icons.quiz_rounded,
                    size: 17,
                    color: ready ? Colors.white : Colors.white54,
                  ),
                  Text(
                    ready ? '答题' : cd.ceil().toString(),
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.w900,
                      color: ready ? Colors.white : Colors.white54,
                    ),
                  ),
                ],
              ),
            ),
          ],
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
            const Icon(Icons.style_rounded, size: 13, color: Colors.white70),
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
          opacity: t < 0.15
              ? t / 0.15
              : (1 - (t - 0.15) / 0.85).clamp(0.0, 1.0),
          child: Transform.translate(offset: Offset(0, -6 * t), child: child),
        );
      },
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color: const Color(0xE6000000),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: BrandPalette.gold.withValues(alpha: 0.6)),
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
