import 'dart:async';
import 'package:flutter/foundation.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart'
    show RenderAbstractViewport, RevealedOffset, SelectedContent;
import 'package:flutter/services.dart';

import '../../../daily_review/data/word_encounter_store.dart';
import '../../../line_lesson/line_lesson_catalog.dart';
import '../../../line_lesson/line_lesson_sheet.dart';
import '../../../shared/domain/subtitle_letter_case.dart';
import '../../../shared/presentation/pad/app_design_tokens.dart';
import '../../../shared/presentation/perf/frame_jank_meter.dart';
import '../../../shared/presentation/word_lookup_popup.dart';
import 'ai_grammar_analysis_sheet.dart';
import '../../../words/presentation/word_book_provider.dart' show normalizeWord;
import '../player_mock_state.dart';
import '../subtitle_display_mode.dart';
import '../subtitle_language_sanitize.dart';
import 'study_shell_tokens.dart';
import 'sentence_recording_button.dart';
import 'subtitle_chunk_highlight.dart';
import 'subtitle_vocabulary_highlight.dart';
import 'subtitle_word_highlight_style.dart';

const double _activeEnglishFontSize = 20;
const double _inactiveEnglishFontSize = 17;
const double _activeChineseFontSize = 13.5;
const double _inactiveChineseFontSize = 12.5;

class PlayerSubtitleList extends StatefulWidget {
  const PlayerSubtitleList({
    required this.lines,
    required this.activeIndex,
    this.timelineFollowEpoch = 0,
    this.locateEpoch = 0,
    required this.subtitleMode,
    this.subtitleLetterCase = '保留原样',
    this.showCurrentOnly = false,
    required this.currentWordIndex,
    this.wordHighlight,
    required this.fontScale,
    required this.highlightWords,
    this.subtitleWordHighlightStyle = '绿色填充',
    this.subtitleWordHighlightBorderWidth = 2.5,
    this.savedVocabularyWords = const <String>{},
    this.learnedVocabularyWords = const <String>{},
    this.keyVocabularyWords = const <String>{},
    this.chunkHighlighter,
    this.enabledChunkKinds,
    this.onToggleChunkKind,
    this.showInlineToolbarActions = true,
    required this.onTapLine,
    required this.onCollectWord,
    this.onCollectWordAtTime,
    this.onFavoriteWord,
    required this.onBookmarkLine,
    this.isLineBookmarked,
    required this.onLoopFromLine,
    required this.onDictationLine,
    required this.onPracticeLine,
    required this.onAiExplain,
    this.onResegment,
    this.loopingLineIndex,
    this.isPlaying = false,
    this.onTogglePlaying,
    this.episodeId,
    this.onPronounce,
    this.onAssessLine,
    this.pronunciationUnavailableReasonForLine,
    this.showAiGenerateSubtitles = false,
    this.emptySubtitleHardsubHint = false,
    this.embeddedSoftTrackCount = 0,
    this.generatingAiSubtitles = false,
    this.aiSubtitleProgressValue,
    this.aiSubtitleProgressText,
    this.aiSubtitlePreviewText,
    this.aiSubtitleErrorText,
    this.onGenerateAiSubtitles,
    this.onRegenerateAiSubtitles,
    this.onResetEpisodeSubtitles,
    this.onRerecognizeEnglish,
    this.onStartProofread,
    this.onRerecognizeChinese,
    this.onDeleteAiSubtitles,
    this.onRegenerateAiLine,
    this.onEditEnglishLine,
    this.onEditSubtitleLine,
    this.onOpenSubtitleEditor,
    this.onEditLineNote,
    this.lineNotesByStartMs = const <int, String>{},
    this.bilingualPipelineLabel,
    this.bilingualPipelineProgressValue,
    this.showAiCompleteButton = false,
    this.onAiComplete,
    this.onCancelBilingualPipeline,
    this.studyDarkStyle = false,
    this.blindListening = false,
    this.onDictionaryOpened,
    this.onDictionaryClosed,
    this.onContextGoalReached,
    this.fragmentsBySentenceStartMs = const <int, List<PlayerSubtitleLine>>{},
    this.activeDifficultyLabel,
    this.kpCueStartMs = const <int>{},
    super.key,
  });

  final List<PlayerSubtitleLine> lines;

  /// Dual CEFR · exam-band label for the active cue (e.g. `B1 · 中考`).
  final String? activeDifficultyLabel;

  /// Cue [PlayerSubtitleLine.startMs] values that have a free KP badge.
  final Set<int> kpCueStartMs;

  /// Expandable ASR/Chinese fragments keyed by sentence [PlayerSubtitleLine.startMs].
  final Map<int, List<PlayerSubtitleLine>> fragmentsBySentenceStartMs;
  final int activeIndex;

  /// Bumps when the video timeline is scrubbed, so the list jumps to that cue
  /// even if the user had scrolled the transcript away.
  final int timelineFollowEpoch;

  /// Bumped by external「定位当前」(e.g. StudyBottomControls).
  final int locateEpoch;
  final String subtitleMode;
  final String subtitleLetterCase;
  final bool showCurrentOnly;
  final int currentWordIndex;

  /// 词级高亮通知器：只重建激活行的词条，不再让整页/整表跟着重建。
  final ValueListenable<int>? wordHighlight;
  final double fontScale;
  final bool highlightWords;
  final String subtitleWordHighlightStyle;
  final double subtitleWordHighlightBorderWidth;
  final Set<String> savedVocabularyWords;
  final Set<String> learnedVocabularyWords;
  final Set<String> keyVocabularyWords;
  final SubtitleChunkHighlighter? chunkHighlighter;

  /// When null, all chunk kinds are highlighted. Empty set hides all marks.
  final Set<SubtitleChunkKind>? enabledChunkKinds;
  final ValueChanged<SubtitleChunkKind>? onToggleChunkKind;

  /// Mid-row locate / re-ASR buttons. Prefer bottom chrome when false.
  final bool showInlineToolbarActions;
  final ValueChanged<int> onTapLine;
  final ValueChanged<String> onCollectWord;
  final void Function(String word, String time)? onCollectWordAtTime;
  final void Function(String word, [String? definitionCn])? onFavoriteWord;
  final ValueChanged<int> onBookmarkLine;
  final bool Function(int index)? isLineBookmarked;
  final ValueChanged<int> onLoopFromLine;
  final ValueChanged<int> onDictationLine;

  /// Line-level「练习」hook (cloze / speak practice for this cue).
  final ValueChanged<int> onPracticeLine;
  final ValueChanged<int> onAiExplain;
  final int? loopingLineIndex;
  final bool isPlaying;
  final VoidCallback? onTogglePlaying;
  final String? episodeId;
  final VoidCallback? onPronounce;
  final ValueChanged<int>? onAssessLine;
  final String? Function(int index)? pronunciationUnavailableReasonForLine;
  final bool showAiGenerateSubtitles;

  /// Burned-in 硬字幕 (no extractable soft track) — clearer empty-state copy.
  final bool emptySubtitleHardsubHint;

  /// media_kit reported embedded soft tracks that are not yet in [lines].
  final int embeddedSoftTrackCount;
  final bool generatingAiSubtitles;
  final double? aiSubtitleProgressValue;
  final String? aiSubtitleProgressText;
  final String? aiSubtitlePreviewText;
  final String? aiSubtitleErrorText;
  final VoidCallback? onGenerateAiSubtitles;
  final VoidCallback? onRegenerateAiSubtitles;
  final VoidCallback? onResetEpisodeSubtitles;

  /// Separate EN ASR / ZH translate actions (preferred over a single dialog).
  final VoidCallback? onRerecognizeEnglish;

  /// Opens the line-by-line proofreading pass over the loaded cues.
  final VoidCallback? onStartProofread;
  final VoidCallback? onRerecognizeChinese;
  final VoidCallback? onDeleteAiSubtitles;
  final Future<void> Function(int index)? onRegenerateAiLine;
  final Future<void> Function(int index, String english)? onEditEnglishLine;
  final Future<void> Function(int index, String english, String chinese)?
  onEditSubtitleLine;
  final Future<void> Function(int index, int count)? onResegment;
  final VoidCallback? onOpenSubtitleEditor;
  final Future<void> Function(int index, String note)? onEditLineNote;
  final Map<int, String> lineNotesByStartMs;
  final String? bilingualPipelineLabel;
  final double? bilingualPipelineProgressValue;
  final bool showAiCompleteButton;
  final VoidCallback? onAiComplete;
  final VoidCallback? onCancelBilingualPipeline;
  final bool studyDarkStyle;
  final bool blindListening;
  final VoidCallback? onDictionaryOpened;
  final VoidCallback? onDictionaryClosed;

  /// Fired when a favorited lemma reaches [WordEncounterStore.contextGoal].
  final ValueChanged<String>? onContextGoalReached;

  @override
  State<PlayerSubtitleList> createState() => _PlayerSubtitleListState();
}

class _PlayerSubtitleListState extends State<PlayerSubtitleList> {
  final ScrollController _scrollController = ScrollController();
  final Map<int, GlobalKey> _rowKeys = <int, GlobalKey>{};
  final GlobalKey _activeWordKey = GlobalKey(
    debugLabel: 'active-subtitle-word',
  );
  final Set<int> _blindRevealed = <int>{};
  final Set<int> _expandedSentenceStarts = <int>{};
  String? _activeDictionaryTokenId;
  OverlayEntry? _dictionaryOverlayEntry;
  bool _autoFollowCurrentLine = true;
  int? _regeneratingAiLineIndex;
  int _scrollFollowGeneration = 0;
  DateTime? _userDragPausedAt;
  String? _lastSelectedPlainText;
  /// Line text used as phrase-selection key (space-split chips can't drag-select).
  String? _phraseAnchorLine;
  int? _phraseAnchorIndex;
  int? _inlineEditIndex;
  TextEditingController? _inlineEnglishController;
  TextEditingController? _inlineChineseController;
  bool _inlineSaving = false;

  bool get _showCurrentOnly => widget.showCurrentOnly;

  /// App is dark-first; studyDarkStyle alone used to leave phone UI light.
  bool get _darkShell =>
      widget.studyDarkStyle || AppDesignTokens.isDark;

  bool _isChunkKindEnabled(SubtitleChunkKind kind) {
    final Set<SubtitleChunkKind>? enabled = widget.enabledChunkKinds;
    if (enabled == null) {
      return true;
    }
    return enabled.contains(kind);
  }

  SubtitleChunkSpan? _visibleChunkSpan(SubtitleChunkSpan? span) {
    if (span == null || !_isChunkKindEnabled(span.kind)) {
      return null;
    }
    return span;
  }

  @override
  void initState() {
    super.initState();
    if (!LineLessonCatalog.isLoaded) {
      LineLessonCatalog.ensureLoaded().then((_) {
        if (mounted) setState(() {});
      });
    }
    _scrollController.addListener(_dismissDictionary);
    // Always bring the resume / active cue into view on first layout.
    _scheduleScrollToActiveLine();
  }

