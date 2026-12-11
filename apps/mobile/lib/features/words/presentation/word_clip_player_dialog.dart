import 'dart:async';

import 'package:flutter/material.dart';

import '../../player/presentation/video_playback_guard.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fsrs/fsrs.dart' as fsrs;
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../daily_review/domain/daily_review.dart';
import '../../daily_review/domain/memory_item.dart';
import '../../daily_review/presentation/daily_review_provider.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../sync/data/acquire_api_client.dart';
import '../domain/vocab_entry.dart';
import '../domain/word_clip.dart';
import '../domain/word_review_settings.dart';
import 'word_book_provider.dart';

/// PRD 5.3 centered 16:9 clip player with subtitle highlight + strategy A FSRS.
Future<void> showWordClipPlayerDialog(
  BuildContext context, {
  required WordClipHit clip,
  required String word,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (BuildContext context) => WordClipPlayerDialog(
      clip: clip,
      word: word,
    ),
  );
}

class WordClipPlayerDialog extends ConsumerStatefulWidget {
  const WordClipPlayerDialog({
    required this.clip,
    required this.word,
    super.key,
  });

  final WordClipHit clip;
  final String word;

  @override
  ConsumerState<WordClipPlayerDialog> createState() =>
      _WordClipPlayerDialogState();
}

class _WordClipPlayerDialogState extends ConsumerState<WordClipPlayerDialog> {
  Player? _player;
  VideoController? _controller;
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<bool>? _playingSub;
  bool _degraded = false;
  bool _completed = false;
  /// True after first complete→FSRS path ran (strategy A: no re-score on replay).
  bool _fsrsHandled = false;
  bool _loading = true;
  bool _seeking = false;
  bool _playing = false;
  bool _loop = true;
  bool _loopRestarting = false;
  String? _error;
  double _rate = 1.0;
  /// Position within [clipStart, clipEnd], seconds.
  double _posSec = 0;
  Offset _offset = Offset.zero;

  double get _clipStart => widget.clip.clipStart;
  double get _clipEnd =>
      widget.clip.clipEnd > widget.clip.clipStart
          ? widget.clip.clipEnd
          : widget.clip.clipStart + 7.0;

  @override
  void initState() {
    super.initState();
    _posSec = _clipStart;
    unawaited(_open());
  }

  Future<void> _open() async {
    final String src = widget.clip.mediaSource;
    if (src.isEmpty) {
      if (!mounted) return;
      setState(() {
        _degraded = true;
        _loading = false;
      });
      return;
    }
    try {
      final Player player = Player();
      VideoPlaybackGuard.instance.attach(player);
      final VideoController controller = VideoController(player);
      await player.open(Media(src), play: false);
      final Duration start = Duration(
        milliseconds: (_clipStart * 1000).round(),
      );
      final Duration end = Duration(
        milliseconds: (_clipEnd * 1000).round(),
      );
      await player.seek(start);
      await player.setRate(_rate);
      await player.play();
      _playingSub = player.stream.playing.listen((bool playing) {
        if (!mounted) return;
        if (_playing != playing) setState(() => _playing = playing);
      });
      _posSub = player.stream.position.listen((Duration pos) {
        if (!mounted) return;
        final double sec = pos.inMilliseconds / 1000.0;
        if (!_seeking) {
          final double clamped = sec.clamp(_clipStart, _clipEnd);
          if ((clamped - _posSec).abs() > 0.05) {
            setState(() => _posSec = clamped);
          }
        }
        if (pos >= end) {
          if (!_completed) {
            _completed = true;
            unawaited(_onComplete());
          }
          if (_loop) {
            if (!_loopRestarting) {
              _loopRestarting = true;
              unawaited(_replay().whenComplete(() {
                _loopRestarting = false;
              }));
            }
          } else {
            unawaited(player.pause());
            if (mounted) setState(() {});
          }
        }
      });
      if (!mounted) {
        await player.dispose();
        return;
      }
      setState(() {
        _player = player;
        _controller = controller;
        _loading = false;
        _playing = true;
        _posSec = _clipStart;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _degraded = true;
        _loading = false;
        _error = '视频加载失败，已降级为字幕文本';
      });
    }
  }

