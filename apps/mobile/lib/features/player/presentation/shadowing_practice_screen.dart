import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';
import '../domain/pronunciation_assessment.dart';
import 'player_mock_state.dart';
import 'pronunciation_target_selection.dart';
import 'widgets/study_shadowing_tab.dart';

enum ShadowingPracticeMode { shadowing, dubbing }

/// Near-fullscreen 跟读 / 配音 practice page (design exports video-shadowing 03–05).
///
/// Opened from player 「录评」 or subtitle-row mic — keeps the player subtitle
/// list clean by hosting recording, scores, waveforms, and dub controls here.
class ShadowingPracticeScreen extends ConsumerStatefulWidget {
  const ShadowingPracticeScreen({
    required this.lines,
    required this.initialLineIndex,
    required this.episodeId,
    this.videoSource,
    this.initialMode = ShadowingPracticeMode.shadowing,
    this.resolveAssessment,
    this.onReplaySentence,
    this.onDubPlaybackRequested,
    this.onExportShareRequested,
    this.onPracticeCompleted,
    this.onScoreForReview,
    this.onOpenFullDialog,
    this.dubRangeStartMs,
    this.dubRangeEndMs,
    this.dubRangeLabel,
    this.onAdjustDubRange,
    this.pauseAtSentenceEnd = true,
    this.onTogglePauseAtSentenceEnd,
    super.key,
  });

  final List<PlayerSubtitleLine> lines;
  final int initialLineIndex;
  final String episodeId;
  final String? videoSource;
  final ShadowingPracticeMode initialMode;
  final PronunciationTargetSelection Function(int index)? resolveAssessment;
  final void Function(int index)? onReplaySentence;
  final Future<void> Function({
    required int startMs,
    required int endMs,
    required String userWavPath,
    bool continuous,
  })?
  onDubPlaybackRequested;
  final Future<void> Function({required bool fullEpisode})?
  onExportShareRequested;
  final VoidCallback? onPracticeCompleted;
  final void Function(PlayerSubtitleLine line, int scorePercent)?
  onScoreForReview;
  final void Function(PronunciationAssessmentTarget target)? onOpenFullDialog;
  final int? dubRangeStartMs;
  final int? dubRangeEndMs;
  final String? dubRangeLabel;
  final Future<void> Function()? onAdjustDubRange;
  final bool pauseAtSentenceEnd;
  final VoidCallback? onTogglePauseAtSentenceEnd;

  static Future<void> open(
    BuildContext context, {
    required List<PlayerSubtitleLine> lines,
    required int initialLineIndex,
    required String episodeId,
    String? videoSource,
    ShadowingPracticeMode initialMode = ShadowingPracticeMode.shadowing,
    PronunciationTargetSelection Function(int index)? resolveAssessment,
    void Function(int index)? onReplaySentence,
    Future<void> Function({
      required int startMs,
      required int endMs,
      required String userWavPath,
      bool continuous,
    })?
    onDubPlaybackRequested,
    Future<void> Function({required bool fullEpisode})? onExportShareRequested,
    VoidCallback? onPracticeCompleted,
    void Function(PlayerSubtitleLine line, int scorePercent)? onScoreForReview,
    void Function(PronunciationAssessmentTarget target)? onOpenFullDialog,
    int? dubRangeStartMs,
    int? dubRangeEndMs,
    String? dubRangeLabel,
    Future<void> Function()? onAdjustDubRange,
    bool pauseAtSentenceEnd = true,
    VoidCallback? onTogglePauseAtSentenceEnd,
  }) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (BuildContext context) => ShadowingPracticeScreen(
          lines: lines,
          initialLineIndex: initialLineIndex,
          episodeId: episodeId,
          videoSource: videoSource,
          initialMode: initialMode,
          resolveAssessment: resolveAssessment,
          onReplaySentence: onReplaySentence,
          onDubPlaybackRequested: onDubPlaybackRequested,
          onExportShareRequested: onExportShareRequested,
          onPracticeCompleted: onPracticeCompleted,
          onScoreForReview: onScoreForReview,
          onOpenFullDialog: onOpenFullDialog,
          dubRangeStartMs: dubRangeStartMs,
          dubRangeEndMs: dubRangeEndMs,
          dubRangeLabel: dubRangeLabel,
          onAdjustDubRange: onAdjustDubRange,
          pauseAtSentenceEnd: pauseAtSentenceEnd,
          onTogglePauseAtSentenceEnd: onTogglePauseAtSentenceEnd,
        ),
      ),
    );
  }

  @override
  ConsumerState<ShadowingPracticeScreen> createState() =>
      _ShadowingPracticeScreenState();
}

