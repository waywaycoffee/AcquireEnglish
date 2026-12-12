import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fsrs/fsrs.dart' as fsrs;
import 'package:webview_flutter/webview_flutter.dart';

import '../../../router/rail_branch_stack.dart';

import '../../boss_speak/domain/boss_speak_loop.dart';
import '../../boss_speak/presentation/boss_speak_sheet.dart';
import '../../daily_review/domain/daily_review.dart';
import '../../daily_review/domain/memory_item.dart';
import '../../daily_review/presentation/daily_review_provider.dart';
import '../../shared/data/word_pronunciation_service.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';
import '../../words/domain/syllabus_book.dart';
import '../../words/domain/word_review_settings.dart';
import '../../words/presentation/syllabus_books_provider.dart';
import '../../words/presentation/word_book_provider.dart';
import '../domain/word_guard_assets.dart';
import '../domain/word_guard_collectibles.dart';
import '../domain/word_guard_models.dart';
import '../domain/word_guard_stages.dart';
import 'boss_quiz_sheet.dart';
import 'word_guard_bag_sheet.dart';
import 'word_guard_collectibles_provider.dart';
import 'word_guard_result_screen.dart';

enum _QuizKind { listen, enToZh, zhToEn }

class _RoundChoice {
  const _RoundChoice({
    required this.id,
    required this.label,
    required this.correct,
  });

  final String id;
  final String label;
  final bool correct;
}

/// In-battle screen: OpenGame WebView arena + listen / meaning quiz.
class WordGuardPlayScreen extends ConsumerStatefulWidget {
  const WordGuardPlayScreen({
    this.forcedDeck,
    this.bookTitle = '',
    this.stage,
    super.key,
  });

  /// When set (e.g. 复盘错题), skip pool loading and use this deck.
  final List<WordGuardCard>? forcedDeck;
  final String bookTitle;

  /// 从森林地图进入时带上关卡；为空表示自由练习（不记首通）。
  final WordGuardStage? stage;

  static const int defaultWordCount = 12;
  static const int barrierMax = 100;
  static const int wrongPenalty = 10;
  static const int leakPenalty = 9;
  static const String webAsset = 'assets/webview/word_guard/index.html';

  @override
  ConsumerState<WordGuardPlayScreen> createState() =>
      _WordGuardPlayScreenState();
}

