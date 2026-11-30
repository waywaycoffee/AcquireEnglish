import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fsrs/fsrs.dart' as fsrs;
import 'package:webview_flutter/webview_flutter.dart';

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
    this.miniMode = false,
    super.key,
  });

  final List<WordGuardCard>? forcedDeck;
  final String bookTitle;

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
    with SingleTickerProviderStateMixin {
  final Random _rng = Random();
  late final Ticker _ticker;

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
  bool _finished = false;
  bool _speaking = false;
  bool _picking = false;
  String? _picked;
  bool _pickedCorrect = false;
  _QuizKind _quizKind = _QuizKind.listen;

  WebViewController? _arenaController;
  bool _arenaReady = false;
  bool _useWebArena = true;
  bool _hostEnabled = false;
  int _arenaWave = 1;
  int _arenaKills = 0;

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

  /// Map Flutter barrier 0–100 → OpenGame health ~0–10.
  int get _gameHealth =>
      ((_barrier / WordGuardPlayScreen.barrierMax) * 10).round().clamp(0, 10);

  @override
  void initState() {
    super.initState();
    _initArenaWebView();
    unawaited(_bootstrap());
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
      _applyCombatFromBag();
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
    _applyCombatFromBag();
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
    if (_arenaReady && _hostEnabled) {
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
    switch (_quizKind) {
      case _QuizKind.listen:
      case _QuizKind.zhToEn:
        _options = _buildLemmaOptions(card.lemma);
      case _QuizKind.enToZh:
        _options = _buildMeaningOptions(card);
    }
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
            m.card.lemma,
            recordedUrl: m.card.audioUrl.isEmpty ? null : m.card.audioUrl,
            forceCloud: true,
          );
    } catch (_) {}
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

    await Future<void>.delayed(const Duration(milliseconds: 380));
    if (!mounted || _finished) return;
    setState(() {
      _picking = false;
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
                    Positioned.fill(
                      child: _useWebArena && _arenaController != null
                          ? _OpenGameArena(
                              controller: _arenaController!,
                              ready: _arenaReady,
                            )
                          : _ForestArena(
                              laneProgress: _laneProgress,
                              ally: petDef(
                                ref.watch(wordGuardCollectiblesProvider).equippedPet,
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
                          padding: const EdgeInsets.fromLTRB(10, 4, 10, 0),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              _HudBar(
                                barrier: _barrier,
                                barrierMax: WordGuardPlayScreen.barrierMax,
                                index: _index,
                                total: _deck.length,
                                wave: _arenaWave,
                                kills: _arenaKills,
                                shields: ref
                                    .watch(wordGuardCollectiblesProvider)
                                    .itemCount(WordGuardItemId.shieldCharm),
                              ),
                              const SizedBox(height: 6),
                              _CompactRoundPrompt(
                                kind: _quizKind,
                                promptLemma: _current?.lemma ?? '',
                                promptGloss: _current?.gloss ?? '',
                                speaking: _speaking,
                                locked: _answering,
                                onPlay: () => unawaited(_speakCurrent()),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (!_useWebArena)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: SafeArea(
                          top: false,
                          child: _FallbackMonsterOptions(
                            options: _options,
                            locked: _answering,
                            picked: _picked,
                            pickedCorrect: _pickedCorrect,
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
    required this.wave,
    required this.kills,
    required this.shields,
  });

  final int barrier;
  final int barrierMax;
  final int cleared;
  final int total;
  final int wave;
  final int kills;
  final int shields;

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
                  Text(
                    '$barrier/$barrierMax · 词 ${index + 1}/$total',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppDesignTokens.textSecondary,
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
                          '点中正确的怪物',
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
                      '听发音，点对应英文怪',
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

/// When WebView fails, keep a slim answer row (canvas still primary).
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
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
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
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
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