  @override
  void didUpdateWidget(covariant PlayerSubtitleList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.blindListening != widget.blindListening) {
      _blindRevealed.clear();
    }
    // A timeline scrub is an explicit jump. Bring that cue into view even
    // when the user had parked follow by scrolling the transcript.
    final bool timelineSeeked =
        oldWidget.timelineFollowEpoch != widget.timelineFollowEpoch;
    final bool locateRequested = oldWidget.locateEpoch != widget.locateEpoch;
    if (timelineSeeked || locateRequested) {
      _autoFollowCurrentLine = true;
      _userDragPausedAt = null;
    }
    // Resume auto-follow whenever playback starts again.
    if (!oldWidget.isPlaying && widget.isPlaying) {
      _autoFollowCurrentLine = true;
      _userDragPausedAt = null;
    }
    final bool activeLineChanged = oldWidget.activeIndex != widget.activeIndex;
    if (widget.isPlaying &&
        oldWidget.currentWordIndex != widget.currentWordIndex) {
      _autoFollowCurrentLine = true;
      _userDragPausedAt = null;
    }
    // While playing, resume follow after a short drag pause window.
    if (widget.isPlaying && activeLineChanged) {
      final DateTime? pausedAt = _userDragPausedAt;
      final bool dragStillWarm =
          pausedAt != null &&
          DateTime.now().difference(pausedAt) < const Duration(seconds: 6);
      if (!dragStillWarm) {
        _autoFollowCurrentLine = true;
        _userDragPausedAt = null;
      }
    }
    final bool listStateChanged =
        activeLineChanged ||
        oldWidget.currentWordIndex != widget.currentWordIndex ||
        oldWidget.lines.length != widget.lines.length ||
        oldWidget.subtitleMode != widget.subtitleMode ||
        oldWidget.showCurrentOnly != widget.showCurrentOnly ||
        oldWidget.enabledChunkKinds != widget.enabledChunkKinds;
    final bool shouldFollowCurrentLine =
        _autoFollowCurrentLine &&
        (activeLineChanged ||
            oldWidget.currentWordIndex != widget.currentWordIndex ||
            timelineSeeked ||
            locateRequested ||
            oldWidget.isPlaying != widget.isPlaying ||
            oldWidget.lines.length != widget.lines.length ||
            oldWidget.showCurrentOnly != widget.showCurrentOnly);

    if (!listStateChanged && !shouldFollowCurrentLine && !locateRequested) {
      return;
    }

    final bool listStructureChanged =
        oldWidget.lines.length != widget.lines.length ||
        oldWidget.subtitleMode != widget.subtitleMode ||
        oldWidget.showCurrentOnly != widget.showCurrentOnly;

    if (listStructureChanged) {
      _dismissDictionary();
    }

