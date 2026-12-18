import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../authentication/presentation/account_storage.dart';
import '../../daily_review/presentation/daily_review_provider.dart';
import '../domain/study_run.dart';
import '../../shared/audio/reward_preferences.dart';
import '../domain/wg_rotating_games.dart';
import '../domain/word_guard_assets.dart';
import '../domain/word_guard_collectibles.dart';
import 'fx/mochu_media.dart';
import 'game/wg_skin.dart';
import 'word_guard_collectibles_provider.dart';

/// Full-screen WebView host for a rotating mini-game (酷跑森林等).
///
/// Injects the equipped pet portrait and settles candy (daily cap) on game over.
class WgRotatingGameScreen extends ConsumerStatefulWidget {
  const WgRotatingGameScreen({required this.game, super.key});

  final WgRotatingGame game;

  @override
  ConsumerState<WgRotatingGameScreen> createState() =>
      _WgRotatingGameScreenState();
}

class _WgRotatingGameScreenState extends ConsumerState<WgRotatingGameScreen> {
  late final WebViewController _controller;
  bool _loading = true;
  String? _error;
  bool _settling = false;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(WgPalette.night)
      ..addJavaScriptChannel(
        'AcquireKupaoChannel',
        onMessageReceived: _onKupaoMessage,
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            if (!mounted) return;
            setState(() {
              _loading = false;
              _error = null;
            });
            unawaited(_injectEquippedPet());
          },
          onWebResourceError: (WebResourceError error) {
            if (error.isForMainFrame == false) return;
            if (!mounted) return;
            setState(() {
              _loading = false;
              _error = error.description.trim().isEmpty
                  ? '游戏加载失败'
                  : error.description;
            });
          },
        ),
      );
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await _controller.loadFlutterAsset(widget.game.assetHtml);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '无法打开「${widget.game.title}」';
      });
    }
  }

  int _page = 0;

  Future<void> _injectEquippedPet() async {
    final int page = ++_page;
    final bool quiet = MediaQuery.disableAnimationsOf(context) || RewardPreferences.reduced;
    if (widget.game.id == 'kupao_forest') {
      try {
        await _controller.runJavaScript(
          'window.AcquireKupao?.preferences?.($quiet,${RewardPreferences.enabled});',
        );
      } catch (_) {
        // An interrupted page can be replaced before its bridge is ready.
      }
      if (!mounted || page != _page) return;
    }
    final WordGuardPetId petId = ref
        .read(wordGuardCollectiblesProvider)
        .equippedPet;
    try {
      final ByteData data = await rootBundle.load(
        WordGuardAssets.petFull(petId),
      );
      if (!mounted || page != _page) return;
      final String b64 = base64Encode(data.buffer.asUint8List());
      await _controller.runJavaScript(
        "window.AcquireKupao && AcquireKupao.setHeroDataUrl("
        "'data:image/webp;base64,$b64');",
      );
    } catch (_) {
      // The web game has a built-in fallback.
    }
    if (quiet || !mounted || page != _page) return;
    try {
      final String script = await rootBundle.loadString(
        'assets/webview/kupao_forest/pet_motion.js',
      );
      if (!mounted || page != _page) return;
      await _controller.runJavaScript(script);
    } catch (_) {
      return;
    }
    for (final String clip in [
      'idle',
      'attack',
      'hurt',
      'love',
      if (widget.game.id == 'kupao_forest') ...['eat', 'sleep'],
    ]) {
      if (!mounted || page != _page) return;
      final String id = clip == 'idle' ? petId.name : '${petId.name}_$clip';
      try {
        final String data = base64Encode(
          await (await ForestMedia.shared.load(id)).readAsBytes(),
        );
        if (!mounted || page != _page) return;
        await _controller.runJavaScript(
          "window.AcquireKupao?.setPetSheet?.('$clip','data:image/webp;base64,$data');",
        );
      } catch (_) {
        // Keep playing while offline or when an individual clip is unavailable.
      }
    }
  }

  bool _starting = false;
  bool _paidRun = false;
  Future<void> _startRun() async {
    if (_starting || _paidRun || widget.game.id != 'kupao_forest') return;
    _starting = true;
    final account = ref.read(studyAccountProvider);
    final store = StudyRuns(account);
    bool spent = false;
    try {
      final words = runWords(
        ref.read(reviewSourcesProvider),
        ref.read(dailyReviewProvider).records,
        DateTime.now(),
      );
      if (store.remaining == 0 || words.isEmpty) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                store.remaining == 0
                    ? '上完一节语法课或背完一组单词，获得一次跑酷机会'
                    : '今天还没有可用的单词，先去背词吧。机会已保留',
              ),
            ),
          );
        return;
      }
      spent = await store.spend();
      if (!spent || !mounted || ref.read(studyAccountProvider) != account)
        return;
      final ok = await _controller.runJavaScriptReturningResult(
        'window.AcquireKupao.authorize(${jsonEncode(words)})',
      );
      _paidRun = ok == true || ok.toString() == 'true';
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('暂时无法开跑，请重试')));
    } finally {
      if (!_paidRun) {
        if (spent) await store.refund();
        if (mounted)
          await _controller.runJavaScript('window.AcquireKupao?.authorize([])');
      }
      _starting = false;
    }
  }

  void _onKupaoMessage(JavaScriptMessage message) {
    unawaited(_settleFromMessage(message.message));
  }

  Future<void> _settleFromMessage(String raw) async {
    if (_settling || !mounted) return;
    Map<String, dynamic> json;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      json = Map<String, dynamic>.from(decoded);
    } catch (_) {
      return;
    }
    if (json['type'] == 'requestRun') {
      await _startRun();
      return;
    }
    if (json['type'] != 'over' || !_paidRun) return;
    _paidRun = false;
    final int layers = (json['layer'] as num?)?.toInt() ?? 0;
    _settling = true;
    try {
      final result = await ref
          .read(wordGuardCollectiblesProvider.notifier)
          .onRotatingGameClear(layers: layers, gameId: widget.game.id);
      if (mounted && widget.game.id == 'kupao_forest') {
        final summary =
            '入账  糖果 +${result.candyDelta}   碎片 +${result.shardDelta}';
        await _controller.runJavaScript(
          'window.AcquireKupao?.settled?.(${jsonEncode(summary)});',
        );
      }
    } finally {
      _settling = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: WgPalette.night,
      body: SafeArea(
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            if (_error == null) WebViewWidget(controller: _controller),
            if (_loading)
              const Center(
                child: CircularProgressIndicator(color: WgPalette.leaf),
              ),
            if (_error != null)
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: () => unawaited(_load()),
                        style: FilledButton.styleFrom(
                          backgroundColor: WgPalette.leaf,
                          foregroundColor: Colors.white,
                        ),
                        child: const Text('重试'),
                      ),
                    ],
                  ),
                ),
              ),
            Positioned(
              top: 6,
              left: 10,
              child: Material(
                color: Colors.black.withValues(alpha: 0.4),
                shape: const CircleBorder(),
                child: IconButton(
                  tooltip: '返回',
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.close_rounded, color: Colors.white),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