class _ShadowingPracticeScreenState
    extends ConsumerState<ShadowingPracticeScreen> {
  late int _lineIndex;
  late ShadowingPracticeMode _mode;
  late bool _pauseAtSentenceEnd;

  @override
  void initState() {
    super.initState();
    _lineIndex = widget.initialLineIndex.clamp(
      0,
      widget.lines.isEmpty ? 0 : widget.lines.length - 1,
    );
    _mode = widget.initialMode;
    _pauseAtSentenceEnd = widget.pauseAtSentenceEnd;
  }

  bool get _hasLines => widget.lines.isNotEmpty;

  PlayerSubtitleLine get _line => _hasLines
      ? widget.lines[_lineIndex.clamp(0, widget.lines.length - 1)]
      : const PlayerSubtitleLine(
          startTime: '0:00',
          startMs: 0,
          endMs: 0,
          english: '',
          chinese: '',
        );

  PronunciationTargetSelection _selectionFor(int index) {
    final PronunciationTargetSelection Function(int index)? resolver =
        widget.resolveAssessment;
    if (resolver != null) {
      return resolver(index);
    }
    return const PronunciationTargetSelection.unavailable('当前句暂不可跟读');
  }

  int get _dubbableInRange {
    final int? start = widget.dubRangeStartMs;
    final int? end = widget.dubRangeEndMs;
    if (start == null || end == null || end <= start) {
      return widget.lines
          .where(
            (PlayerSubtitleLine l) =>
                l.english.trim().isNotEmpty &&
                RegExp('[A-Za-z]').hasMatch(l.english),
          )
          .length;
    }
    return widget.lines
        .where(
          (PlayerSubtitleLine l) =>
              l.endMs > start &&
              l.startMs < end &&
              l.english.trim().isNotEmpty &&
              RegExp('[A-Za-z]').hasMatch(l.english),
        )
        .length;
  }

  void _goPrev() {
    if (!_hasLines || _lineIndex <= 0) return;
    setState(() => _lineIndex -= 1);
  }

  void _goNext() {
    if (!_hasLines || _lineIndex >= widget.lines.length - 1) return;
    setState(() => _lineIndex += 1);
  }

  String _formatMs(int ms) {
    final int totalSec = (ms / 1000).floor();
    final int m = totalSec ~/ 60;
    final int s = totalSec % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final PronunciationTargetSelection selection = _hasLines
        ? _selectionFor(_lineIndex)
        : const PronunciationTargetSelection.unavailable('当前没有可跟读的字幕');
    final bool dubbing = _mode == ShadowingPracticeMode.dubbing;
    final Color accent = dubbing
        ? AppDesignTokens.navAccent
        : AppDesignTokens.brandGreen;

    return Scaffold(
      backgroundColor: AppDesignTokens.softWhite,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 12, 0),
              child: Row(
                children: <Widget>[
                  TextButton.icon(
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: Icon(
                      Icons.chevron_left_rounded,
                      color: AppDesignTokens.textSecondary,
                    ),
                    label: Text(
                      '返回播放',
                      style: TextStyle(
                        color: AppDesignTokens.textSecondary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      dubbing ? '配音' : '跟读',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: AppDesignTokens.textPrimary,
                        fontWeight: FontWeight.w900,
                        fontSize: 17,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 88,
                    child: Text(
                      _hasLines ? '第 ${_lineIndex + 1} 句' : '—',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        color: dubbing
                            ? AppDesignTokens.navAccent
                            : AppDesignTokens.textSecondary,
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: AppDesignTokens.softGray,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: _ModeChip(
                          label: '跟读',
                          selected: !dubbing,
                          selectedColor: AppDesignTokens.brandGreen,
                          onTap: () => setState(
                            () => _mode = ShadowingPracticeMode.shadowing,
                          ),
                        ),
                      ),
                      Expanded(
                        child: _ModeChip(
                          label: '配音',
                          selected: dubbing,
                          selectedColor: AppDesignTokens.navAccent,
                          onTap: () => setState(
                            () => _mode = ShadowingPracticeMode.dubbing,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (dubbing)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Material(
                  color: AppDesignTokens.navAccentSoft,
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: widget.onAdjustDubRange == null
                        ? null
                        : () => unawaited(widget.onAdjustDubRange!()),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            widget.dubRangeStartMs != null &&
                                    widget.dubRangeEndMs != null
                                ? '趣配音区间  ${_formatMs(widget.dubRangeStartMs!)} – ${_formatMs(widget.dubRangeEndMs!)}'
                                : (widget.dubRangeLabel?.trim().isNotEmpty ==
                                          true
                                      ? '趣配音区间  ${widget.dubRangeLabel}'
                                      : '趣配音区间未设 · 点此设 A–B'),
                            style: TextStyle(
                              color: AppDesignTokens.textPrimary,
                              fontWeight: FontWeight.w800,
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '区间内 $_dubbableInRange 句 · 改 A–B',
                            style: TextStyle(
                              color: AppDesignTokens.textSecondary,
                              fontWeight: FontWeight.w600,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            Expanded(
              child: StudyShadowingTab(
                key: ValueKey<String>(
                  'practice-$_lineIndex-${_line.startMs}-${_mode.name}',
                ),
                dedicatedPage: true,
                dubbingMode: dubbing,
                pageAccent: accent,
                line: _line,
                hasLine: _hasLines,
                assessmentTarget: selection.target,
                unavailableReason: selection.unavailableReason,
                pauseAtSentenceEnd: _pauseAtSentenceEnd,
                onTogglePauseAtSentenceEnd: () {
                  setState(() => _pauseAtSentenceEnd = !_pauseAtSentenceEnd);
                  widget.onTogglePauseAtSentenceEnd?.call();
                },
                onPreviousSentence: _hasLines && _lineIndex > 0 ? _goPrev : null,
                onNextSentence: _hasLines && _lineIndex < widget.lines.length - 1
                    ? _goNext
                    : null,
                onReplaySentence: () =>
                    widget.onReplaySentence?.call(_lineIndex),
                episodeId: widget.episodeId,
                videoSource: widget.videoSource,
                onOpenFullDialog: selection.target == null
                    ? null
                    : () => widget.onOpenFullDialog?.call(selection.target!),
                onDubPlaybackRequested: widget.onDubPlaybackRequested,
                onExportShareRequested: widget.onExportShareRequested,
                onPracticeCompleted: widget.onPracticeCompleted,
                onScoreForReview: widget.onScoreForReview,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModeChip extends StatelessWidget {
  const _ModeChip({
    required this.label,
    required this.selected,
    required this.selectedColor,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color selectedColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? selectedColor : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          height: 36,
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 13,
                color: selected
                    ? AppDesignTokens.onAccent
                    : AppDesignTokens.textSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