class _WordGuardPlayScreenState extends ConsumerState<WordGuardPlayScreen>
    with WidgetsBindingObserver {
  final Random _rng = Random();
  List<WordGuardCard> _deck = <WordGuardCard>[];
  List<String> _options = <String>[];
  List<_RoundChoice> _roundChoices = <_RoundChoice>[];
  int _index = 0;
  int _correct = 0;
  int _barrier = WordGuardPlayScreen.barrierMax;
  int _laneProgress = 0; // 0..5 — monsters advancing (emoji fallback only)
  final List<WordGuardCard> _wrong = <WordGuardCard>[];
  String _bookTitle = '';
  String? _loadError;
  bool _loading = true;
  bool _speaking = false;
  bool _answering = false;
  String? _picked;
  bool _pickedCorrect = false;
  _QuizKind _quizKind = _QuizKind.listen;

  WebViewController? _arenaController;
  bool _arenaReady = false;
  bool _useWebArena = true;
  bool _hostEnabled = false;
  bool _branchActive = true;
  int _arenaWave = 1;
  int _arenaKills = 0;

  /// 本局累计战利品：击杀换算，结算时一次性落账。
  int _lootCandy = 0;
  int _lootShards = 0;
  int _lootSeq = 0;
  String _lootBurst = '';

  /// Boss 口语挑战：同屏只允许一轮，避免多次弹层叠加。
  bool _bossBusy = false;
  final Set<String> _bossDone = <String>{};

  WordGuardCard? get _current =>
      _deck.isEmpty || _index >= _deck.length ? null : _deck[_index];

  /// Map Flutter barrier 0–100 → OpenGame health ~0–10.
  int get _gameHealth =>
      ((_barrier / WordGuardPlayScreen.barrierMax) * 10).round().clamp(0, 10);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initArenaWebView();
    unawaited(_bootstrap());
  }

  Future<void> _runArenaLifecycle(String call) async {
    final WebViewController? c = _arenaController;
    if (c == null || !_useWebArena) return;
    try {
      await c.runJavaScript(
        'window.AcquireWordGuard && window.AcquireWordGuard.$call;',
      );
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
        unawaited(_runArenaLifecycle('pause()'));
      case AppLifecycleState.resumed:
        unawaited(_runArenaLifecycle('resume()'));
      case AppLifecycleState.detached:
        unawaited(_runArenaLifecycle('dispose()'));
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool active = RailBranchActive.of(context);
    if (_branchActive && !active) {
      // Keep the rail branch mounted, but fully stop the arena so it cannot
      // keep ticking while the learner is on another channel.
      unawaited(_runArenaLifecycle('pause()'));
      unawaited(_runArenaLifecycle('dispose()'));
      try {
        unawaited(ref.read(wordPronunciationServiceProvider).stop());
      } catch (_) {}
      final WebViewController? c = _arenaController;
      if (c != null) {
        unawaited(c.loadRequest(Uri.parse('about:blank')));
      }
      _arenaReady = false;
      _hostEnabled = false;
    } else if (!_branchActive && active) {
      if (_useWebArena) {
        _initArenaWebView();
        if (mounted) setState(() {});
      }
    }
    _branchActive = active;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    try {
      unawaited(ref.read(wordPronunciationServiceProvider).stop());
    } catch (_) {}
    unawaited(_runArenaLifecycle('dispose()'));
    final WebViewController? c = _arenaController;
    _arenaController = null;
    if (c != null) {
      unawaited(c.loadRequest(Uri.parse('about:blank')));
    }
    super.dispose();
  }

  void _initArenaWebView() {
    final WebViewController controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF0D1A14))
      ..addJavaScriptChannel(
        'AcquireWordGuardHost',
        onMessageReceived: _onArenaHostMessage,
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            unawaited(_enableHostMode());
          },
          onWebResourceError: (WebResourceError error) {
            if (!mounted) return;
            setState(() {
              _useWebArena = false;
              _arenaReady = false;
            });
          },
        ),
      );
    _arenaController = controller;
    unawaited(_loadArenaAsset(controller));
  }

  Future<void> _loadArenaAsset(WebViewController controller) async {
    try {
      await controller.loadFlutterAsset(WordGuardPlayScreen.webAsset);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _useWebArena = false;
        _arenaReady = false;
      });
    }
  }

  /// 每 3 只小怪 +1 糖、每 10 只 +1 碎片；只增不减，可重复调用。
  void _accrueLoot() {
    final int candy = _arenaKills ~/ 3;
    final int shards = _arenaKills ~/ 10;
    int gainedCandy = candy - _lootCandy;
    int gainedShards = shards - _lootShards;
    if (gainedCandy <= 0 && gainedShards <= 0) return;
    if (gainedCandy < 0) gainedCandy = 0;
    if (gainedShards < 0) gainedShards = 0;
    final int seq = _lootSeq + 1;
    final StringBuffer burst = StringBuffer();
    if (gainedCandy > 0) burst.write('+$gainedCandy 🍬');
    if (gainedShards > 0) {
      if (burst.isNotEmpty) burst.write('  ');
      burst.write('+$gainedShards ✨');
    }
    setState(() {
      _lootCandy = candy;
      _lootShards = shards;
      _lootSeq = seq;
      _lootBurst = burst.toString();
    });
  }

  void _onArenaHostMessage(JavaScriptMessage message) {
    try {
      final Object? raw = jsonDecode(message.message);
      if (raw is! Map) return;
      final String type = '${raw['type'] ?? ''}';
      if (!mounted) return;

      void applySnapshot(Map<dynamic, dynamic> map) {
        final Object? w = map['wave'];
        final Object? k = map['kills'];
        if (w is num) _arenaWave = w.toInt();
        if (k is num) _arenaKills = k.toInt();
        _accrueLoot();
      }

      switch (type) {
        case 'ready':
          applySnapshot(raw);
          setState(() => _arenaReady = true);
          unawaited(_syncArenaHealth());
        case 'leak':
          applySnapshot(raw);
          unawaited(_onArenaLeak());
        case 'wave':
        case 'kills':
        case 'correct':
        case 'wrong':
          applySnapshot(raw);
          setState(() {});
        case 'lost':
          unawaited(_finish(cleared: false));
        case 'boss':
          applySnapshot(raw);
          unawaited(_onArenaBoss(raw));
        case 'pick':
          final String id = '${raw['id'] ?? ''}';
          final String label = '${raw['label'] ?? ''}';
          unawaited(_onArenaPick(id: id, label: label));
        case 'barrier':
          final Object? h = raw['health'];
          if (h is num) {
            final int next = (h.toDouble() * WordGuardPlayScreen.barrierMax / 10)
                .round()
                .clamp(0, WordGuardPlayScreen.barrierMax);
            setState(() => _barrier = next);
          }
        default:
          break;
      }
    } catch (_) {}
  }

  /// 首领六题两段：出场问三题，血量过半再问三题，每段各放一次大招。
  ///
  /// 一段 = 听音辨义 + 中义选词 + 口语跟读；三题平均得 R，
  /// 该段大招伤害 = Boss 最大血量 × 0.5 ×（0.55 + 0.45R），全错保底 55%。
  Future<void> _onArenaBoss(Map<dynamic, dynamic> raw) async {
    if (!mounted || _bossBusy) return;
    final String id = '${raw['id'] ?? ''}';
    if (id.isNotEmpty && _bossDone.contains(id)) return;
    _bossBusy = true;
    if (id.isNotEmpty) _bossDone.add(id);

    final int wave =
        raw['wave'] is num ? (raw['wave'] as num).toInt() : _arenaWave;
    final int phase = raw['phase'] is num ? (raw['phase'] as num).toInt() : 1;
    await _runArenaLifecycle('pause()');
    if (!mounted) {
      _bossBusy = false;
      return;
    }

    final List<WordGuardCard> words = _bossQuestionWords(phase);
    if (words.isEmpty) {
      _bossBusy = false;
      await _runArenaLifecycle('resume()');
      return;
    }

    double earned = 0;
    int asked = 0;

    // 1) 听音辨义：听发音，两个中文释义二选一。
    if (words.length >= 1) {
      final BossQuizQuestion listenQ = _listenQuestion(words[0]);
      final BossQuizOutcome r = await showBossQuizSegment(
        context,
        questions: <BossQuizQuestion>[listenQ],
        onPlay: _playBossWord,
        title: phase == 1 ? '首领考验' : '首领再考',
      );
      asked += r.asked;
      earned += r.correct;
      _recordBossLeaks(r.leaks);
    }
    if (!mounted) {
      _bossBusy = false;
      return;
    }

    // 2) 中义选词：给中文释义，四个英文选项。
    if (words.length >= 2) {
      final BossQuizQuestion zhQ = _meaningQuestion(words[1]);
      final BossQuizOutcome r = await showBossQuizSegment(
        context,
        questions: <BossQuizQuestion>[zhQ],
        onPlay: _playBossWord,
        title: phase == 1 ? '首领考验' : '首领再考',
      );
      asked += r.asked;
      earned += r.correct;
      _recordBossLeaks(r.leaks);
    }
    if (!mounted) {
      _bossBusy = false;
      return;
    }

    // 3) 口语跟读：说出目标词，复用伴读判分（clean=1、需跟读=0.7、语义对=0.4）。
    if (words.length >= 3) {
      final WordGuardCard card = words[2];
      final BossSpeakTurn turn = BossSpeakTurn(
        turnId: 'wg-boss-w$wave-p$phase-${card.lemma}',
        promptZh: '说出这个单词：${card.gloss.isEmpty ? card.lemma : card.gloss}',
        modelSentence: card.lemma,
        targetWord: card.lemma,
        hintCue: card.lemma.isEmpty
            ? ''
            : '${card.lemma[0]}${'·' * (card.lemma.length - 1).clamp(0, 8)}',
      );
      final BossSpeakState? result =
          await BossSpeakSheet.show(context, turn: turn);
      asked += 1;
      final BossGrade? grade = result?.grade;
      if (grade != null && grade.isClean) {
        earned += 1;
      } else if (grade != null && grade.needsReadback) {
        earned += 0.7;
      } else if (grade != null && grade.meaningOk) {
        earned += 0.4;
      } else {
        _recordBossLeaks(<String>[card.lemma]);
      }
    }
    if (!mounted) {
      _bossBusy = false;
      return;
    }

    final double ratio = asked == 0 ? 0 : (earned / asked).clamp(0.0, 1.0);
    final double damage = 0.5 * (0.55 + 0.45 * ratio);
    await _runArena('bossDamage(${damage.toStringAsFixed(3)})');
    await _runArenaLifecycle('resume()');
    if (mounted) {
      final int pct = (ratio * 100).round();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '本段 $pct 分 · 大招打掉首领 ${(damage * 100).round()}% 血量',
          ),
          duration: const Duration(seconds: 2),
        ),
      );
    }
    _bossBusy = false;
  }

  /// 一段三个词：第一段取前三个，第二段取后三个，词不够就循环复用。
  List<WordGuardCard> _bossQuestionWords(int phase) {
    // 只从「像英文单词」的卡里出题，避开 gina 这类脏词与超长释义。
    final List<WordGuardCard> pool = _deck
        .where((WordGuardCard c) =>
            c.lemma.length >= 3 &&
            RegExp(r'^[A-Za-z][A-Za-z\-\s]*$').hasMatch(c.lemma) &&
            c.gloss.isNotEmpty &&
            c.gloss.length <= 24)
        .toList(growable: false);
    final List<WordGuardCard> usable = pool.length >= 3 ? pool : _deck;
    if (usable.isEmpty) return const <WordGuardCard>[];
    final int base = phase <= 1 ? 0 : 3;
    final List<WordGuardCard> out = <WordGuardCard>[];
    for (int i = 0; i < 3; i++) {
      out.add(usable[(base + i) % usable.length]);
    }
    return out;
  }

  BossQuizQuestion _listenQuestion(WordGuardCard card) {
    final String right = card.gloss.isEmpty ? card.lemma : card.gloss;
    String other = '';
    for (final WordGuardCard c in _deck) {
      if (c.lemma == card.lemma) continue;
      if (c.gloss.isNotEmpty && c.gloss != right) {
        other = c.gloss;
        break;
      }
    }
    final List<String> options = <String>[right, if (other.isNotEmpty) other];
    if (options.length < 2) {
      options.add(card.lemma);
    }
    options.shuffle(_rng);
    return BossQuizQuestion(
      lemma: card.lemma,
      gloss: right,
      options: options,
      correct: right,
      listen: true,
    );
  }

  BossQuizQuestion _meaningQuestion(WordGuardCard card) {
    final String right = card.lemma;
    final Set<String> pool = <String>{};
    for (final WordGuardCard c in _deck) {
      if (c.lemma != right && c.lemma.trim().isNotEmpty) pool.add(c.lemma);
    }
    final List<String> distractors = pool.toList()..shuffle(_rng);
    final List<String> options = <String>[
      right,
      ...distractors.take(3),
    ]..shuffle(_rng);
    return BossQuizQuestion(
      lemma: card.lemma,
      gloss: card.gloss,
      options: options,
      correct: right,
      listen: false,
    );
  }

  void _recordBossLeaks(List<String> lemmas) {
    for (final String lemma in lemmas) {
      final String normalized = lemma.trim();
      if (normalized.isEmpty) continue;
      if (_wrong.any((WordGuardCard c) => c.lemma == normalized)) continue;
      final WordGuardCard? found = _deck
          .where((WordGuardCard c) => c.lemma == normalized)
          .firstOrNull;
      if (found != null) _wrong.add(found);
    }
  }

  Future<void> _playBossWord(String lemma) async {
    if (lemma.trim().isEmpty) return;
    try {
      final WordGuardCard? card = _deck
          .where((WordGuardCard c) => c.lemma == lemma)
          .firstOrNull;
      await ref.read(wordPronunciationServiceProvider).speak(
            lemma,
            recordedUrl:
                (card == null || card.audioUrl.isEmpty) ? null : card.audioUrl,
            forceCloud: true,
          );
    } catch (_) {}
  }

  Future<void> _onArenaLeak() async {
    if (!mounted) return;
    final bool shielded = await ref
        .read(wordGuardCollectiblesProvider.notifier)
        .consumeItem(WordGuardItemId.shieldCharm);
    if (!mounted) return;
    setState(() {
      if (!shielded) {
        _barrier = (_barrier - WordGuardPlayScreen.leakPenalty)
            .clamp(0, WordGuardPlayScreen.barrierMax);
        _laneProgress = (_laneProgress + 1).clamp(0, 5);
      }
    });
    if (shielded) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('护盾符抵消了一次漏怪')),
      );
    }
    await _syncArenaHealth();
    if (!mounted) return;
    if (_barrier <= 0) {
      await _finish(cleared: false);
    }
  }

  String _allyJsKey(WordGuardPetId id) => switch (id) {
        WordGuardPetId.frogGuard => 'frog',
        WordGuardPetId.mushScout => 'mushroom',
        WordGuardPetId.frostCat => 'cat',
        WordGuardPetId.flameWorm => 'worm',
      };

  Future<void> _enableHostMode() async {
    final WebViewController? c = _arenaController;
    if (c == null || !_useWebArena) return;
    try {
      final int bossWave = widget.stage?.waveCount ?? 5;
      await c.runJavaScript(
        'window.AcquireWordGuard && '
        'window.AcquireWordGuard.setBossWave($bossWave);',
      );
      await c.runJavaScript(
        'window.AcquireWordGuard && window.AcquireWordGuard.enableHost();',
      );
      _hostEnabled = true;
      final String ally =
          _allyJsKey(ref.read(wordGuardCollectiblesProvider).equippedPet);
      await c.runJavaScript(
        "window.AcquireWordGuard && window.AcquireWordGuard.setAlly('$ally');",
      );
      await _syncArenaHealth();
      if (_current != null) {
        _prepareRound(_current!);
        await _pushRoundToArena();
      }
      if (mounted) setState(() => _arenaReady = true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _useWebArena = false;
        _arenaReady = false;
      });
    }
  }

  Future<void> _runArena(String call) async {
    final WebViewController? c = _arenaController;
    if (c == null || !_useWebArena || !_hostEnabled) return;
    try {
      await c.runJavaScript(
        'window.AcquireWordGuard && window.AcquireWordGuard.$call;',
      );
    } catch (_) {
      // Best-effort VFX; quiz continues on Flutter side.
    }
  }

  Future<void> _syncArenaHealth() async {
    await _runArena('setHealth($_gameHealth)');
  }

  Future<void> _pushRoundToArena() async {
    final WebViewController? c = _arenaController;
    if (c == null || !_useWebArena || !_hostEnabled || _roundChoices.isEmpty) {
      return;
    }
    try {
      final List<Map<String, String>> payload = _roundChoices
          .map(
            ( _RoundChoice o) => <String, String>{
              'id': o.id,
              'label': o.label,
            },
          )
          .toList(growable: false);
      await c.runJavaScript(
        'window.AcquireWordGuard && window.AcquireWordGuard.presentChoices(${jsonEncode(payload)});',
      );
    } catch (_) {}
  }

  void _syncRoundChoices(WordGuardCard card) {
    _roundChoices = _options
        .map(
          (String label) => _RoundChoice(
            id: label,
            label: label,
            correct: _isCorrectOption(label, card),
          ),
        )
        .toList(growable: false);
  }

  bool _isCorrectOption(String option, WordGuardCard card) {
    return switch (_quizKind) {
      _QuizKind.listen => option.trim().toLowerCase() == card.lemma.trim().toLowerCase(),
      _QuizKind.enToZh => option.trim() ==
          (card.gloss.trim().isEmpty ? card.lemma : card.gloss.trim()),
      _QuizKind.zhToEn => option.trim().toLowerCase() == card.lemma.trim().toLowerCase(),
    };
  }

  Future<void> _bootstrap() async {
    final List<WordGuardCard>? forced = widget.forcedDeck;
    if (forced != null && forced.isNotEmpty) {
      final List<WordGuardCard> deck = List<WordGuardCard>.from(forced)
        ..shuffle(_rng);
      setState(() {
        _deck = deck;
        _bookTitle = widget.bookTitle.isEmpty ? '错题复盘' : widget.bookTitle;
        _loading = false;
        _prepareRound(_deck.first);
      });
      unawaited(_afterRoundPrepared(speak: _quizKind == _QuizKind.listen));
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
    setState(() {
      _deck = deck;
      _loading = false;
      _loadError = deck.length < 4 ? '词太少，请先选词书或收藏单词' : null;
      if (_loadError == null) {
        _prepareRound(deck.first);
      }
    });
    if (_loadError == null) {
      unawaited(_afterRoundPrepared(speak: _quizKind == _QuizKind.listen));
    }
  }

  Future<void> _afterRoundPrepared({required bool speak}) async {
    // Host WebView may finish before/after the deck; always retry presentChoices.
    if (_useWebArena && _hostEnabled) {
      await _pushRoundToArena();
    }
    if (speak) await _speakCurrent();
  }

  void _prepareRound(WordGuardCard card) {
    _quizKind = switch (_index % 3) {
      0 => _QuizKind.listen,
      1 => _QuizKind.enToZh,
      _ => _QuizKind.zhToEn,
    };
    _options = switch (_quizKind) {
      _QuizKind.listen || _QuizKind.zhToEn => _buildLemmaOptions(card.lemma),
      _QuizKind.enToZh => _buildMeaningOptions(card),
    };
    _syncRoundChoices(card);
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

  List<String> _buildLemmaOptions(String target) {
    final Set<String> opts = <String>{target};
    final List<String> pool = _deck
        .map((WordGuardCard c) => c.lemma)
        .where((String w) => w != target)
        .toList(growable: false)
      ..shuffle(_rng);
    for (final String w in pool) {
      if (opts.length >= 4) break;
      opts.add(w);
    }
    for (final String pad in <String>[
      '${target}s',
      '${target}ed',
      'un$target',
      're$target',
    ]) {
      if (opts.length >= 4) break;
      if (pad != target && pad.length > 2) opts.add(pad);
    }
    final List<String> list = opts.toList(growable: false)..shuffle(_rng);
    return list.take(4).toList(growable: false);
  }

  List<String> _buildMeaningOptions(WordGuardCard card) {
    final String target =
        card.gloss.trim().isEmpty ? card.lemma : card.gloss.trim();
    final Set<String> opts = <String>{target};
    final List<String> pool = _deck
        .map((WordGuardCard c) {
          final String g = c.gloss.trim();
          return g.isEmpty ? c.lemma : g;
        })
        .where((String g) => g != target)
        .toList(growable: false)
      ..shuffle(_rng);
    for (final String g in pool) {
      if (opts.length >= 4) break;
      opts.add(g);
    }
    for (final String pad in <String>['森林', '守卫', '屏障', '传送门']) {
      if (opts.length >= 4) break;
      if (pad != target) opts.add(pad);
    }
    final List<String> list = opts.toList(growable: false)..shuffle(_rng);
    return list.take(4).toList(growable: false);
  }

  Future<void> _speakCurrent() async {
    final WordGuardCard? card = _current;
    if (card == null || _speaking) return;
    setState(() => _speaking = true);
    try {
      await ref.read(wordPronunciationServiceProvider).speak(
            card.lemma,
            recordedUrl: card.audioUrl.isEmpty ? null : card.audioUrl,
            forceCloud: true,
          );
    } catch (_) {
      // Best-effort TTS; quiz still playable silently.
    }
    if (mounted) setState(() => _speaking = false);
  }

  Future<void> _onArenaPick({required String id, required String label}) async {
    if (!_useWebArena) return;
    final String pick = id.isNotEmpty ? id : label;
    await _resolvePick(pick);
  }

  Future<void> _onPick(String option) async {
    await _resolvePick(option);
  }

  Future<void> _resolvePick(String option) async {
    if (_answering || _current == null) return;
    final WordGuardCard card = _current!;
    final bool ok = _roundChoices.any(
      ( _RoundChoice c) =>
          (c.id == option || c.label == option) && c.correct,
    ) ||
        _isCorrectOption(option, card);
    setState(() {
      _answering = true;
      _picked = option;
      _pickedCorrect = ok;
    });

    if (ok) {
      setState(() {
        _correct += 1;
        if (_laneProgress > 0) _laneProgress -= 1;
      });
      unawaited(_runArena('onCorrect()'));
      unawaited(_gradeListen(card, good: true));
    } else {
      final bool shielded = await ref
          .read(wordGuardCollectiblesProvider.notifier)
          .consumeItem(WordGuardItemId.shieldCharm);
      if (!mounted) return;
      setState(() {
        _wrong.add(card);
        if (!shielded) {
          _barrier = (_barrier - WordGuardPlayScreen.wrongPenalty)
              .clamp(0, WordGuardPlayScreen.barrierMax);
          _laneProgress = (_laneProgress + 1).clamp(0, 5);
        }
      });
      if (shielded) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('护盾符抵消了一次答错')),
        );
      } else {
        unawaited(_runArena('onWrong()'));
        unawaited(_syncArenaHealth());
      }
      unawaited(_gradeListen(card, good: false));
    }

    await Future<void>.delayed(const Duration(milliseconds: 650));
    if (!mounted) return;

    if (_barrier <= 0) {
      unawaited(_finish(cleared: false));
      return;
    }

    final int next = _index + 1;
    if (next >= _deck.length) {
      unawaited(_finish(cleared: true));
      return;
    }

    setState(() {
      _index = next;
      _answering = false;
      _picked = null;
      _pickedCorrect = false;
      _prepareRound(_deck[next]);
    });
    unawaited(_afterRoundPrepared(speak: _quizKind == _QuizKind.listen));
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

  Future<void> _finish({required bool cleared}) async {
    final bool win = cleared && _barrier > 0;
    _accrueLoot();
    if (win) {
      await _runArena('celebrate()');
      await Future<void>.delayed(const Duration(milliseconds: 480));
    }
    if (!mounted) return;
    final WordGuardResult result = WordGuardResult(
      total: _deck.length,
      correctCount: _correct,
      wrongWords: List<WordGuardCard>.from(_wrong),
      barrierHp: _barrier,
      barrierMax: WordGuardPlayScreen.barrierMax,
      cleared: win,
      bookTitle: _bookTitle,
    );
    final WordGuardCollectiblesNotifier collectibles =
        ref.read(wordGuardCollectiblesProvider.notifier);
    unawaited(collectibles.grantBattleLoot(
      candy: _lootCandy,
      shards: _lootShards,
    ));
    final WordGuardStage? stage = widget.stage;
    if (win && stage != null) {
      unawaited(collectibles.markStageCleared(
        stageId: stage.key,
        candy: stage.firstClearCandy,
        shards: 2,
      ));
    }
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => WordGuardResultScreen(
          result: result,
          earnHint: _lootCandy > 0 || _lootShards > 0
              ? '本局战利品 +$_lootCandy 糖果 · +$_lootShards 碎片'
              : '',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppDesignTokens.softWhite,
      appBar: AppBar(
        backgroundColor: AppDesignTokens.softWhite,
        foregroundColor: AppDesignTokens.textPrimary,
        elevation: 0,
        leading: PadBackButton(
          tooltip: '打开导航',
          revealSidebarOnlyWhenCollapsed: true,
          onPressed: () {
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            }
          },
        ),
        title: Text(
          widget.stage == null
              ? '单词守卫森林'
              : '第${widget.stage!.zoneId}区 · 第${widget.stage!.id}关',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            color: AppDesignTokens.textPrimary,
          ),
        ),
        actions: <Widget>[
          IconButton(
            tooltip: '森林背包',
            onPressed: () => unawaited(showWordGuardBagSheet(context)),
            icon: const Icon(Icons.inventory_2_outlined),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null
              ? _ErrorBody(message: _loadError!)
              : Column(
                  children: <Widget>[
                    Expanded(
                      child: Stack(
                        fit: StackFit.expand,
                        children: <Widget>[
                          Positioned.fill(
                            child: _useWebArena && _arenaController != null
                                ? _OpenGameArena(
                                    controller: _arenaController!,
                                    ready: _arenaReady,
                                  )
                                : _ForestArena(
                                    laneProgress: _laneProgress,
                                    ally: petDef(
                                      ref
                                          .watch(wordGuardCollectiblesProvider)
                                          .equippedPet,
                                    ),
                                  ),
                          ),
                          Positioned(
                            top: 0,
                            left: 0,
                            right: 0,
                            child: SafeArea(
                              bottom: false,
                              child: Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(10, 4, 10, 0),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    _HudBar(
                                      barrier: _barrier,
                                      barrierMax:
                                          WordGuardPlayScreen.barrierMax,
                                      index: _index,
                                      total: _deck.length,
                                      wave: _arenaWave,
                                      kills: _arenaKills,
                                      shields: ref
                                          .watch(
                                            wordGuardCollectiblesProvider,
                                          )
                                          .itemCount(
                                            WordGuardItemId.shieldCharm,
                                          ),
                                      candy: ref
                                          .watch(wordGuardCollectiblesProvider)
                                          .candy,
                                      shards: ref
                                          .watch(wordGuardCollectiblesProvider)
                                          .shards,
                                      lootCandy: _lootCandy,
                                      lootShards: _lootShards,
                                      stageWaves: widget.stage?.waveCount,
                                    ),
                                    const SizedBox(height: 6),
                                    _CompactRoundPrompt(
                                      kind: _quizKind,
                                      promptLemma: _current?.lemma ?? '',
                                      promptGloss: _current?.gloss ?? '',
                                      speaking: _speaking,
                                      locked: _answering,
                                      onPlay: () =>
                                          unawaited(_speakCurrent()),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            top: 148,
                            left: 0,
                            right: 0,
                            child: IgnorePointer(
                              child: Center(
                                child: _LootBurst(
                                  seq: _lootSeq,
                                  text: _lootBurst,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    // Always show Flutter choices — WebView taps are unreliable
                    // on some devices; without this the screen looks “unplayable”.
                    SafeArea(
                      top: false,
                      child: _FallbackMonsterOptions(
                        options: _options,
                        locked: _answering,
                        picked: _picked,
                        pickedCorrect: _pickedCorrect,
                        onPick: (String o) => unawaited(_onPick(o)),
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
    required this.index,
    required this.total,
    required this.wave,
    required this.kills,
    required this.shields,
    required this.candy,
    required this.shards,
    required this.lootCandy,
    required this.lootShards,
    this.stageWaves,
  });

  final int barrier;
  final int barrierMax;
  final int index;
  final int total;
  final int wave;
  final int kills;
  final int shields;
  final int candy;
  final int shards;
  final int lootCandy;
  final int lootShards;
  final int? stageWaves;

  @override
  Widget build(BuildContext context) {
    final double ratio = barrierMax <= 0 ? 0 : barrier / barrierMax;
    final Color hudBg = AppDesignTokens.appWhite.withValues(alpha: 0.88);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: hudBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppDesignTokens.borderGray),
        boxShadow: AppDesignTokens.toyCardShadow,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Icon(Icons.shield_moon_rounded,
                          size: 16, color: AppDesignTokens.brandGreen),
                      const SizedBox(width: 4),
                      Text(
                        '屏障',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: AppDesignTokens.textPrimary,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        'W$wave',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: AppDesignTokens.textSecondary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '击杀 $kills',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppDesignTokens.textSecondary,
                        ),
                      ),
                      if (shields > 0) ...<Widget>[
                        const SizedBox(width: 6),
                        Text(
                          '🛡×$shields',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: AppDesignTokens.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 5),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: ratio.clamp(0.0, 1.0),
                      minHeight: 8,
                      backgroundColor: AppDesignTokens.softGray,
                      color: AppDesignTokens.brandGreen,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: <Widget>[
                      Text(
                        '$barrier/$barrierMax · 词 ${index + 1}/$total',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: AppDesignTokens.textSecondary,
                        ),
                      ),
                      if (stageWaves != null) ...<Widget>[
                        const SizedBox(width: 6),
                        Text(
                          '共${stageWaves!}波',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: AppDesignTokens.textSecondary,
                          ),
                        ),
                      ],
                      const Spacer(),
                      Text(
                        '🍬 $candy',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: AppDesignTokens.textPrimary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '✨ $shards',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: AppDesignTokens.textPrimary,
                        ),
                      ),
                      if (lootCandy > 0 || lootShards > 0) ...<Widget>[
                        const SizedBox(width: 8),
                        Text(
                          '+${lootCandy + lootShards}',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                            color: AppDesignTokens.brandGreen,
                          ),
                        ),
                      ],
                    ],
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

/// 击杀换来的战利品飘字：向上浮动后淡出，900ms。
class _LootBurst extends StatelessWidget {
  const _LootBurst({required this.seq, required this.text});

  final int seq;
  final String text;

  @override
  Widget build(BuildContext context) {
    if (seq <= 0 || text.isEmpty) return const SizedBox.shrink();
    return TweenAnimationBuilder<double>(
      key: ValueKey<int>(seq),
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 900),
      builder: (BuildContext context, double t, Widget? child) {
        return Opacity(
          opacity: t < 0.7 ? 1 : (1 - (t - 0.7) / 0.3).clamp(0, 1),
          child: Transform.translate(
            offset: Offset(0, -22 * t),
            child: child,
          ),
        );
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: AppDesignTokens.appWhite.withValues(alpha: 0.94),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppDesignTokens.brandGreen),
        ),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w900,
            color: AppDesignTokens.brandGreen,
          ),
        ),
      ),
    );
  }
}

class _OpenGameArena extends StatelessWidget {
  const _OpenGameArena({
    required this.controller,
    required this.ready,
  });

  final WebViewController controller;
  final bool ready;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xFF0D1A14),
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          WebViewWidget(controller: controller),
          if (!ready)
            const ColoredBox(
              color: Color(0xFF0D1A14),
              child: Center(
                child: SizedBox(
                  width: 28,
                  height: 28,
                  child: CircularProgressIndicator(strokeWidth: 2.4),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Art fallback arena when the OpenGame WebView fails to load.
class _ForestArena extends StatelessWidget {
  const _ForestArena({
    required this.laneProgress,
    required this.ally,
  });

  final int laneProgress;
  final WordGuardPetDef ally;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: AppDesignTokens.isDark
                ? const <Color>[Color(0xFF1A2E24), Color(0xFF12181A)]
                : const <Color>[Color(0xFFC8E6C9), Color(0xFFE8F5E9)],
          ),
          border: Border.all(color: AppDesignTokens.borderGray),
        ),
        child: Stack(
          children: <Widget>[
            Align(
              alignment: const Alignment(0, -0.55),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.asset(
                      WordGuardAssets.bossTreeForgetPortrait,
                      width: 56,
                      height: 56,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Icon(
                        Icons.park_rounded,
                        size: 36,
                        color: AppDesignTokens.brandGreen,
                      ),
                    ),
                  ),
                  Text(
                    '词汇之门',
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 16,
                      color: AppDesignTokens.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
            Align(
              alignment: const Alignment(-0.72, 0.55),
              child: _Pedestal(
                imageAsset: WordGuardAssets.petPortrait(ally.id),
                fallbackEmoji: ally.emoji,
                label: ally.name,
                hp: '120',
                def: '35',
              ),
            ),
            Align(
              alignment: const Alignment(0.72, 0.55),
              child: _Pedestal(
                imageAsset: WordGuardAssets.enemySlimeBlurIcon,
                fallbackEmoji: '👾',
                label: '糊糊史莱姆',
                hp: '110',
                def: '30',
              ),
            ),
            for (int i = 0; i < laneProgress; i++)
              Align(
                alignment: Alignment(-0.35 + i * 0.18, 0.05 + (i % 2) * 0.08),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.asset(
                    i.isEven
                        ? WordGuardAssets.enemyBatTypoIcon
                        : WordGuardAssets.enemySlimeBlurIcon,
                    width: 36,
                    height: 36,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Text(
                      i.isEven ? '🦇' : '👾',
                      style: const TextStyle(fontSize: 28),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Pedestal extends StatelessWidget {
  const _Pedestal({
    required this.imageAsset,
    required this.fallbackEmoji,
    required this.label,
    required this.hp,
    required this.def,
  });

  final String imageAsset;
  final String fallbackEmoji;
  final String label;
  final String hp;
  final String def;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          'HP $hp  DEF $def',
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            color: AppDesignTokens.textSecondary,
          ),
        ),
        const SizedBox(height: 4),
        Container(
          width: 72,
          height: 72,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppDesignTokens.appWhite,
            borderRadius: BorderRadius.circular(18),
            boxShadow: AppDesignTokens.toyCardShadow,
          ),
          clipBehavior: Clip.antiAlias,
          child: Image.asset(
            imageAsset,
            width: 72,
            height: 72,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => Text(
              fallbackEmoji,
              style: const TextStyle(fontSize: 34),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            color: AppDesignTokens.textPrimary,
          ),
        ),
      ],
    );
  }
}

class _CompactRoundPrompt extends StatelessWidget {
  const _CompactRoundPrompt({
    required this.kind,
    required this.promptLemma,
    required this.promptGloss,
    required this.speaking,
    required this.locked,
    required this.onPlay,
  });

  final _QuizKind kind;
  final String promptLemma;
  final String promptGloss;
  final bool speaking;
  final bool locked;
  final VoidCallback onPlay;

  String get _modeLabel => switch (kind) {
        _QuizKind.listen => '听音辨词',
        _QuizKind.enToZh => '英译中',
        _QuizKind.zhToEn => '中译英',
      };

  @override
  Widget build(BuildContext context) {
    final Color hudBg = AppDesignTokens.appWhite.withValues(alpha: 0.9);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: hudBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppDesignTokens.borderGray),
        boxShadow: AppDesignTokens.toyCardShadow,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Icon(Icons.pets_rounded,
                          size: 15, color: AppDesignTokens.brandGreen),
                      const SizedBox(width: 4),
                      Text(
                        _modeLabel,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w900,
                          color: AppDesignTokens.textPrimary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: AppDesignTokens.successSoft,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '点下方选项',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: AppDesignTokens.brandGreenDark,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (kind == _QuizKind.listen)
                    Text(
                      '听发音，点下方对应英文',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppDesignTokens.textSecondary,
                      ),
                    )
                  else if (kind == _QuizKind.enToZh)
                    Text(
                      promptLemma,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                        color: AppDesignTokens.textPrimary,
                      ),
                    )
                  else
                    Text(
                      promptGloss.trim().isEmpty ? promptLemma : promptGloss,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                        color: AppDesignTokens.textPrimary,
                      ),
                    ),
                ],
              ),
            ),
            if (kind == _QuizKind.listen)
              Material(
                color: AppDesignTokens.successSoft,
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: speaking || locked ? null : onPlay,
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Icon(
                      speaking
                          ? Icons.volume_up_rounded
                          : Icons.hearing_rounded,
                      size: 24,
                      color: AppDesignTokens.brandGreen,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Answer chips under the arena (primary input; WebView tap is optional).
class _FallbackMonsterOptions extends StatelessWidget {
  const _FallbackMonsterOptions({
    required this.options,
    required this.locked,
    required this.picked,
    required this.pickedCorrect,
    required this.onPick,
  });

  final List<String> options;
  final bool locked;
  final String? picked;
  final bool pickedCorrect;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppDesignTokens.appWhite,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
        child: options.isEmpty
            ? Text(
                '词库加载中…',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppDesignTokens.textSecondary,
                ),
              )
            : Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: <Widget>[
                  for (final String opt in options)
                    _OptionChip(
                      label: opt,
                      selected: picked == opt,
                      correct: picked == opt && pickedCorrect,
                      wrong: picked == opt && !pickedCorrect,
                      onTap: locked ? null : () => onPick(opt),
                    ),
                ],
              ),
      ),
    );
  }
}

class _OptionChip extends StatelessWidget {
  const _OptionChip({
    required this.label,
    required this.selected,
    required this.correct,
    required this.wrong,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool correct;
  final bool wrong;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    Color bg = AppDesignTokens.softGray;
    Color fg = AppDesignTokens.textPrimary;
    if (correct) {
      bg = AppDesignTokens.successSoft;
      fg = AppDesignTokens.brandGreenDark;
    } else if (wrong) {
      bg = AppDesignTokens.dangerSoft;
      fg = AppDesignTokens.dangerText;
    } else if (selected) {
      bg = AppDesignTokens.selectedSurface;
    }

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              Text(
                label,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: fg,
                ),
              ),
              if (correct)
                const Positioned(
                  top: -4,
                  right: -6,
                  child: Icon(Icons.check_circle,
                      size: 16, color: AppDesignTokens.brandGreen),
                ),
            ],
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
            Icon(Icons.forest_outlined,
                size: 48, color: AppDesignTokens.textSecondary),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: AppDesignTokens.textPrimary,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => Navigator.of(context).pushReplacement(
                MaterialPageRoute<void>(
                  builder: (_) => const WordGuardPlayScreen(),
                ),
              ),
              child: const Text('重试'),
            ),
          ],
        ),
      ),
    );
  }
}