  Future<void> _onComplete() async {
    if (_degraded) return;
    // Always report view (replay counts); FSRS only once (strategy A).
    bool first = !_fsrsHandled;
    try {
      final Map<String, dynamic> res =
          await ref.read(acquireApiClientProvider).reportWordClipView(
                word: widget.word,
                videoId: widget.clip.videoId,
                clipStart: widget.clip.clipStart,
                clipEnd: widget.clip.clipEnd,
                isComplete: true,
              );
      if (_fsrsHandled) {
        first = false;
      } else {
        first = res['is_first_fsrs'] == true;
      }
    } catch (_) {
      // Offline: apply local FSRS only on first complete of this dialog.
      first = !_fsrsHandled;
    }
    if (first && !_fsrsHandled) {
      _fsrsHandled = true;
      await _applyLocalFsrs();
    } else {
      _fsrsHandled = true;
    }
    if (mounted) setState(() {});
  }

  Future<void> _applyLocalFsrs() async {
    final String lemma = normalizeWord(widget.word);
    if (lemma.isEmpty) return;
    try {
      await ref.read(dailyReviewProvider.notifier).ingestMemoryItem(
            MemoryItem(
              key: vocabFsrsKey(lemma, WordPracticeMode.recognize),
              kind: ReviewKind.word,
              question: lemma,
              answer: lemma,
              english: lemma,
              chinese: '',
              sourceLabel: '影视语境 · ${widget.clip.videoTitle}',
              origin: 'video_context_study',
            ),
            markLearned: true,
            softGrade: fsrs.Rating.good,
          );
    } catch (_) {
      try {
        ref.read(wordBookProvider.notifier).toggleFavorite(lemma);
        ref.read(wordBookProvider.notifier).enrollForReview(lemma);
      } catch (_) {}
    }
  }

  Future<void> _seekWithinClip(double seconds) async {
    final Player? player = _player;
    if (player == null || _degraded) return;
    final double target = seconds.clamp(_clipStart, _clipEnd);
    setState(() {
      _seeking = true;
      _posSec = target;
    });
    await player.seek(
      Duration(milliseconds: (target * 1000).round()),
    );
    if (!mounted) return;
    setState(() => _seeking = false);
  }

  Future<void> _replay() async {
    final Player? player = _player;
    if (player == null || _degraded) return;
    // Replay restarts playback UI; does not clear FSRS handled flag.
    _completed = false;
    final Duration start = Duration(
      milliseconds: (_clipStart * 1000).round(),
    );
    setState(() => _posSec = _clipStart);
    await player.seek(start);
    await player.play();
    if (mounted) setState(() {});
  }

  Future<void> _togglePlay() async {
    final Player? player = _player;
    if (player == null || _degraded) return;
    if (_playing) {
      await player.pause();
    } else {
      if (_posSec >= _clipEnd - 0.05) {
        await _replay();
      } else {
        await player.play();
      }
    }
  }