    if (shouldFollowCurrentLine || listStructureChanged) {
      _scheduleScrollToActiveLine();
    }
  }

  @override
  void dispose() {
    _scrollFollowGeneration++;
    _removeDictionaryOverlay(notify: false);
    _disposeInlineEditors();
    _scrollController
      ..removeListener(_dismissDictionary)
      ..dispose();
    super.dispose();
  }

  void _disposeInlineEditors() {
    _inlineEnglishController?.dispose();
    _inlineChineseController?.dispose();
    _inlineEnglishController = null;
    _inlineChineseController = null;
  }

  void _beginInlineEdit(int index, PlayerSubtitleLine line) {
    if (widget.onEditSubtitleLine == null || _inlineSaving) {
      return;
    }
    if (widget.isPlaying) {
      widget.onTogglePlaying?.call();
    }
    _disposeInlineEditors();
    setState(() {
      _inlineEditIndex = index;
      _inlineEnglishController = TextEditingController(text: line.english);
      _inlineChineseController = TextEditingController(text: line.chinese);
      _autoFollowCurrentLine = false;
    });
  }

  void _cancelInlineEdit() {
    if (_inlineEditIndex == null) {
      return;
    }
    setState(() {
      _inlineEditIndex = null;
      _disposeInlineEditors();
    });
  }

  Future<void> _commitInlineEdit() async {
    final int? index = _inlineEditIndex;
    final Future<void> Function(int index, String english, String chinese)?
    save = widget.onEditSubtitleLine;
    if (index == null || save == null || _inlineSaving) {
      return;
    }
    final String english = (_inlineEnglishController?.text ?? '').trim();
    final String chinese = (_inlineChineseController?.text ?? '').trim();
    if (english.isEmpty && chinese.isEmpty) {
      return;
    }
    setState(() => _inlineSaving = true);
    try {
      await save(index, english, chinese);
      if (!mounted) {
        return;
      }
      setState(() {
        _inlineEditIndex = null;
        _inlineSaving = false;
        _disposeInlineEditors();
      });
    } catch (_) {
      if (mounted) {
        setState(() => _inlineSaving = false);
      }
    }
  }

  Widget _buildInlineEditor({
    required bool dark,
    required StudyShellColors shell,
  }) {
    final Color fill = dark ? shell.card : AppDesignTokens.appWhite;
    final Color border = dark ? shell.border : const Color(0xFFE1E7E1);
    final Color label = dark
        ? shell.textSecondary
        : AppDesignTokens.textSecondary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        TextField(
          controller: _inlineEnglishController,
          autofocus: true,
          minLines: 1,
          maxLines: 4,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: dark ? shell.textPrimary : AppDesignTokens.textPrimary,
            height: 1.35,
          ),
          decoration: InputDecoration(
            labelText: '英文',
            labelStyle: TextStyle(color: label, fontWeight: FontWeight.w700),
            filled: true,
            fillColor: fill,
            isDense: true,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: border),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: border),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(
                color: dark ? shell.borderActive : AppDesignTokens.brandGreen,
                width: 1.5,
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _inlineChineseController,
          minLines: 1,
          maxLines: 4,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: dark ? shell.textSecondary : const Color(0xFF708077),
            height: 1.4,
          ),
          decoration: InputDecoration(
            labelText: '中文',
            labelStyle: TextStyle(color: label, fontWeight: FontWeight.w700),
            filled: true,
            fillColor: fill,
            isDense: true,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: border),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: border),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(
                color: dark ? shell.borderActive : AppDesignTokens.primaryBlue,
                width: 1.5,
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: <Widget>[
            TextButton(onPressed: _cancelInlineEdit, child: const Text('取消')),
            const Spacer(),
            FilledButton.icon(
              onPressed: _inlineSaving ? null : _commitInlineEdit,
              icon: _inlineSaving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.check_rounded, size: 18),
              label: const Text('保存'),
            ),
          ],
        ),
      ],
    );
  }

  GlobalKey _rowKeyFor(int index) {
    return _rowKeys[index] ??= GlobalKey(debugLabel: 'subtitle-line-$index');
  }

  double _estimatedOffsetForActiveLine() {
    final ScrollPosition position = _scrollController.position;
    final int lastIndex = widget.lines.length - 1;
    if (lastIndex <= 0) {
      return 0;
    }
    // Prefer index / length ratio over a fixed row height: Wrap-based cues
    // vary a lot, and a constant 118/132px estimate often lands far from the
    // active row so its GlobalKey never builds.
    final double ratio = widget.activeIndex / lastIndex;
    return (position.maxScrollExtent * ratio).clamp(
      0.0,
      position.maxScrollExtent,
    );
  }

  double? _offsetToRevealActiveLine() {
    final BuildContext? activeContext =
        _activeWordKey.currentContext ??
        _rowKeys[widget.activeIndex]?.currentContext;
    if (activeContext == null || !_scrollController.hasClients) {
      return null;
    }
    final RenderObject? renderObject = activeContext.findRenderObject();
    if (renderObject == null || !renderObject.attached) {
      return null;
    }
    final RenderAbstractViewport? viewport = RenderAbstractViewport.maybeOf(
      renderObject,
    );
    if (viewport == null) {
      return null;
    }
    final RevealedOffset revealed = viewport.getOffsetToReveal(
      renderObject,
      0.5,
    );
    return revealed.offset.clamp(
      0.0,
      _scrollController.position.maxScrollExtent,
    );
  }

  void _scrollToActiveLine({bool animate = true}) {
    if (_showCurrentOnly || !_scrollController.hasClients) {
      return;
    }
    if (widget.activeIndex < 0 || widget.activeIndex >= widget.lines.length) {
      return;
    }

    // Drive our ListView ScrollController directly. SelectionArea +
    // Scrollable.ensureVisible often scrolls the wrong ancestor (or none).
    final double? revealed = _offsetToRevealActiveLine();
    final double targetOffset = revealed ?? _estimatedOffsetForActiveLine();
    if ((_scrollController.offset - targetOffset).abs() < 2) {
      return;
    }
    // Prefer jump during playback so cue changes cannot queue-skip.
    if (animate && revealed != null && !widget.isPlaying) {
      _scrollController.animateTo(
        targetOffset,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    } else {
      _scrollController.jumpTo(targetOffset);
    }
  }

  void _scheduleScrollToActiveLine({int attempt = 0}) {
    final int generation = attempt == 0
        ? ++_scrollFollowGeneration
        : _scrollFollowGeneration;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          generation != _scrollFollowGeneration ||
          !_autoFollowCurrentLine) {
        return;
      }
      if (!_scrollController.hasClients) {
        if (attempt < 12) {
          _scheduleScrollToActiveLine(attempt: attempt + 1);
        }
        return;
      }
      final bool alreadyBuilt =
          _rowKeys[widget.activeIndex]?.currentContext != null;
      _scrollToActiveLine(animate: alreadyBuilt || attempt > 0);
      final bool built = _rowKeys[widget.activeIndex]?.currentContext != null;
      if (!built && attempt < 12) {
        _scheduleScrollToActiveLine(attempt: attempt + 1);
      } else if (built && attempt < 2) {
        // Refine once layout settles after the jump/ensureVisible.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted ||
              generation != _scrollFollowGeneration ||
              !_autoFollowCurrentLine) {
            return;
          }
          _scrollToActiveLine();
        });
      }
    });
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (notification is ScrollStartNotification &&
        notification.dragDetails != null) {
      _autoFollowCurrentLine = false;
      _userDragPausedAt = DateTime.now();
      _scrollFollowGeneration++;
    }
    return false;
  }

  void _dismissDictionary() {
    if (_activeDictionaryTokenId == null && _dictionaryOverlayEntry == null) {
      return;
    }
    _removeDictionaryOverlay();
  }

  void _removeDictionaryOverlay({bool notify = true, bool emitClosed = true}) {
    final bool hadOverlay =
        _dictionaryOverlayEntry != null || _activeDictionaryTokenId != null;
    _dictionaryOverlayEntry?.remove();
    _dictionaryOverlayEntry = null;
    if (hadOverlay && emitClosed) {
      widget.onDictionaryClosed?.call();
    }
    if (!notify || !mounted || _activeDictionaryTokenId == null) {
      _activeDictionaryTokenId = null;
      return;
    }
    setState(() {
      _activeDictionaryTokenId = null;
    });
  }

  void _openLookupForSelectedText(String rawSelection) {
    final String text = rawSelection.trim();
    if (text.isEmpty) {
      return;
    }
    // Prefer the active cue as sentence context for phrase lookup.
    final String contextSentence =
        (widget.activeIndex >= 0 && widget.activeIndex < widget.lines.length)
        ? widget.lines[widget.activeIndex].english
        : text;
    final String contextTime =
        (widget.activeIndex >= 0 && widget.activeIndex < widget.lines.length)
        ? widget.lines[widget.activeIndex].startTime
        : '';
    final OverlayState overlayState = Overlay.of(context, rootOverlay: true);
    final RenderBox overlayBox =
        overlayState.context.findRenderObject()! as RenderBox;
    final Size overlaySize = overlayBox.size;
    const double preferredPopupHeight = 520;
    const double viewportPadding = 16;
    final double popupWidth = (overlaySize.width - viewportPadding * 2).clamp(
      0.0,
      WordLookupPopupCard.preferredWidth,
    );
    final double popupHeight = (overlaySize.height - (viewportPadding * 2))
        .clamp(120.0, preferredPopupHeight);
    final double left = (overlaySize.width - popupWidth) / 2;
    final double top = (overlaySize.height - popupHeight) / 2;

    _removeDictionaryOverlay(notify: false, emitClosed: false);
    widget.onDictionaryOpened?.call();
    _dictionaryOverlayEntry = OverlayEntry(
      builder: (BuildContext overlayContext) {
        return Stack(
          children: <Widget>[
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: _dismissDictionary,
              ),
            ),
            Positioned(
              left: left.clamp(
                viewportPadding,
                overlaySize.width - popupWidth - viewportPadding,
              ),
              top: top.clamp(
                viewportPadding,
                overlaySize.height - popupHeight - viewportPadding,
              ),
              width: popupWidth,
              child: Material(
                color: Colors.transparent,
                child: WordLookupPopupCard(
                  flashcardModule: 'video',
                  rawWord: text,
                  episodeId: widget.episodeId,
                  contextTime: contextTime,
                  contextSentence: contextSentence,
                  maxHeight: popupHeight,
                  onPronounce: widget.onPronounce,
                  onClose: _dismissDictionary,
                  onCollect: () {
                    final void Function(String, String)? collect =
                        widget.onCollectWordAtTime;
                    if (collect != null) {
                      collect(text, contextTime);
                    } else {
                      widget.onCollectWord(text);
                    }
                  },
                  onFavorite: widget.onFavoriteWord == null
                      ? null
                      : (String? definitionCn) =>
                            widget.onFavoriteWord!(text, definitionCn),
                ),
              ),
            ),
          ],
        );
      },
    );
    overlayState.insert(_dictionaryOverlayEntry!);
    setState(() {
      _activeDictionaryTokenId = 'selection:$text';
    });
  }

  void _recordLearnedContext(String rawWord, String sentence) {
    final String word = normalizeWord(rawWord);
    if (word.isEmpty) return;
    // Count encounters for active favorited 生词 (and legacy learned lookups).
    final bool trackFavorite =
        widget.savedVocabularyWords.contains(word);
    final bool trackLearned =
        widget.learnedVocabularyWords.contains(word);
    if (!trackFavorite && !trackLearned) return;
    unawaited(() async {
      final int count = await WordEncounterStore().recordContext(word, sentence);
      if (!mounted) return;
      _showMessage(
        context,
        '语境再遇「$word」· $count/${WordEncounterStore.contextGoal}',
      );
      if (trackFavorite &&
          count >= WordEncounterStore.contextGoal &&
          widget.onContextGoalReached != null) {
        widget.onContextGoalReached!(word);
      }
    }());
  }

  void _toggleDictionaryOverlay(
    BuildContext anchorContext,
    String rawWord,
    String contextSentence,
    String tokenId,
    String contextTime,
  ) {
    if (_activeDictionaryTokenId == tokenId) {
      _removeDictionaryOverlay();
      return;
    }

    _recordLearnedContext(rawWord, contextSentence);
    _removeDictionaryOverlay(notify: false, emitClosed: false);
    widget.onDictionaryOpened?.call();

    final OverlayState overlayState = Overlay.of(context, rootOverlay: true);
    final RenderBox overlayBox =
        overlayState.context.findRenderObject()! as RenderBox;
    final RenderBox anchorBox = anchorContext.findRenderObject()! as RenderBox;
    final Offset anchorTopLeft = anchorBox.localToGlobal(
      Offset.zero,
      ancestor: overlayBox,
    );
    final Size anchorSize = anchorBox.size;
    final Size overlaySize = overlayBox.size;
    const double preferredPopupHeight = 520;
    const double viewportPadding = 16;
    final double popupWidth = (overlaySize.width - viewportPadding * 2).clamp(
      0.0,
      WordLookupPopupCard.preferredWidth,
    );
    const double popupGap = 8;
    final double popupHeight = (overlaySize.height - (viewportPadding * 2))
        .clamp(120.0, preferredPopupHeight);

    final double availableRight =
        overlaySize.width - (anchorTopLeft.dx + anchorSize.width);
    final double availableLeft = anchorTopLeft.dx;
    final double availableBelow =
        overlaySize.height - (anchorTopLeft.dy + anchorSize.height);
    final bool canShowRight = availableRight >= popupWidth + popupGap;
    final bool canShowLeft = availableLeft >= popupWidth + popupGap;
    final bool showRight = canShowRight || !canShowLeft;
    final bool showSide = canShowRight || canShowLeft;
    final bool showAbove =
        !showSide &&
        availableBelow < popupHeight + viewportPadding &&
        anchorTopLeft.dy > availableBelow;

    final double left;
    final double top;
    if (showSide) {
      left = showRight
          ? (anchorTopLeft.dx + anchorSize.width + popupGap).clamp(
              viewportPadding,
              overlaySize.width - popupWidth - viewportPadding,
            )
          : (anchorTopLeft.dx - popupWidth - popupGap).clamp(
              viewportPadding,
              overlaySize.width - popupWidth - viewportPadding,
            );
      top = (anchorTopLeft.dy + (anchorSize.height / 2) - (popupHeight / 2))
          .clamp(
            viewportPadding,
            overlaySize.height - popupHeight - viewportPadding,
          );
    } else {
      final double unclampedLeft =
          anchorTopLeft.dx + (anchorSize.width / 2) - (popupWidth / 2);
      left = unclampedLeft.clamp(
        viewportPadding,
        overlaySize.width - popupWidth - viewportPadding,
      );
      top = showAbove
          ? (anchorTopLeft.dy - popupHeight - popupGap).clamp(
              viewportPadding,
              overlaySize.height - popupHeight - viewportPadding,
            )
          : (anchorTopLeft.dy + anchorSize.height + popupGap).clamp(
              viewportPadding,
              overlaySize.height - popupHeight - viewportPadding,
            );
    }

    _dictionaryOverlayEntry = OverlayEntry(
      builder: (BuildContext overlayContext) {
        return Stack(
          children: <Widget>[
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: _dismissDictionary,
              ),
            ),
            Positioned(
              left: left,
              top: top,
              width: popupWidth,
              child: Material(
                color: Colors.transparent,
                child: WordLookupPopupCard(
                  flashcardModule: 'video',
                  rawWord: rawWord,
                  episodeId: widget.episodeId,
                  contextTime: contextTime,
                  contextSentence: contextSentence,
                  showAbove: showAbove,
                  showSide: showSide,
                  showRight: showRight,
                  maxHeight: popupHeight,
                  onPronounce: widget.onPronounce,
                  onClose: _dismissDictionary,
                  onCollect: () {
                    final void Function(String, String)? collect =
                        widget.onCollectWordAtTime;
                    if (collect != null) {
                      collect(rawWord, contextTime);
                    } else {
                      widget.onCollectWord(rawWord);
                    }
                  },
                  onFavorite: widget.onFavoriteWord == null
                      ? null
                      : (String? definitionCn) =>
                            widget.onFavoriteWord!(rawWord, definitionCn),
                ),
              ),
            ),
          ],
        );
      },
    );

    overlayState.insert(_dictionaryOverlayEntry!);
    setState(() {
      _activeDictionaryTokenId = tokenId;
    });
  }

  List<Widget> _buildLineNote({
    required PlayerSubtitleLine line,
    required bool dark,
    required StudyShellColors shell,
    required double textOpacity,
    required double chineseFontSize,
  }) {
    final String note = (widget.lineNotesByStartMs[line.startMs] ?? '').trim();
    if (note.isEmpty) {
      return const <Widget>[];
    }
    return <Widget>[
      const _SelectableLineBreak(),
      const SizedBox(height: 8),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(
            Icons.sticky_note_2_outlined,
            size: 16,
            color: dark
                ? shell.textMuted.withValues(alpha: textOpacity)
                : const Color(0xFF8A7A3A).withValues(alpha: textOpacity),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              note,
              style: TextStyle(
                fontSize: (chineseFontSize - 1).clamp(11, 16),
                height: 1.4,
                fontWeight: FontWeight.w500,
                color: dark
                    ? shell.textSecondary.withValues(alpha: textOpacity)
                    : const Color(0xFF6B5E2E).withValues(alpha: textOpacity),
              ),
            ),
          ),
        ],
      ),
    ];
  }

  List<Widget> _buildSentenceFragments({
    required PlayerSubtitleLine line,
    required bool dark,
    required StudyShellColors shell,
    required double textOpacity,
    required double chineseFontSize,
    required Color inactiveZhTextColor,
  }) {
    final List<PlayerSubtitleLine>? fragments =
        widget.fragmentsBySentenceStartMs[line.startMs];
    if (fragments == null || fragments.isEmpty) {
      return const <Widget>[];
    }
    final bool expanded = _expandedSentenceStarts.contains(line.startMs);
    return <Widget>[
      const SizedBox(height: 4),
      InkWell(
        onTap: () {
          setState(() {
            if (expanded) {
              _expandedSentenceStarts.remove(line.startMs);
            } else {
              _expandedSentenceStarts.add(line.startMs);
            }
          });
        },
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            children: <Widget>[
              Icon(
                expanded
                    ? Icons.expand_less_rounded
                    : Icons.expand_more_rounded,
                size: 18,
                color: dark ? shell.textMuted : const Color(0xFF8A968E),
              ),
              const SizedBox(width: 4),
              Text(
                expanded ? '收起碎句' : '展开碎句（${fragments.length}）',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: dark ? shell.textMuted : const Color(0xFF8A968E),
                ),
              ),
            ],
          ),
        ),
      ),
      if (expanded)
        Padding(
          padding: const EdgeInsets.only(left: 8, top: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: fragments
                .map((PlayerSubtitleLine fragment) {
                  final String en = fragment.english.trim();
                  final String zh = fragment.chinese.trim();
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          fragment.startTime,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: dark
                                ? shell.textMuted.withValues(alpha: textOpacity)
                                : inactiveZhTextColor.withValues(
                                    alpha: textOpacity,
                                  ),
                          ),
                        ),
                        if (en.isNotEmpty)
                          Text(
                            formatSubtitleLetterCase(
                              en,
                              widget.subtitleLetterCase,
                            ),
                            style: TextStyle(
                              fontSize: 14 * widget.fontScale,
                              fontWeight: FontWeight.w600,
                              height: 1.35,
                              color: dark
                                  ? shell.textSecondary
                                  : const Color(0xFF3A423C),
                            ),
                          ),
                        if (zh.isNotEmpty) ...<Widget>[
                          if (en.isNotEmpty) const SizedBox(height: 2),
                          Text(
                            zh,
                            style: TextStyle(
                              fontSize: chineseFontSize * 0.95,
                              fontWeight: FontWeight.w500,
                              height: 1.35,
                              color: dark
                                  ? shell.textMuted
                                  : inactiveZhTextColor,
                            ),
                          ),
                        ],
                      ],
                    ),
                  );
                })
                .toList(growable: false),
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final String? pipelineLabel = widget.bilingualPipelineLabel?.trim();
    final bool pipelineBusy = pipelineLabel != null && pipelineLabel.isNotEmpty;
    final bool emptyGenerating = widget.generatingAiSubtitles || pipelineBusy;
    final String? emptyProgressText = () {
      final String? ai = widget.aiSubtitleProgressText?.trim();
      if (ai != null &&
          ai.isNotEmpty &&
          !ai.contains('拉取 B 站官方') &&
          !ai.contains('检查官方字幕')) {
        return ai;
      }
      if (pipelineLabel != null && pipelineLabel.isNotEmpty) {
        return pipelineLabel;
      }
      if (emptyGenerating) {
        return '云端正在生成字幕…';
      }
      return widget.aiSubtitleProgressText;
    }();
    final double? emptyProgressValue =
        widget.aiSubtitleProgressValue ?? widget.bilingualPipelineProgressValue;
    final String? emptyPreviewText = () {
      final String? preview = widget.aiSubtitlePreviewText?.trim();
      if (preview != null && preview.isNotEmpty) {
        return preview;
      }
      if (pipelineBusy || emptyGenerating) {
        final String live = (emptyProgressText ?? pipelineLabel ?? '').trim();
        if (live.contains('云端') || live.contains('排队')) {
          return '云端 5060 Ti 识别中，完成后会出现可跟读字幕';
        }
        return '语音识别进行中，完成后会出现可跟读字幕列表';
      }
      return widget.aiSubtitlePreviewText;
    }();

    if (widget.subtitleMode == SubtitleDisplayMode.hidden) {
      return _SubtitlePlaceholder(
        icon: Icons.closed_caption_disabled_outlined,
        title: '字幕已隐藏',
        body: '在底栏打开「双语 / 英文 / 中文 / 盲听」后可恢复列表。',
        showAiGenerateSubtitles: widget.showAiGenerateSubtitles,
        generatingAiSubtitles: emptyGenerating,
        progressValue: emptyProgressValue,
        progressText: emptyProgressText,
        previewText: emptyPreviewText,
        errorText: widget.aiSubtitleErrorText,
        onGenerateAiSubtitles: widget.onGenerateAiSubtitles,
        studyDarkStyle: _darkShell,
      );
    }

    final int totalLineCount = widget.lines.length;
    if (totalLineCount == 0 && widget.showAiGenerateSubtitles) {
      final bool hardsub = widget.emptySubtitleHardsubHint;
      final bool hasEmbedded = widget.embeddedSoftTrackCount > 0;
      return _SubtitlePlaceholder(
        icon: Icons.mic_none_rounded,
        title: hardsub
            ? '画面内已有字幕（硬字幕）'
            : (hasEmbedded ? '检测到内嵌字幕轨' : '当前视频没有可跟读字幕'),
        body: hardsub
            ? '硬字幕烧在画面里，不能直接点词跟读。点下方用语音识别生成可学习的词级字幕。'
            : (hasEmbedded
                ? '内嵌软字幕还需提取后才能点词。可点下方语音识别生成学习字幕。'
                : '点击下方按钮，用语音识别自动生成可跟读的词级同步字幕。'),
        showAiGenerateSubtitles: widget.showAiGenerateSubtitles,
        generatingAiSubtitles: emptyGenerating,
        progressValue: emptyProgressValue,
        progressText: emptyProgressText,
        previewText: emptyPreviewText,
        errorText: widget.aiSubtitleErrorText,
        onGenerateAiSubtitles: widget.onGenerateAiSubtitles,
        studyDarkStyle: _darkShell,
      );
    }

    final int itemCount = _showCurrentOnly ? 1 : totalLineCount;

    final Widget list = SelectionArea(
      key: const ValueKey<String>('subtitle-list-selection-area'),
      onSelectionChanged: (SelectedContent? selection) {
        // Do not park auto-follow on selection — Chinese taps / SelectionArea
        // noise previously froze the list. Only user drag parks follow.
        final String text = selection?.plainText.trim() ?? '';
        _lastSelectedPlainText = text.isEmpty ? null : text;
      },
      contextMenuBuilder:
          (BuildContext context, SelectableRegionState selectableRegionState) {
            final List<ContextMenuButtonItem> items = <ContextMenuButtonItem>[
              ...selectableRegionState.contextMenuButtonItems,
              ContextMenuButtonItem(
                label: '查看选中',
                onPressed: () {
                  ContextMenuController.removeAny();
                  final String text = (_lastSelectedPlainText ?? '').trim();
                  if (text.isNotEmpty && !text.contains('\n')) {
                    _openLookupForSelectedText(text);
                  }
                  selectableRegionState.clearSelection();
                },
              ),
              ContextMenuButtonItem(
                label: '翻译',
                onPressed: () {
                  ContextMenuController.removeAny();
                  final String text = (_lastSelectedPlainText ?? '').trim();
                  if (text.isEmpty) {
                    return;
                  }
                  _openLookupForSelectedText(text);
                },
              ),
            ];
            return AdaptiveTextSelectionToolbar.buttonItems(
              anchors: selectableRegionState.contextMenuAnchors,
              buttonItems: items,
            );
          },
      child: NotificationListener<ScrollNotification>(
        onNotification: _handleScrollNotification,
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) => ListView.separated(
            controller: _scrollController,
            padding: EdgeInsets.symmetric(
              horizontal: 2,
              vertical: _showCurrentOnly ? 2 : constraints.maxHeight / 2,
            ),
            // Keep one nearby viewport warm. Distant seeks use the ratio jump
            // and refine against the mounted cue on the following frame.
            // ignore: deprecated_member_use
            cacheExtent: constraints.maxHeight.clamp(300.0, 600.0).toDouble(),
            itemCount: itemCount,
            itemBuilder: (BuildContext context, int itemIndex) {
              final int originalIndex = _showCurrentOnly
                  ? widget.activeIndex
                  : itemIndex;
              if (originalIndex < 0 || originalIndex >= totalLineCount) {
                return const SizedBox.shrink();
              }

              final PlayerSubtitleLine line = widget.lines[originalIndex];
              final bool active = originalIndex == widget.activeIndex;
              final bool isLooping = originalIndex == widget.loopingLineIndex;
              final bool isPast = originalIndex < widget.activeIndex;
              final String? pronunciationUnavailableReason = widget
                  .pronunciationUnavailableReasonForLine
                  ?.call(originalIndex);
              final bool dark = _darkShell;
              final StudyShellColors shell = StudyShellColors.of(context);
              final bool blindMode =
                  widget.blindListening ||
                  SubtitleDisplayMode.isBlind(widget.subtitleMode);
              final String contentMode = SubtitleDisplayMode.contentMode(
                widget.subtitleMode,
              );
              final bool blindHidden =
                  blindMode && !_blindRevealed.contains(originalIndex);
              final double textOpacity = active ? 1 : (isPast ? 0.84 : 0.60);
              final double chineseOnlyFontSize =
                  (active ? 18.0 : 16.0) * widget.fontScale;
              final double chineseFontSize =
                  (active ? _activeChineseFontSize : _inactiveChineseFontSize) *
                  widget.fontScale;
              final Color inactiveStartTimeColor = dark
                  ? shell.textMuted
                  : const Color(0xFFADB7B0);
              final Color inactiveZhTextColor = dark
                  ? shell.textSecondary
                  : const Color(0xFFB7C2BA);

              final bool editingThis = _inlineEditIndex == originalIndex;
              final Stopwatch rowWatch = Stopwatch()..start();
              final Widget rowTree = InkWell(
                key: _rowKeyFor(originalIndex),
                onTap: editingThis
                    ? null
                    : () {
                        if (blindHidden) {
                          setState(() => _blindRevealed.add(originalIndex));
                        }
                        widget.onTapLine(originalIndex);
                      },
                onLongPress: editingThis
                    ? null
                    : () => _openActions(context, line, originalIndex),
                borderRadius: BorderRadius.circular(20),
                child: Ink(
                  padding: EdgeInsets.all(dark ? 14 : 12),
                  decoration: BoxDecoration(
                    color: dark
                        ? (active ? shell.cardActive : shell.card)
                        : (active ? const Color(0xFFEFFFF5) : Colors.white),
                    borderRadius: BorderRadius.circular(dark ? 18 : 24),
                    border: Border.all(
                      color: dark
                          ? (active ? shell.borderActive : shell.border)
                          : (active
                                ? AppDesignTokens.brandGreen
                                : const Color(0xFFE1E7E1)),
                      width: active ? (dark ? 2 : 2.5) : 1,
                    ),
                    boxShadow: dark
                        ? (active
                              ? <BoxShadow>[
                                  BoxShadow(
                                    color: shell.glowAccent,
                                    blurRadius: 16,
                                    offset: const Offset(0, 4),
                                  ),
                                ]
                              : const <BoxShadow>[])
                        : const <BoxShadow>[
                            BoxShadow(
                              color: Color(0x0F000000),
                              blurRadius: 10,
                              offset: Offset(0, 5),
                            ),
                          ],
                  ),
                  child: Stack(
                    children: <Widget>[
                      if (widget.kpCueStartMs.contains(line.startMs))
                        Positioned(
                          left: 0,
                          top: 0,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: dark
                                  ? shell.cardActive
                                  : AppDesignTokens.appWhite,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: dark
                                    ? shell.borderActive
                                    : AppDesignTokens.borderGray,
                              ),
                            ),
                            child: Text(
                              'KP',
                              style: TextStyle(
                                color: dark
                                    ? shell.textSecondary
                                    : AppDesignTokens.textSecondary,
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.4,
                              ),
                            ),
                          ),
                        ),
                      if (active && !dark)
                        Positioned(
                          right: 0,
                          top: 0,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFF7D6),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Text(
                              (widget.activeDifficultyLabel ?? '').trim().isEmpty
                                  ? '正在学习'
                                  : widget.activeDifficultyLabel!.trim(),
                              style: TextStyle(
                                color: AppDesignTokens.textPrimary,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      if (active &&
                          dark &&
                          (widget.activeDifficultyLabel ?? '')
                              .trim()
                              .isNotEmpty)
                        Positioned(
                          right: 0,
                          top: 0,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: shell.cardActive,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: shell.borderActive),
                            ),
                            child: Text(
                              widget.activeDifficultyLabel!.trim(),
                              style: TextStyle(
                                color: shell.textSecondary,
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          if (dark) ...<Widget>[
                            Row(
                              children: <Widget>[
                                Icon(
                                  Icons.lock_open_rounded,
                                  size: 16,
                                  color: active
                                      ? shell.textSecondary
                                      : shell.textMuted.withValues(
                                          alpha: textOpacity,
                                        ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  line.startTime,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: active
                                        ? shell.textSecondary
                                        : inactiveStartTimeColor.withValues(
                                            alpha: textOpacity,
                                          ),
                                  ),
                                ),
                                Expanded(
                                  child:
                                      active && widget.onTogglePlaying != null
                                      ? Center(
                                          child: IconButton(
                                            onPressed: widget.onTogglePlaying,
                                            visualDensity:
                                                VisualDensity.compact,
                                            padding: EdgeInsets.zero,
                                            constraints: const BoxConstraints(
                                              minWidth: 36,
                                              minHeight: 36,
                                            ),
                                            icon: Icon(
                                              widget.isPlaying
                                                  ? Icons.pause_rounded
                                                  : Icons.play_arrow_rounded,
                                              color: shell.textPrimary,
                                              size: 26,
                                            ),
                                          ),
                                        )
                                      : const SizedBox.shrink(),
                                ),
                                if (widget.onEditSubtitleLine != null)
                                  IconButton(
                                    tooltip: '改这句字幕',
                                    onPressed: () =>
                                        _beginInlineEdit(originalIndex, line),
                                    visualDensity: VisualDensity.compact,
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(
                                      minWidth: 36,
                                      minHeight: 36,
                                    ),
                                    icon: Icon(
                                      Icons.edit_rounded,
                                      color: shell.textSecondary,
                                      size: 20,
                                    ),
                                  ),
                                Builder(
                                  builder: (BuildContext context) {
                                    final bool bookmarked =
                                        widget.isLineBookmarked?.call(
                                              originalIndex,
                                            ) ??
                                            false;
                                    return IconButton(
                                      tooltip: bookmarked ? '已收藏句子' : '收藏句子',
                                      onPressed: () =>
                                          widget.onBookmarkLine(originalIndex),
                                      visualDensity: VisualDensity.compact,
                                      padding: EdgeInsets.zero,
                                      constraints: const BoxConstraints(
                                        minWidth: 36,
                                        minHeight: 36,
                                      ),
                                      icon: Icon(
                                        bookmarked
                                            ? Icons.favorite_rounded
                                            : Icons.favorite_border_rounded,
                                        color: bookmarked
                                            ? shell.favorite
                                            : shell.textSecondary,
                                        size: 20,
                                      ),
                                    );
                                  },
                                ),
                              ],
                            ),
                          ] else
                            LayoutBuilder(
                              builder:
                                  (BuildContext context, BoxConstraints box) {
                                final bool narrow = box.maxWidth < 340;
                                final double btn = narrow ? 36.0 : 40.0;
                                final Size btnSize = Size(btn, btn);
                                ButtonStyle tonal({
                                  required Color bg,
                                  required Color fg,
                                }) => FilledButton.styleFrom(
                                  backgroundColor: bg,
                                  foregroundColor: fg,
                                  minimumSize: btnSize,
                                  fixedSize: btnSize,
                                  padding: EdgeInsets.zero,
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                );
                                final Color chipIdleBg = dark
                                    ? AppDesignTokens.softGray
                                    : const Color(0xFFF3F4F7);
                                final Color chipIdleFg = dark
                                    ? AppDesignTokens.textSecondary
                                    : const Color(0xFF667085);
                                final Color chipActiveBg = dark
                                    ? AppDesignTokens.successSoft
                                    : const Color(0xFFDFF8C8);
                                final Color chipActiveFg = dark
                                    ? AppDesignTokens.brandGreen
                                    : AppDesignTokens.brandGreenDark;
                                final Color chipInfoBg = dark
                                    ? AppDesignTokens.infoSoft
                                    : const Color(0xFFE8F1FF);
                                final Color chipInfoFg =
                                    AppDesignTokens.primaryBlue;
                                final List<Widget> actions = <Widget>[
                                  FilledButton.tonal(
                                    onPressed: active
                                        ? widget.onTogglePlaying
                                        : () =>
                                              widget.onTapLine(originalIndex),
                                    style: tonal(
                                      bg: active ? chipActiveBg : chipIdleBg,
                                      fg: active ? chipActiveFg : chipInfoFg,
                                    ),
                                    child: Icon(
                                      active && widget.isPlaying
                                          ? Icons.pause_rounded
                                          : Icons.play_arrow_rounded,
                                      size: narrow ? 18 : 22,
                                    ),
                                  ),
                                  if (widget.onAssessLine != null) ...<Widget>[
                                    const SizedBox(width: 4),
                                    IconButton.filledTonal(
                                      key: ValueKey<String>(
                                        'subtitle-line-assess-$originalIndex',
                                      ),
                                      tooltip:
                                          pronunciationUnavailableReason ??
                                          '跟读录音',
                                      onPressed:
                                          pronunciationUnavailableReason ==
                                              null
                                          ? () => widget.onAssessLine!(
                                              originalIndex,
                                            )
                                          : null,
                                      icon: Icon(
                                        Icons.mic_rounded,
                                        size: narrow ? 18 : 20,
                                      ),
                                      style: IconButton.styleFrom(
                                        foregroundColor: chipInfoFg,
                                        backgroundColor: chipIdleBg,
                                        minimumSize: btnSize,
                                        fixedSize: btnSize,
                                        padding: EdgeInsets.zero,
                                        tapTargetSize: MaterialTapTargetSize
                                            .shrinkWrap,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            14,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                  const SizedBox(width: 4),
                                  FilledButton.tonal(
                                    key: ValueKey<String>(
                                      'subtitle-line-loop-$originalIndex',
                                    ),
                                    onPressed: () =>
                                        widget.onLoopFromLine(originalIndex),
                                    style: tonal(
                                      bg: isLooping ? chipActiveBg : chipIdleBg,
                                      fg: isLooping ? chipActiveFg : chipIdleFg,
                                    ),
                                    child: Icon(
                                      Icons.repeat_one_rounded,
                                      size: narrow ? 18 : 22,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Builder(
                                    builder: (BuildContext context) {
                                      final bool bookmarked =
                                          widget.isLineBookmarked?.call(
                                                originalIndex,
                                              ) ??
                                              false;
                                      return FilledButton.tonal(
                                        onPressed: () => widget
                                            .onBookmarkLine(originalIndex),
                                        style: tonal(
                                          bg: bookmarked
                                              ? (dark
                                                    ? AppDesignTokens.dangerSoft
                                                    : const Color(0xFFFFE0E0))
                                              : (dark
                                                    ? const Color(0xFF3A3220)
                                                    : const Color(0xFFFFF7D6)),
                                          fg: bookmarked
                                              ? AppDesignTokens.dangerText
                                              : (dark
                                                    ? const Color(0xFFFFD699)
                                                    : const Color(0xFFB58600)),
                                        ),
                                        child: Icon(
                                          bookmarked
                                              ? Icons.favorite_rounded
                                              : Icons.favorite_border_rounded,
                                          size: narrow ? 18 : 22,
                                        ),
                                      );
                                    },
                                  ),
                                  if (!narrow &&
                                      widget.onEditSubtitleLine !=
                                          null) ...<Widget>[
                                    const SizedBox(width: 4),
                                    Tooltip(
                                      message: '改这句字幕',
                                      child: FilledButton.tonal(
                                        onPressed: () => _beginInlineEdit(
                                          originalIndex,
                                          line,
                                        ),
                                        style: tonal(
                                          bg: chipInfoBg,
                                          fg: chipInfoFg,
                                        ),
                                        child: Icon(
                                          Icons.edit_rounded,
                                          size: narrow ? 18 : 22,
                                        ),
                                      ),
                                    ),
                                  ],
                                  const SizedBox(width: 4),
                                  FilledButton.tonal(
                                    onPressed: () => _openActions(
                                      context,
                                      line,
                                      originalIndex,
                                    ),
                                    style: tonal(
                                      bg: chipIdleBg,
                                      fg: chipIdleFg,
                                    ),
                                    child: Icon(
                                      Icons.more_horiz_rounded,
                                      size: narrow ? 18 : 22,
                                    ),
                                  ),
                                ];
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      line.startTime,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: active
                                            ? (dark
                                                  ? AppDesignTokens.brandGreen
                                                  : const Color(0xFF7E8A82))
                                            : inactiveStartTimeColor.withValues(
                                                alpha: textOpacity,
                                              ),
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    SingleChildScrollView(
                                      scrollDirection: Axis.horizontal,
                                      child: Row(children: actions),
                                    ),
                                  ],
                                );
                              },
                            ),
                          SizedBox(height: dark ? 4 : 8),
                          if (blindHidden) ...<Widget>[
                            Container(
                              height: 14,
                              margin: const EdgeInsets.only(bottom: 8),
                              decoration: BoxDecoration(
                                color: shell.chipIdle,
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            Container(
                              height: 12,
                              width: 180,
                              decoration: BoxDecoration(
                                color: shell.chipIdle.withValues(alpha: 0.7),
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              '点击显示',
                              style: TextStyle(
                                color: shell.textMuted,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ] else if (_inlineEditIndex ==
                              originalIndex) ...<Widget>[
                            _buildInlineEditor(dark: dark, shell: shell),
                          ] else ...<Widget>[
                            Builder(
                              builder: (BuildContext context) {
                                final String en = line.english.trim();
                                final String zh = line.chinese.trim();
                                final bool enIsChineseOnly =
                                    subtitleLooksChineseOnly(en);
                                final bool chineseOnlyMode =
                                    SubtitleDisplayMode.isChineseOnly(
                                      contentMode,
                                    );
                                final bool hideChinese =
                                    SubtitleDisplayMode.isEnglishOnly(
                                      contentMode,
                                    );
                                final bool requireEnglishPrimary =
                                    SubtitleDisplayMode.requiresEnglishPrimary(
                                      contentMode,
                                    );
                                final String usableEnglish =
                                    en.isNotEmpty && !enIsChineseOnly ? en : '';
                                // Default product: English is the hero line;
                                // Chinese is always the smaller secondary line.
                                // Only「中文」hides English on purpose.
                                final bool showEnglishPrimary =
                                    requireEnglishPrimary &&
                                    usableEnglish.isNotEmpty;
                                final String primaryChinese = zh.isNotEmpty
                                    ? zh
                                    : (enIsChineseOnly ? en : '');
                                final bool showChinesePrimary =
                                    chineseOnlyMode &&
                                    primaryChinese.isNotEmpty;
                                // While ZH→EN fill is still running, keep Chinese
                                // readable as temporary primary — not tiny secondary.
                                final bool showChineseTempPrimary =
                                    requireEnglishPrimary &&
                                    usableEnglish.isEmpty &&
                                    !chineseOnlyMode &&
                                    primaryChinese.isNotEmpty;
                                final bool showChineseSecondary =
                                    !blindHidden &&
                                    !hideChinese &&
                                    !chineseOnlyMode &&
                                    primaryChinese.isNotEmpty &&
                                    showEnglishPrimary;

                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    if (showEnglishPrimary)
                                      _karaokeWordLine(
                                        text: formatSubtitleLetterCase(
                                          line.english,
                                          widget.subtitleLetterCase,
                                        ),
                                        active: active,
                                        startTime: line.startTime,
                                        shellColors: dark ? shell : null,
                                        timedWords: line.words,
                                      )
                                    else if (showChinesePrimary ||
                                        showChineseTempPrimary)
                                      Text(
                                        primaryChinese,
                                        style: TextStyle(
                                          fontSize: chineseOnlyFontSize,
                                          fontWeight: active
                                              ? FontWeight.w700
                                              : FontWeight.w600,
                                          color: active
                                              ? (dark
                                                    ? shell.textPrimary
                                                    : const Color(0xFF191C1E))
                                              : inactiveZhTextColor.withValues(
                                                  alpha: textOpacity,
                                                ),
                                          height: 1.35,
                                        ),
                                      ),
                                    if (showChineseSecondary) ...<Widget>[
                                      if (showEnglishPrimary) ...<Widget>[
                                        const _SelectableLineBreak(),
                                        const SizedBox(height: 6),
                                      ],
                                      Text(
                                        primaryChinese,
                                        style: TextStyle(
                                          fontSize: chineseFontSize,
                                          fontWeight: FontWeight.w500,
                                          color: active
                                              ? (dark
                                                    ? shell.textSecondary
                                                    : const Color(0xFF708077))
                                              : inactiveZhTextColor.withValues(
                                                  alpha: textOpacity,
                                                ),
                                          height: 1.4,
                                        ),
                                      ),
                                    ],
                                    if (!blindHidden)
                                      ..._buildLineNote(
                                        line: line,
                                        dark: dark,
                                        shell: shell,
                                        textOpacity: textOpacity,
                                        chineseFontSize: chineseFontSize,
                                      ),
                                  ],
                                );
                              },
                            ),
                            if (!blindHidden)
                              ..._buildSentenceFragments(
                                line: line,
                                dark: dark,
                                shell: shell,
                                textOpacity: textOpacity,
                                chineseFontSize: chineseFontSize,
                                inactiveZhTextColor: inactiveZhTextColor,
                              ),
                            if (!blindHidden && !editingThis)
                              _SubtitleLineStudyHooks(
                                index: originalIndex,
                                active: active,
                                dark: dark,
                                shell: shell,
                                lineText: line.english,
                                onDictation: () =>
                                    widget.onDictationLine(originalIndex),
                                onPractice: () =>
                                    widget.onPracticeLine(originalIndex),
                              ),
                          ],
                          if (widget.episodeId != null)
                            Align(alignment: Alignment.bottomRight, child: SentenceRecordingButton(
                              episodeId: widget.episodeId!, line: line,
                              pauseVideo: () {
                                if (widget.isPlaying) widget.onTogglePlaying?.call();
                              },
                            )),
                          const _SelectableLineBreak(),
                        ],
                      ),
                    ],
                  ),
                ),
              );
              FrameJankMeter.spanAccum('subsrow.build', rowWatch.elapsedMicroseconds);
              return rowTree;
            },
            separatorBuilder: (_, __) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Column(
                children: <Widget>[
                  const SizedBox(height: 4),
                  Divider(
                    key: const ValueKey<String>('subtitle-list-divider'),
                    height: 1,
                    thickness: 1,
                    color: _darkShell
                        ? Colors.transparent
                        : const Color(0xFFE6EBE7),
                  ),
                  const SizedBox(height: 4),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    final Color toolbarColor = _darkShell
        ? StudyShellColors.of(context).textSecondary
        : AppDesignTokens.textSecondary;
    final StudyShellColors shell = StudyShellColors.of(context);
    final bool showBilingualChip =
        (widget.bilingualPipelineLabel?.trim().isNotEmpty ?? false) ||
        widget.showAiCompleteButton;
    return Column(
      children: <Widget>[
        if (widget.chunkHighlighter != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
            child: Row(
              children: <Widget>[
                for (final SubtitleChunkKind kind in SubtitleChunkKind.values) ...<
                  Widget
                >[
                  _ChunkKindToggleChip(
                    kind: kind,
                    selected: _isChunkKindEnabled(kind),
                    onDarkVideo: _darkShell,
                    fallbackColor: toolbarColor,
                    onTap: widget.onToggleChunkKind == null
                        ? null
                        : () => widget.onToggleChunkKind!(kind),
                  ),
                  const SizedBox(width: 6),
                ],
                Expanded(
                  child: Text(
                    '点标签开关高亮 · 语块/词组/生词',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: toolbarColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (showBilingualChip)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: _darkShell
                    ? shell.chipIdle
                    : const Color(0xFFF2F6F3),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: _darkShell
                      ? shell.border
                      : const Color(0xFFE1E7E1),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Icon(
                          Icons.subtitles_outlined,
                          size: 18,
                          color: _darkShell
                              ? shell.textSecondary
                              : AppDesignTokens.textSecondary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            widget.bilingualPipelineLabel?.trim().isNotEmpty ??
                                    false
                                ? widget.bilingualPipelineLabel!.trim()
                                : '单语字幕可补全',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: _darkShell
                                  ? shell.textPrimary
                                  : AppDesignTokens.textPrimary,
                            ),
                          ),
                        ),
                        if (widget.showAiCompleteButton &&
                            widget.onAiComplete != null) ...<Widget>[
                          const SizedBox(width: 6),
                          FilledButton(
                            key: const ValueKey<String>(
                              'bilingual-ai-complete',
                            ),
                            onPressed: widget.onAiComplete,
                            style: FilledButton.styleFrom(
                              backgroundColor: shell.accent,
                              foregroundColor: Colors.white,
                              minimumSize: const Size(0, 34),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            child: const Text(
                              'AI 补全',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                        if (widget.onCancelBilingualPipeline !=
                            null) ...<Widget>[
                          const SizedBox(width: 4),
                          IconButton(
                            key: const ValueKey<String>(
                              'bilingual-pipeline-cancel',
                            ),
                            tooltip: '取消',
                            onPressed: widget.onCancelBilingualPipeline,
                            icon: Icon(
                              Icons.close_rounded,
                              color: _darkShell
                                  ? shell.textMuted
                                  : AppDesignTokens.textSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                    if ((widget.bilingualPipelineLabel?.trim().isNotEmpty ??
                            false) ||
                        widget.bilingualPipelineProgressValue !=
                            null) ...<Widget>[
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          key: const ValueKey<String>(
                            'bilingual-pipeline-progress',
                          ),
                          // null value = indeterminate while waiting for %.
                          value: widget.bilingualPipelineProgressValue,
                          minHeight: 4,
                          backgroundColor: _darkShell
                              ? shell.progressTrack
                              : const Color(0xFFE1E7E1),
                          color: shell.accent,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        if (widget.showInlineToolbarActions)
          Align(
            alignment: Alignment.centerRight,
            child: Wrap(
              alignment: WrapAlignment.end,
              spacing: 0,
              runSpacing: 0,
              children: <Widget>[
                TextButton.icon(
                  onPressed: () {
                    _autoFollowCurrentLine = true;
                    _scheduleScrollToActiveLine();
                  },
                  icon: Icon(Icons.my_location_rounded, color: toolbarColor),
                  label: Text('定位当前', style: TextStyle(color: toolbarColor)),
                ),
                if (widget.onStartProofread != null)
                  TextButton.icon(
                    onPressed: widget.onStartProofread,
                    icon: Icon(Icons.fact_check_outlined, color: toolbarColor),
                    label: Text('逐行校对', style: TextStyle(color: toolbarColor)),
                  ),
                if (widget.onRerecognizeEnglish != null)
                  TextButton.icon(
                    onPressed: widget.onRerecognizeEnglish,
                    icon: Icon(
                      Icons.record_voice_over_rounded,
                      color: toolbarColor,
                    ),
                    label: Text(
                      '重新识别英文',
                      style: TextStyle(color: toolbarColor),
                    ),
                  ),
                if (widget.onRerecognizeChinese != null)
                  TextButton.icon(
                    onPressed: widget.onRerecognizeChinese,
                    icon: Icon(Icons.translate_rounded, color: toolbarColor),
                    label: Text(
                      '重新识别中文',
                      style: TextStyle(color: toolbarColor),
                    ),
                  ),
                if (widget.onRerecognizeEnglish == null &&
                    widget.onRerecognizeChinese == null &&
                    widget.onRegenerateAiSubtitles != null)
                  TextButton.icon(
                    onPressed: widget.onRegenerateAiSubtitles,
                    icon: Icon(Icons.refresh_rounded, color: toolbarColor),
                    label: Text('重新识别', style: TextStyle(color: toolbarColor)),
                  ),
                if (widget.onRerecognizeEnglish == null &&
                    widget.onRerecognizeChinese == null &&
                    widget.onResetEpisodeSubtitles != null)
                  TextButton.icon(
                    onPressed: widget.onResetEpisodeSubtitles,
                    icon: Icon(
                      Icons.restart_alt_rounded,
                      color: toolbarColor,
                    ),
                    label: Text('重新识别', style: TextStyle(color: toolbarColor)),
                  ),
              ],
            ),
          ),
        Expanded(child: list),
      ],
    );
  }

  Future<String?> _askEnglishEdit(
    BuildContext context,
    PlayerSubtitleLine line,
  ) async {
    final TextEditingController controller = TextEditingController(
      text: line.english,
    );
    final String? edited = await showDialog<String>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          scrollable: true,
          title: const Text('改正英文'),
          content: TextField(
            controller: controller,
            autofocus: true,
            minLines: 2,
            maxLines: 5,
            decoration: InputDecoration(
              hintText: '按视频里的句子修改',
              helperText: line.chinese.trim().isEmpty ? null : line.chinese,
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.of(context).pop(controller.text.trim()),
              child: const Text('保存'),
            ),
          ],
        );
      },
    );
    controller.dispose();
    return edited;
  }

  Future<({String english, String chinese})?> _askSubtitleEdit(
    BuildContext context,
    PlayerSubtitleLine line,
  ) async {
    final TextEditingController englishController = TextEditingController(
      text: line.english,
    );
    final TextEditingController chineseController = TextEditingController(
      text: line.chinese,
    );
    final ({String english, String chinese})? edited =
        await showDialog<({String english, String chinese})>(
          context: context,
          builder: (BuildContext context) {
            return AlertDialog(
              scrollable: true,
              title: const Text('手工修改字幕'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    TextField(
                      controller: englishController,
                      autofocus: true,
                      minLines: 2,
                      maxLines: 5,
                      decoration: const InputDecoration(
                        labelText: '英文',
                        hintText: '按视频里的句子修改',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: chineseController,
                      minLines: 2,
                      maxLines: 5,
                      decoration: const InputDecoration(
                        labelText: '中文',
                        hintText: '可同步改正译文',
                      ),
                    ),
                  ],
                ),
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(context).pop((
                    english: englishController.text.trim(),
                    chinese: chineseController.text.trim(),
                  )),
                  child: const Text('保存'),
                ),
              ],
            );
          },
        );
    englishController.dispose();
    chineseController.dispose();
    return edited;
  }

  Future<String?> _askLineNote(
    BuildContext context,
    PlayerSubtitleLine line,
  ) async {
    final String existing = (widget.lineNotesByStartMs[line.startMs] ?? '')
        .trim();
    final TextEditingController controller = TextEditingController(
      text: existing,
    );
    final String? edited = await showDialog<String>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          scrollable: true,
          title: Text(existing.isEmpty ? '手工做笔记' : '编辑笔记'),
          content: TextField(
            controller: controller,
            autofocus: true,
            minLines: 3,
            maxLines: 8,
            decoration: InputDecoration(
              hintText: '写下这句的学习笔记、考点或联想…',
              helperText: line.english.trim().isEmpty ? null : line.english,
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('取消'),
            ),
            if (existing.isNotEmpty)
              TextButton(
                onPressed: () => Navigator.of(context).pop(''),
                child: const Text('清除'),
              ),
            FilledButton(
              onPressed: () =>
                  Navigator.of(context).pop(controller.text.trim()),
              child: const Text('保存'),
            ),
          ],
        );
      },
    );
    controller.dispose();
    return edited;
  }

  Future<void> _openActions(
    BuildContext context,
    PlayerSubtitleLine line,
    int index,
  ) async {
    final String? action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: AppDesignTokens.appWhite,
      builder: (BuildContext context) {
        return SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                ListTile(
                  leading: const Icon(Icons.bookmark_add_outlined),
                  title: const Text('收藏句子'),
                  subtitle: const Text('保存到句子库，便于复习'),
                  onTap: () => Navigator.of(context).pop('bookmark'),
                ),
                ListTile(
                  leading: const Icon(Icons.copy_all_rounded),
                  title: const Text('复制英文'),
                  onTap: () => Navigator.of(context).pop('copy-en'),
                ),
                ListTile(
                  leading: const Icon(Icons.translate_rounded),
                  title: const Text('复制中英双语'),
                  onTap: () => Navigator.of(context).pop('copy-bi'),
                ),
                ListTile(
                  leading: const Icon(Icons.psychology_alt_outlined),
                  title: const Text('随时问伴读'),
                  subtitle: const Text('结合台词上下文答疑（伴读侧路）'),
                  onTap: () => Navigator.of(context).pop('ai-explain'),
                ),
                ListTile(
                  leading: const Icon(Icons.auto_awesome_outlined),
                  title: const Text('AI 语法解析'),
                  subtitle: const Text('句子结构、时态与要点卡片'),
                  onTap: () => Navigator.of(context).pop('ai-grammar'),
                ),
                if (widget.onResegment != null) ...<Widget>[
                  ListTile(
                    leading: const Icon(Icons.content_cut),
                    title: const Text('AI 拆分字幕'),
                    onTap: () => Navigator.of(context).pop('split'),
                  ),
                  for (int count = 2; count <= 4 && index + count <= widget.lines.length; count++)
                    ListTile(
                      leading: const Icon(Icons.merge_type),
                      title: Text('AI 合并从这里开始的 $count 段字幕'),
                      onTap: () => Navigator.of(context).pop('merge:$count'),
                    ),
                ],
                if (widget.onEditSubtitleLine != null ||
                    widget.onEditEnglishLine != null)
                  ListTile(
                    leading: const Icon(Icons.edit_outlined),
                    title: const Text('改这句字幕'),
                    subtitle: const Text('在句子里直接改英文/中文，边看边改'),
                    onTap: () => Navigator.of(context).pop('edit-subtitle'),
                  ),
                if (widget.onEditLineNote != null)
                  ListTile(
                    leading: const Icon(Icons.sticky_note_2_outlined),
                    title: Text(
                      (widget.lineNotesByStartMs[line.startMs] ?? '')
                              .trim()
                              .isEmpty
                          ? '手工做笔记'
                          : '编辑笔记',
                    ),
                    subtitle: const Text('为本句写下学习笔记'),
                    onTap: () => Navigator.of(context).pop('edit-note'),
                  ),
                if (widget.onRegenerateAiLine != null)
                  ListTile(
                    leading: const Icon(Icons.refresh_rounded),
                    title: const Text('AI 重新生成当前句'),
                    subtitle: const Text('只替换这一句，失败时保留原句'),
                    trailing: _regeneratingAiLineIndex == index
                        ? const SizedBox.square(
                            dimension: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : null,
                    enabled: _regeneratingAiLineIndex == null,
                    onTap: _regeneratingAiLineIndex == null
                        ? () => Navigator.of(context).pop('regenerate-ai-line')
                        : null,
                  ),
                ListTile(
                  leading: const Icon(Icons.repeat_one_rounded),
                  title: const Text('从这里开始循环'),
                  onTap: () => Navigator.of(context).pop('loop'),
                ),
                ListTile(
                  leading: Icon(
                    Icons.edit_note_rounded,
                    color: AppDesignTokens.navAccent,
                  ),
                  title: const Text('听写'),
                  subtitle: const Text('加入听写队列并打开本句听写'),
                  onTap: () => Navigator.of(context).pop('dictation'),
                ),
                ListTile(
                  leading: Icon(
                    Icons.menu_book_rounded,
                    color: AppDesignTokens.navAccent,
                  ),
                  title: const Text('练习'),
                  subtitle: const Text('对本句做挖空 / 跟读练习'),
                  onTap: () => Navigator.of(context).pop('practice'),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (!context.mounted || action == null) {
      return;
    }

    switch (action) {
      case 'bookmark':
        widget.onBookmarkLine(index);
        return;
      case 'copy-en':
        await Clipboard.setData(ClipboardData(text: line.english));
        if (!context.mounted) {
          return;
        }
        _showMessage(context, '已复制英文');
        return;
      case 'copy-bi':
        await Clipboard.setData(
          ClipboardData(text: '${line.english}\n${line.chinese}'),
        );
        if (!context.mounted) {
          return;
        }
        _showMessage(context, '已复制中英双语');
        return;
      case 'loop':
        widget.onLoopFromLine(index);
        return;
      case 'dictation':
        widget.onDictationLine(index);
        return;
      case 'practice':
        widget.onPracticeLine(index);
        return;
      case 'split':
        await widget.onResegment?.call(index, 1);
        return;
      case 'merge:2':
      case 'merge:3':
      case 'merge:4':
        await widget.onResegment?.call(index, int.parse(action!.split(':').last));
        return;
      case 'ai-explain':
        widget.onAiExplain(index);
        return;
      case 'ai-grammar':
        unawaited(
          showAiGrammarAnalysisSheet(
            context,
            english: line.english,
            chinese: line.chinese,
            episodeId: widget.episodeId ?? '',
          ),
        );
        return;
      case 'edit-en':
        if (widget.isPlaying) {
          widget.onTogglePlaying?.call();
        }
        final String? edited = await _askEnglishEdit(context, line);
        if (!context.mounted || edited == null || edited.isEmpty) {
          return;
        }
        await widget.onEditEnglishLine?.call(index, edited);
        return;
      case 'edit-subtitle':
        if (widget.onEditSubtitleLine != null) {
          _beginInlineEdit(index, line);
          return;
        }
        if (widget.isPlaying) {
          widget.onTogglePlaying?.call();
        }
        final String? editedEn = await _askEnglishEdit(context, line);
        if (!context.mounted || editedEn == null || editedEn.isEmpty) {
          return;
        }
        await widget.onEditEnglishLine?.call(index, editedEn);
        return;
      case 'edit-note':
        if (widget.onEditLineNote == null) {
          return;
        }
        if (widget.isPlaying) {
          widget.onTogglePlaying?.call();
        }
        final String? note = await _askLineNote(context, line);
        if (!context.mounted || note == null) {
          return;
        }
        await widget.onEditLineNote!(index, note);
        return;
      case 'regenerate-ai-line':
        final Future<void> Function(int index)? regenerate =
            widget.onRegenerateAiLine;
        if (regenerate == null || _regeneratingAiLineIndex != null) return;
        setState(() {
          _regeneratingAiLineIndex = index;
        });
        try {
          await regenerate(index);
        } finally {
          if (mounted) {
            setState(() {
              _regeneratingAiLineIndex = null;
            });
          }
        }
        return;
    }
  }

  void _clearPhraseSelection({bool notify = true}) {
    if (_phraseAnchorLine == null && _phraseAnchorIndex == null) return;
    if (!notify) {
      _phraseAnchorLine = null;
      _phraseAnchorIndex = null;
      return;
    }
    if (!mounted) {
      _phraseAnchorLine = null;
      _phraseAnchorIndex = null;
      return;
    }
    setState(() {
      _phraseAnchorLine = null;
      _phraseAnchorIndex = null;
    });
  }

  void _beginPhraseSelection(String lineText, int index) {
    setState(() {
      _phraseAnchorLine = lineText;
      _phraseAnchorIndex = index;
    });
    _showMessage(context, '已选起点，再点一个词组成短语');
  }

  void _openPhraseOrWordLookup({
    required BuildContext wordContext,
    required String lineText,
    required String contextTime,
    required List<_WordToken> tokens,
    required int index,
  }) {
    final int? anchor = _phraseAnchorIndex;
    final String? anchorLine = _phraseAnchorLine;
    // Manual long-press range always wins.
    if (anchorLine == lineText && anchor != null && anchor != index) {
      final int start = math.min(anchor, index);
      final int end = math.max(anchor, index);
      final String phrase = tokens
          .sublist(start, end + 1)
          .map((_WordToken t) => t.value)
          .join(' ');
      _clearPhraseSelection(notify: false);
      _toggleDictionaryOverlay(
        wordContext,
        phrase,
        lineText,
        '$lineText-phrase-$start-$end',
        contextTime,
      );
      return;
    }
    _clearPhraseSelection(notify: false);
    // Auto-detected chunk/phrase/usage → open whole span so favorite enters review.
    final SubtitleChunkSpan? chunkSpan = _visibleChunkSpan(
      widget.chunkHighlighter?.matchLine(lineText)[index],
    );
    if (chunkSpan != null &&
        chunkSpan.start >= 0 &&
        chunkSpan.endExclusive <= tokens.length &&
        chunkSpan.endExclusive > chunkSpan.start) {
      final String phrase = tokens
          .sublist(chunkSpan.start, chunkSpan.endExclusive)
          .map((_WordToken t) => t.value)
          .join(' ');
      _toggleDictionaryOverlay(
        wordContext,
        phrase,
        lineText,
        '$lineText-chunk-${chunkSpan.start}-${chunkSpan.endExclusive}',
        contextTime,
      );
      return;
    }
    _toggleDictionaryOverlay(
      wordContext,
      tokens[index].value,
      lineText,
      '$lineText-$index',
      contextTime,
    );
  }

  /// 激活行的词条单独订阅词级通知器：换词时只重建这一行的 Wrap，
  /// 其余行与整张表都不参与重建（实测整页重建约 40ms，是掉帧主因）。
  Widget _karaokeWordLine({
    required String text,
    required bool active,
    required String startTime,
    StudyShellColors? shellColors,
    List<PlayerSubtitleWord> timedWords = const <PlayerSubtitleWord>[],
  }) {
    final ValueListenable<int>? listenable = widget.wordHighlight;
    if (!active || listenable == null) {
      return _buildWordLine(
        text,
        active ? widget.currentWordIndex : null,
        active,
        startTime,
        shellColors: shellColors,
        timedWords: timedWords,
      );
    }
    return ValueListenableBuilder<int>(
      valueListenable: listenable,
      builder: (BuildContext context, int wordIndex, Widget? _) {
        return _buildWordLine(
          text,
          wordIndex,
          active,
          startTime,
          shellColors: shellColors,
          timedWords: timedWords,
        );
      },
    );
  }

  Widget _buildWordLine(
    String text,
    int? highlightIndex,
    bool active,
    String contextTime, {
    StudyShellColors? shellColors,
    List<PlayerSubtitleWord> timedWords = const <PlayerSubtitleWord>[],
  }) {
    // Prefer timed ASR words when they match space-split chips 1:1 — after
    // sentence merge this keeps karaoke index on a visible token.
    final List<String> spaceTokens = text
        .split(RegExp(r'\s+'))
        .where((String rawWord) => rawWord.isNotEmpty)
        .toList(growable: false);
    final List<_WordToken> tokens = spaceTokens
        .map((String word) => _WordToken(value: word))
        .toList(growable: false);
    final StudyShellColors? shell = shellColors;
    final int? phraseAnchor =
        _phraseAnchorLine == text ? _phraseAnchorIndex : null;
    final Map<int, SubtitleChunkSpan> chunkHits =
        widget.chunkHighlighter?.matchLine(text) ??
        const <int, SubtitleChunkSpan>{};
    final List<LineCueRange> patternRanges =
        LineLessonCatalog.current.cueRanges(text);
    final List<int> tokenStarts = <int>[];
    int tokenSearch = 0;
    for (final String word in spaceTokens) {
      final int found = text.indexOf(word, tokenSearch);
      final int start = found < 0 ? tokenSearch : found;
      tokenStarts.add(start);
      tokenSearch = start + word.length;
    }

    return Wrap(
      spacing: 4,
      runSpacing: 4,
      children: tokens
          .asMap()
          .entries
          .map((MapEntry<int, _WordToken> entry) {
            final int index = entry.key;
            final _WordToken token = entry.value;
            final bool karaoke =
                active &&
                widget.highlightWords &&
                highlightIndex != null &&
                index == highlightIndex;
            final bool phraseSelected = phraseAnchor != null &&
                index == phraseAnchor;
            final SubtitleChunkSpan? chunkSpan =
                _visibleChunkSpan(chunkHits[index]);
            // 「生词」chip gates word-book favorites (and highlighter vocab spans).
            final SubtitleVocabMark vocabMark =
                !_isChunkKindEnabled(SubtitleChunkKind.vocab)
                ? SubtitleVocabMark.none
                : SubtitleVocabularyHighlight.resolve(
                    rawToken: token.value,
                    savedWords: widget.savedVocabularyWords,
                    learnedWords: widget.learnedVocabularyWords,
                    keyWords: widget.keyVocabularyWords,
                  );
            final bool showMarkChip =
                chunkSpan != null && index == chunkSpan.start;
            final bool showVocabChip =
                !showMarkChip && vocabMark == SubtitleVocabMark.saved;
            final Color baseWordColor =
                shell?.textPrimary ?? AppDesignTokens.textPrimary;
            final Color vocabWordColor = SubtitleVocabularyHighlight.textColor(
              vocabMark,
              fallback: baseWordColor,
              onDarkVideo: false,
            );
            final Color chunkWordColor = chunkSpan == null
                ? vocabWordColor
                : SubtitleChunkHighlighter.textColor(
                    chunkSpan.kind,
                    fallback: vocabWordColor,
                    onDarkVideo: false,
                  );
            final Color wordColor = karaoke &&
                    vocabMark == SubtitleVocabMark.none &&
                    chunkSpan == null
                ? SubtitleWordHighlightStyle.textColor(
                    widget.subtitleWordHighlightStyle,
                    highlighted: true,
                    fallback: chunkWordColor,
                  )
                : vocabMark != SubtitleVocabMark.none
                ? vocabWordColor
                : chunkWordColor;
            final Color vocabFill = SubtitleVocabularyHighlight.fill(
              vocabMark,
              onDarkVideo: false,
            );
            final Color chunkFill = chunkSpan == null
                ? Colors.transparent
                : SubtitleChunkHighlighter.fill(
                    chunkSpan.kind,
                    onDarkVideo: false,
                  );
            final Color karaokeFill = SubtitleWordHighlightStyle.background(
              widget.subtitleWordHighlightStyle,
              highlighted: karaoke,
            );
            final Color phraseFill = phraseSelected
                ? const Color(0xFFD6ECFF)
                : Colors.transparent;
            final bool patternToken = index < tokenStarts.length &&
                LineLessonCatalog.rangesCover(
                  patternRanges,
                  tokenStarts[index],
                  tokenStarts[index] + token.value.length,
                );
            final Color highlightFill = phraseSelected
                ? phraseFill
                : vocabMark != SubtitleVocabMark.none
                ? vocabFill
                : chunkSpan != null
                ? chunkFill
                : patternToken
                ? linePatternFill
                : karaokeFill;
            final Color karaokeBorder = SubtitleWordHighlightStyle.borderColor(
              widget.subtitleWordHighlightStyle,
              highlighted: karaoke,
            );
            final Color vocabBorder = SubtitleVocabularyHighlight.border(
              vocabMark,
              onDarkVideo: false,
            );
            final Color highlightBorder = phraseSelected
                ? AppDesignTokens.primaryBlueDark
                : karaoke
                ? karaokeBorder
                : vocabBorder;
            final TextDecoration? highlightDecoration =
                SubtitleWordHighlightStyle.textDecoration(
                  widget.subtitleWordHighlightStyle,
                  highlighted: karaoke,
                );
            final Color? highlightDecorationColor =
                SubtitleWordHighlightStyle.textDecorationColor(
                  widget.subtitleWordHighlightStyle,
                  highlighted: karaoke,
                );
            final double borderWidth = phraseSelected
                ? 1.5
                : karaoke
                ? SubtitleWordHighlightStyle.borderWidth(
                    widget.subtitleWordHighlightStyle,
                    highlighted: karaoke,
                    width: widget.subtitleWordHighlightBorderWidth,
                  )
                : 0;

            return Builder(
              builder: (BuildContext wordContext) {
                return InkWell(
                  // Long-press starts phrase range; favorite only via word card.
                  onLongPress: () => _beginPhraseSelection(text, index),
                  onTap: () => _openPhraseOrWordLookup(
                    wordContext: wordContext,
                    lineText: text,
                    contextTime: contextTime,
                    tokens: tokens,
                    index: index,
                  ),
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    key: karaoke ? _activeWordKey : null,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 3,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      color: highlightFill,
                      border: Border.all(
                        color: highlightBorder,
                        width: borderWidth,
                      ),
                    ),
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: <Widget>[
                        Text(
                          token.value,
                          style: TextStyle(
                            fontSize: active
                                ? _activeEnglishFontSize * widget.fontScale
                                : _inactiveEnglishFontSize * widget.fontScale,
                            fontWeight: SubtitleVocabularyHighlight.fontWeight(
                              vocabMark,
                              karaoke: karaoke,
                              activeLine: active,
                            ),
                            color: wordColor,
                            decoration: highlightDecoration,
                            decorationColor: highlightDecorationColor,
                            decorationThickness:
                                karaoke &&
                                    (shell != null ||
                                        widget.subtitleWordHighlightStyle ==
                                            '下划线')
                                ? 2
                                : null,
                            height: 1.28,
                          ),
                        ),
                        if (showMarkChip || showVocabChip)
                          Positioned(
                            left: 0,
                            top: -9,
                            child: IgnorePointer(
                              child: _SubtitleMarkTag(
                                label: showVocabChip
                                    ? SubtitleChunkKind.vocab.labelCn
                                    : chunkSpan!.kind.labelCn,
                                color: SubtitleChunkHighlighter.textColor(
                                  showVocabChip
                                      ? SubtitleChunkKind.vocab
                                      : chunkSpan!.kind,
                                  fallback: wordColor,
                                  onDarkVideo: false,
                                ),
                              ),
                            ),
                          ),
                        if (index != tokens.length - 1)
                          const Positioned(
                            right: -1,
                            bottom: 0,
                            child: IgnorePointer(child: Text(' ')),
                          ),
                      ],
                    ),
                  ),
                );
              },
            );
          })
          .toList(growable: false),
    );
  }

  void _showMessage(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

class _WordToken {
  const _WordToken({required this.value});

  final String value;
}

class _SelectableLineBreak extends StatelessWidget {
  const _SelectableLineBreak();

  @override
  Widget build(BuildContext context) {
    return const IgnorePointer(
      child: SizedBox(
        height: 0.01,
        child: Text(
          '\n',
          style: TextStyle(
            fontSize: 1,
            height: 0.01,
            color: Colors.transparent,
          ),
        ),
      ),
    );
  }
}

class _SubtitlePlaceholder extends StatelessWidget {
  const _SubtitlePlaceholder({
    required this.icon,
    required this.title,
    required this.body,
    required this.showAiGenerateSubtitles,
    required this.generatingAiSubtitles,
    required this.progressValue,
    required this.progressText,
    required this.previewText,
    required this.errorText,
    required this.onGenerateAiSubtitles,
    this.studyDarkStyle = false,
  });

  final IconData icon;
  final String title;
  final String body;
  final bool showAiGenerateSubtitles;
  final bool generatingAiSubtitles;
  final double? progressValue;
  final String? progressText;
  final String? previewText;
  final String? errorText;
  final VoidCallback? onGenerateAiSubtitles;
  final bool studyDarkStyle;

  @override
  Widget build(BuildContext context) {
    final StudyShellColors shell = StudyShellColors.of(context);
    final Color titleColor = studyDarkStyle
        ? shell.textPrimary
        : const Color(0xFF53625A);
    final Color bodyColor = studyDarkStyle
        ? shell.textSecondary
        : const Color(0xFF7E8A82);
    final Color iconColor = studyDarkStyle
        ? shell.textMuted
        : const Color(0xFF9AA69E);

    // Phone study pane is short; progress + preview + CTA used to overflow
    // by ~26px (yellow/black stripes). Scroll + compact generating layout.
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final bool tight = constraints.hasBoundedHeight &&
            constraints.maxHeight < 280;
        final bool generating = generatingAiSubtitles;
        final double minHeight = constraints.hasBoundedHeight
            ? constraints.maxHeight
            : 0;
        return SingleChildScrollView(
          padding: EdgeInsets.symmetric(
            horizontal: 20,
            vertical: tight ? 10 : 16,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: minHeight),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (!generating || !tight)
                  Icon(icon, size: tight ? 28 : 34, color: iconColor),
                if (!generating || !tight) SizedBox(height: tight ? 8 : 12),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: tight ? 16 : 18,
                    fontWeight: FontWeight.w800,
                    color: titleColor,
                  ),
                ),
                if (!generating) ...<Widget>[
                  SizedBox(height: tight ? 6 : 8),
                  Text(
                    body,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.45,
                      color: bodyColor,
                    ),
                  ),
                ],
                if (showAiGenerateSubtitles) ...<Widget>[
                  SizedBox(height: tight ? 10 : 14),
                  if (!generating &&
                      (errorText?.isNotEmpty ?? false)) ...<Widget>[
                    SizedBox(
                      width: 320,
                      child: Text(
                        '识别失败：$errorText',
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 13,
                          height: 1.45,
                          color: Color(0xFFFF6B6B),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (generating) ...<Widget>[
                    SizedBox(
                      width: 240,
                      child: LinearProgressIndicator(
                        value: progressValue,
                        color: shell.accent,
                        backgroundColor: shell.progressTrack,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      progressText ?? '云端正在生成字幕…',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: titleColor,
                      ),
                    ),
                    const SizedBox(height: 6),
                    SizedBox(
                      width: 300,
                      child: Text(
                        previewText?.isNotEmpty ?? false
                            ? previewText!
                            : '排队识别中，完成后会出现可跟读字幕',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.4,
                          color: bodyColor,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  FilledButton.icon(
                    key: const ValueKey<String>('study-asr-generate'),
                    onPressed:
                        generating ? null : onGenerateAiSubtitles,
                    style: FilledButton.styleFrom(
                      backgroundColor: shell.accent,
                      foregroundColor: Colors.white,
                      padding: EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: tight ? 10 : 14,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    icon: Icon(
                      generating
                          ? Icons.hourglass_top_rounded
                          : Icons.mic_rounded,
                    ),
                    label: Text(
                      generating ? '正在语音识别生成字幕...' : '语音识别生成字幕',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SubtitleMarkTag extends StatelessWidget {
  const _SubtitleMarkTag({
    required this.label,
    required this.color,
  });

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 0.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 8,
          height: 1.1,
          fontWeight: FontWeight.w800,
          color: color,
        ),
      ),
    );
  }
}

class _ChunkKindToggleChip extends StatelessWidget {
  const _ChunkKindToggleChip({
    required this.kind,
    required this.selected,
    required this.onDarkVideo,
    required this.fallbackColor,
    this.onTap,
  });

  final SubtitleChunkKind kind;
  final bool selected;
  final bool onDarkVideo;
  final Color fallbackColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final Color fill = SubtitleChunkHighlighter.fill(
      kind,
      onDarkVideo: onDarkVideo,
    );
    final Color ink = SubtitleChunkHighlighter.textColor(
      kind,
      fallback: fallbackColor,
      onDarkVideo: onDarkVideo,
    );
    final StudyShellColors shell = StudyShellColors.of(context);
    final BorderRadius radius = BorderRadius.circular(999);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: selected ? fill : Colors.transparent,
            borderRadius: radius,
            border: Border.all(
              color: selected
                  ? ink.withValues(alpha: 0.55)
                  : (onDarkVideo ? shell.border : const Color(0xFFD0D5DD)),
              width: 1.2,
            ),
          ),
          child: Text(
            kind.labelCn,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: selected
                  ? ink
                  : (onDarkVideo ? shell.textMuted : fallbackColor)
                      .withValues(alpha: selected ? 1 : 0.72),
            ),
          ),
        ),
      ),
    );
  }
}

/// Coral AE line hooks: 听写 + 练习 (confirm: 03-player-entries / prefs).
/// Active line uses the same compact chip size as other lines; icons go red.
class _SubtitleLineStudyHooks extends StatelessWidget {
  const _SubtitleLineStudyHooks({
    required this.index,
    required this.active,
    required this.dark,
    required this.shell,
    required this.onDictation,
    required this.onPractice,
    required this.lineText,
  });

  final int index;
  final bool active;
  final bool dark;
  final StudyShellColors shell;
  final String lineText;
  final VoidCallback onDictation;
  final VoidCallback onPractice;

  @override
  Widget build(BuildContext context) {
    final Color idleFg =
        dark ? shell.textSecondary : AppDesignTokens.textSecondary;
    final Color idleBg = dark ? shell.surfaceRaised : AppDesignTokens.softGray;
    final Color idleBorder = dark ? shell.border : AppDesignTokens.borderGray;
    final Color redIcon = AppDesignTokens.dangerText;
    final Color chipFg = active ? redIcon : idleFg;
    final Color chipBg = active
        ? (dark ? AppDesignTokens.dangerSoft : AppDesignTokens.dangerSoft)
        : idleBg;
    final Color chipBorder = active
        ? redIcon.withValues(alpha: dark ? 0.45 : 0.35)
        : idleBorder;

    return Padding(
      padding: EdgeInsets.only(top: active ? 10 : 8),
      child: Row(
        children: <Widget>[
          _SubtitleLineHookChip(
            key: ValueKey<String>('subtitle-line-dictation-$index'),
            icon: Icons.edit_note_rounded,
            label: '听写',
            foreground: chipFg,
            iconColor: active ? redIcon : idleFg,
            background: chipBg,
            border: chipBorder,
            onTap: onDictation,
          ),
          const SizedBox(width: 8),
          _SubtitleLineHookChip(
            key: ValueKey<String>('subtitle-line-practice-$index'),
            icon: Icons.menu_book_rounded,
            label: '练习',
            foreground: chipFg,
            iconColor: active ? redIcon : idleFg,
            background: chipBg,
            border: chipBorder,
            onTap: onPractice,
          ),
          const SizedBox(width: 8),
          _SubtitleLineHookChip(
            key: ValueKey<String>('subtitle-line-lesson-$index'),
            icon: Icons.highlight_alt_rounded,
            label: LineLessonCatalog.current
                    .matchSentence(lineText)
                    .patterns
                    .isEmpty
                ? '词句'
                : '句型',
            foreground: chipFg,
            iconColor: active ? redIcon : linePatternInk,
            background: chipBg,
            border: chipBorder,
            onTap: () => showLineLesson(context, lineText),
          ),
        ],
      ),
    );
  }
}

class _SubtitleLineHookChip extends StatelessWidget {
  const _SubtitleLineHookChip({
    required this.icon,
    required this.label,
    required this.foreground,
    required this.background,
    required this.border,
    required this.onTap,
    this.iconColor,
    super.key,
  });

  final IconData icon;
  final String label;
  final Color foreground;
  final Color? iconColor;
  final Color background;
  final Color border;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: background,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 15, color: iconColor ?? foreground),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  color: foreground,
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