  String _fmt(double sec) {
    final int total = sec.round().clamp(0, 24 * 3600);
    final int m = total ~/ 60;
    final int s = total % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    unawaited(_posSub?.cancel());
    unawaited(_playingSub?.cancel());
    final Player? player = _player;
    _player = null;
    if (player != null) {
      VideoPlaybackGuard.instance.detach(player);
      unawaited(player.dispose());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final WordClipHit clip = widget.clip;
    final Size size = MediaQuery.sizeOf(context);
    final double width = (size.width * 0.92).clamp(280.0, 520.0);
    final double videoH = width * 9 / 16;
    final String lemma = widget.word.trim().isEmpty
        ? clip.targetWord
        : widget.word.trim();
    final String sourceLine = <String>[
      if (clip.videoTitle.trim().isNotEmpty) clip.videoTitle.trim(),
      if (clip.sourceType.trim().isNotEmpty) clip.sourceType.trim(),
      if (clip.cefr.trim().isNotEmpty) clip.cefr.trim(),
    ].join(' · ');

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: Transform.translate(
        offset: _offset,
        child: GestureDetector(
          onPanUpdate: (DragUpdateDetails d) {
            setState(() => _offset += d.delta);
          },
          child: Material(
            color: AppDesignTokens.appWhite,
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: SizedBox(
              width: width,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 6, 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                lemma.isEmpty ? clip.videoTitle : lemma,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w900,
                                  color: AppDesignTokens.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                clip.videoTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppDesignTokens.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.of(context).pop(),
                          icon: Icon(
                            Icons.close,
                            color: AppDesignTokens.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    height: videoH,
                    child: ColoredBox(
                      color: AppDesignTokens.isDark
                          ? const Color(0xFF0B0D12)
                          : const Color(0xFF12141A),
                      child: Stack(
                        fit: StackFit.expand,
                        children: <Widget>[
                          if (_loading)
                            Center(
                              child: CircularProgressIndicator(
                                color: AppDesignTokens.brandGreen,
                                strokeWidth: 2.5,
                              ),
                            )
                          else if (_degraded || _controller == null)
                            _StaticClipPane(
                              clip: clip,
                              error: _error,
                              emptyUrl: !clip.hasStream,
                            )
                          else
                            PauseVideoWhenHidden(
                              child: Video(controller: _controller!),
                            ),
                          if (!_loading && !_degraded)
                            Positioned(
                              left: 10,
                              top: 10,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: _playing
                                      ? AppDesignTokens.brandGreen
                                      : const Color(0xCC000000),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  _playing ? '播放中' : '已暂停',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: AppDesignTokens.onAccent,
                                  ),
                                ),
                              ),
                            ),
                          if (!_loading && !_degraded)
                            Positioned(
                              left: 12,
                              right: 12,
                              bottom: 10,
                              child: Text(
                                clip.targetSentence.isEmpty
                                    ? lemma
                                    : clip.targetSentence,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Color(0xFFF8FAFC),
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  shadows: <Shadow>[
                                    Shadow(
                                      blurRadius: 8,
                                      color: Color(0xE6000000),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (!_degraded && !_loading)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                      child: Row(
                        children: <Widget>[
                          Text(
                            '${_fmt(_posSec)} / ${_fmt(_clipEnd)}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: AppDesignTokens.textSecondary,
                            ),
                          ),
                          Expanded(
                            child: SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                trackHeight: 3,
                                thumbShape: const RoundSliderThumbShape(
                                  enabledThumbRadius: 7,
                                ),
                                overlayShape: const RoundSliderOverlayShape(
                                  overlayRadius: 14,
                                ),
                              ),
                              child: Slider(
                                min: _clipStart,
                                max: _clipEnd,
                                value: _posSec.clamp(_clipStart, _clipEnd),
                                onChanged: (double v) {
                                  setState(() {
                                    _seeking = true;
                                    _posSec = v;
                                  });
                                },
                                onChangeEnd: (double v) {
                                  unawaited(_seekWithinClip(v));
                                },
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 2, 8, 0),
                    child: Row(
                      children: <Widget>[
                        IconButton(
                          tooltip: _playing ? '暂停' : '播放',
                          onPressed: _degraded ? null : _togglePlay,
                          icon: Icon(
                            _playing
                                ? Icons.pause_circle_filled_rounded
                                : Icons.play_circle_filled_rounded,
                            color: AppDesignTokens.brandGreen,
                          ),
                        ),
                        IconButton(
                          tooltip: '重播',
                          onPressed: _degraded ? null : _replay,
                          icon: Icon(
                            Icons.replay_rounded,
                            color: AppDesignTokens.textSecondary,
                          ),
                        ),
                        FilterChip(
                          label: const Text('循环'),
                          selected: _loop,
                          onSelected: _degraded
                              ? null
                              : (bool v) => setState(() => _loop = v),
                          selectedColor: AppDesignTokens.successSoft,
                          checkmarkColor: AppDesignTokens.brandGreen,
                          labelStyle: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: AppDesignTokens.textPrimary,
                            fontSize: 12,
                          ),
                        ),
                        const Spacer(),
                        for (final double r in <double>[0.75, 1.0, 1.25])
                          Padding(
                            padding: const EdgeInsets.only(left: 4),
                            child: ChoiceChip(
                              label: Text('${r}x'),
                              selected: (_rate - r).abs() < 0.01,
                              onSelected: _degraded
                                  ? null
                                  : (_) async {
                                      setState(() => _rate = r);
                                      await _player?.setRate(r);
                                    },
                            ),
                          ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
                    child: _SubtitleBlock(clip: clip),
                  ),
                  if (sourceLine.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 4),
                      child: Row(
                        children: <Widget>[
                          Icon(
                            Icons.menu_book_outlined,
                            size: 14,
                            color: AppDesignTokens.textSecondary,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '来源：$sourceLine',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                color: AppDesignTokens.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (_completed || _fsrsHandled)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                      child: Text(
                        _degraded ? '已查看语境（静态）' : '已加入复习 · FSRS 已记录',
                        style: TextStyle(
                          color: AppDesignTokens.brandGreen,
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                      ),
                    )
                  else
                    const SizedBox(height: 8),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Empty `video_url` / load failure: keep context readable in the 16:9 pane.
class _StaticClipPane extends StatelessWidget {
  const _StaticClipPane({
    required this.clip,
    this.error,
    this.emptyUrl = false,
  });

  final WordClipHit clip;
  final String? error;
  final bool emptyUrl;

  @override
  Widget build(BuildContext context) {
    const Color onPane = Color(0xFFF3F4F6);
    const Color onPaneMuted = Color(0xFF9AA0AE);
    final String banner = error ??
        (emptyUrl
            ? '暂无教学视频文件 · 仅显示语境字幕（不计入 FSRS）'
            : '暂无画面 · 静态语境（不计入 FSRS）');
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Icon(
            emptyUrl ? Icons.videocam_off_outlined : Icons.subtitles_off_outlined,
            color: onPaneMuted,
            size: 28,
          ),
          const SizedBox(height: 10),
          Text(
            banner,
            textAlign: TextAlign.center,
            style: const TextStyle(color: onPaneMuted, fontSize: 12, height: 1.35),
          ),
          const SizedBox(height: 14),
          if (clip.before.trim().isNotEmpty)
            Text(
              clip.before,
              textAlign: TextAlign.center,
              style: const TextStyle(color: onPaneMuted, height: 1.35),
            ),
          const SizedBox(height: 8),
          Text(
            clip.targetSentence.isEmpty
                ? widgetWordFallback(clip)
                : clip.targetSentence,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: onPane,
              fontSize: 17,
              fontWeight: FontWeight.w700,
              height: 1.4,
            ),
          ),
          if (clip.after.trim().isNotEmpty) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              clip.after,
              textAlign: TextAlign.center,
              style: const TextStyle(color: onPaneMuted, height: 1.35),
            ),
          ],
        ],
      ),
    );
  }

  static String widgetWordFallback(WordClipHit clip) =>
      clip.targetWord.isEmpty ? '（无例句文本）' : clip.targetWord;
}

class _SubtitleBlock extends StatelessWidget {
  const _SubtitleBlock({required this.clip});
  final WordClipHit clip;

  @override
  Widget build(BuildContext context) {
    final TextStyle muted = TextStyle(
      color: AppDesignTokens.textSecondary,
      height: 1.4,
      fontSize: 13,
    );
    final TextStyle body = TextStyle(
      color: AppDesignTokens.textPrimary,
      height: 1.45,
      fontSize: 15,
      fontWeight: FontWeight.w600,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (clip.before.trim().isNotEmpty) Text(clip.before, style: muted),
        const SizedBox(height: 6),
        Text.rich(
          TextSpan(
            style: body,
            children: <InlineSpan>[
              TextSpan(text: clip.targetPrefix),
              TextSpan(
                text: clip.targetWord.isEmpty
                    ? clip.targetSentence
                    : clip.targetWord,
                style: body.copyWith(
                  color: AppDesignTokens.brandTeal,
                  backgroundColor: const Color(0x3322C55E),
                  fontWeight: FontWeight.w900,
                ),
              ),
              TextSpan(
                text: clip.targetWord.isEmpty ? '' : clip.targetSuffix,
              ),
            ],
          ),
        ),
        if (clip.after.trim().isNotEmpty) ...<Widget>[
          const SizedBox(height: 6),
          Text(clip.after, style: muted),
        ],
        if (clip.cefr.isNotEmpty) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            '${clip.cefr} · ${clip.sourceType}',
            style: muted.copyWith(fontSize: 11),
          ),
        ],
      ],
    );
  }
}
