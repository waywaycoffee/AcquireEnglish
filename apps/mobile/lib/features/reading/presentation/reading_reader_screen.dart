import '../../shared/presentation/mastery_fx.dart';
import '../../phrases/presentation/chunk_studio.dart';
import '../../ai_tutor/presentation/page_companion.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'reading_companion_screen.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_ce/hive.dart';
import 'package:media_kit/media_kit.dart';
import '../../sync/data/acquire_api_client.dart';

import '../../authentication/presentation/account_storage.dart';
import '../../authentication/presentation/auth_session.dart';
import '../../home/presentation/learning_dashboard_provider.dart';
import '../../daily_path/data/today_journey_store.dart';
import '../../daily_path/domain/course_plan.dart';
import '../../daily_path/domain/reading_course_splitter.dart';
import '../../daily_path/presentation/course_unit_quiz_screen.dart';
import '../../daily_path/presentation/enable_course_mode_sheet.dart';
import '../../daily_review/data/word_encounter_store.dart';
import '../../daily_review/presentation/foundation_media_video_sheet.dart';
import '../../learning_modules/assessment_panel.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../ai_tutor/data/companion_teach_queue_store.dart';
import '../../ai_tutor/presentation/companion_ball_controller.dart';
import '../../ai_tutor/presentation/companion_proactive_teach.dart';
import '../../ai_tutor/presentation/immersive_tutor_launch.dart';
import '../../player/presentation/widgets/ai_grammar_analysis_sheet.dart';
import '../../player/presentation/widgets/subtitle_chunk_highlight.dart';
import '../../digital_human/data/oral_coach_pipeline_client.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../shared/data/word_lookup_service.dart';
import '../../shared/presentation/book_page_flip.dart';
import '../../shared/presentation/book_paginator.dart';
import '../../shared/data/word_pronunciation_service.dart';
import '../../membership/presentation/member_access_actions.dart';
import '../../membership/presentation/premium_gate.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';
import '../../shared/presentation/word_lookup_popup.dart';
import '../../words/data/offline_word_dictionary.dart';
import '../../words/domain/foundation_media.dart';
import '../../words/presentation/foundation_media_provider.dart';
import '../../words/presentation/learned_vocabulary_provider.dart';
import '../../words/presentation/learner_level_provider.dart';
import '../../words/presentation/vocab_preview_sheet.dart';
import '../../words/presentation/word_book_provider.dart';
import '../data/reading_continuous_tts.dart';
import '../data/reading_narration.dart';
import '../data/reading_gloss.dart';
import '../data/reading_slice_store.dart';
import '../data/reading_tts.dart';
import '../data/reading_vocab_lists.dart';
import '../domain/reading_doc.dart';
import '../domain/reading_series_slice.dart';
import '../domain/reading_slice_splitter.dart';
import '../domain/reading_eye_care.dart';
import '../domain/reading_study_mode.dart';
import 'content_media_provider.dart';
import 'reading_book_prep_provider.dart';
import 'reading_chapter_illustration_banner.dart';
import 'reading_chapter_illustrations_provider.dart';
import '../domain/reading_chapter_anchors.dart';
import '../domain/reading_chapter_illustrations.dart';
import 'reading_chunk_provider.dart';
import 'reading_digital_human_ball.dart';
import 'reading_library_provider.dart';
import 'reading_page_quiz.dart';
import 'reading_slice_end_practice_screen.dart';
import '../../line_lesson/line_lesson_catalog.dart';
import '../../line_lesson/line_lesson_sheet.dart';
import 'reading_text_spans.dart';
import 'reading_vocab_lists_sheet.dart';

const String kReadingSlowModeKey = 'reading_slow_mode_v1';
const String kReadingSoeEnabledKey = 'reading_soe_enabled_v1';

class ReadingReaderScreen extends ConsumerStatefulWidget {
  const ReadingReaderScreen({
    required this.docId,
    this.initialOffset,
    this.sliceIndex,
    this.fullBook = false,
    super.key,
  });

  final String docId;
  final int? initialOffset;

  /// 0-based serial slice. Null → resume the current slice of a long book.
  final int? sliceIndex;

  /// Bypass serial slicing and browse the whole book.
  final bool fullBook;

  @override
  ConsumerState<ReadingReaderScreen> createState() =>
      _ReadingReaderScreenState();
}

class _ReadingReaderScreenState extends ConsumerState<ReadingReaderScreen> implements CompanionSource {
  @override
  Future<CompanionPassage> prepareCompanion() async {
    final doc = _liveDoc();
    final title = doc?.title ?? '阅读';
    final page = _pageText.trim();
    final material = CompanionPassage(title,
        page.isEmpty ? _focusedSentence : page, type: 'reading', id: widget.docId,
        level: doc?.level ?? '',
        page: CompanionPage(title: title, number: _pageIndex + 1, total: _pages.length));
    await _stopContinuous();
    return material;
  }

  final ScrollController _scroll = ScrollController();
  final GlobalKey _articleTextKey = GlobalKey();

  void _scrollToArticleOffset(int offset) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      RenderParagraph? paragraph;
      void findParagraph(RenderObject node) {
        if (node is RenderParagraph) {
          paragraph = node;
        } else if (paragraph == null) {
          node.visitChildren(findParagraph);
        }
      }

      final root = _articleTextKey.currentContext?.findRenderObject();
      if (root == null) return;
      findParagraph(root);
      final text = paragraph;
      if (text == null ||
          offset < 0 ||
          offset >= text.text.toPlainText().length)
        return;
      final boxes = text.getBoxesForSelection(
        TextSelection(baseOffset: offset, extentOffset: offset + 1),
      );
      final viewport = RenderAbstractViewport.maybeOf(text);
      if (boxes.isEmpty || viewport == null) return;
      final top = viewport.getOffsetToReveal(text, 0).offset + boxes.first.top;
      _scroll.jumpTo((top - 20).clamp(0.0, _scroll.position.maxScrollExtent));
    });
  }

  double _fontSize = 20;
  final double _lineHeight = 1.7;
  bool _dark = false;
  ReadingStudyMode _mode = ReadingStudyMode.immersion;
  bool _sentenceTranslate = false;
  int _freqThreshold = kReadingDefaultFreqThreshold;
  Timer? _saveDebounce;
  Timer? _readingTick;
  bool _opened = false;
  bool _playingRemote = false;
  bool _speakingSentence = false;
  bool _continuousPlaying = false;

  /// 云端音色不可用时改用设备语音，只提示一次，避免每页打断。
  bool _deviceFallbackNoticed = false;

  /// When banxue teach stops with 懂了, restart continuous if it was on.
  bool _resumeContinuousAfterTeach = false;
  bool _slowMode = false;
  bool _soeEnabled = false;
  ReadingTtsGender _ttsGender = ReadingTtsGender.female;
  int? _highlightWordIndex;
  int _continuousGeneration = 0;
  WordPronunciationService? _localReader;
  Player? _readingAudio;
  Completer<void>? _readingDone;
  Duration _audioPos = Duration.zero;
  Duration _audioDur = Duration.zero;
  int _speakUnitIndex = 0;
  int _speakUnitCount = 0;
  double? _playbackRate;
  bool _audioSeeking = false;
  String? _glossDocId;
  int _glossThreshold = -1;
  int _glossListsSig = -1;
  int _glossPageIndex = -1;
  Map<String, String> _hardGlosses = const <String, String>{};
  final Map<int, Map<String, String>> _glossByPage =
      <int, Map<String, String>>{};
  bool _glossLoading = false;

  /// False until current page has interactive spans (plain Text first).
  bool _interactiveReady = false;
  int _interactivePage = -1;
  int _prepareGeneration = 0;
  bool _prepareScheduled = false;
  double? _unknownRate;
  String _focusedSentence = '';
  int? _resizeAnchor;
  int _pageIndex = 0;
  String? _pagedDocId;
  List<TextRange> _pageRanges = const <TextRange>[];
  List<String> _pages = const <String>[];
  List<int?> _chapterIndexByPage = const <int?>[];
  bool _loadingPageQuiz = false;
  // 分片排版状态：长文逐页切分，期间让出事件循环，避免首帧卡死。
  bool _paginating = false;
  int _paginateGeneration = 0;

  // Serial-slice mode (long books): the reader only sees one day-sized slice.
  ReadingSeriesSlice? _slice;
  int? _sliceIndex;
  bool _sliceGatePrompted = false;

  bool get _sliceMode => _slice != null;

  /// Narrow [raw] to the active slice (same id, slice-only plainText) so page
  /// splitting, lookup offsets, TTS and quiz all stay slice-scoped.
  ReadingDoc _applySlice(ReadingDoc raw) {
    if (widget.fullBook) {
      _slice = null;
      return raw;
    }
    final List<ReadingSeriesSlice> slices = readingSeriesSlicesFor(raw);
    if (slices.length < 2) {
      _slice = null;
      return raw;
    }
    if (_sliceIndex == null) {
      final ReadingSeriesProgress progress =
          ref.read(readingSliceProvider)[raw.id] ??
          seedReadingSeriesProgress(
            doc: raw,
            slices: slices,
            legacy: ref.read(readingLibraryProvider).progressFor(raw.id),
          );
      final int frontier = progress.currentIndex.clamp(0, slices.length - 1);
      int idx =
          widget.sliceIndex ??
          (widget.initialOffset != null
              ? readingSliceIndexForOffset(slices, widget.initialOffset!)
              : frontier);
      // Sequential unlock: nothing past today's frontier.
      idx = idx.clamp(0, frontier);
      final String today = ReadingSeriesProgress.dayKey(DateTime.now());
      final bool gated =
          idx == progress.completed &&
          !progress.finished &&
          progress.isDailyGated(today);
      if (gated && idx > 0) {
        // Today's slice is already done: show it for review, offer extras.
        idx -= 1;
        _sliceGatePrompted = false;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(_promptDailyGate(raw, progress));
        });
      }
      _sliceIndex = idx;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(
          ref
              .read(readingSliceProvider.notifier)
              .ensure(doc: raw, slices: slices),
        );
      });
    }
    final ReadingSeriesSlice slice =
        slices[_sliceIndex!.clamp(0, slices.length - 1)];
    if (_slice?.charStart != slice.charStart) _resizeAnchor = null;
    _slice = slice;
    return raw.copyWith(plainText: slice.plainText);
  }

  /// Current doc as the reader sees it (slice-scoped in slice mode).
  ReadingDoc? _liveDoc() {
    final ReadingDoc? raw = ref
        .read(readingLibraryProvider)
        .docById(widget.docId);
    if (raw == null) return null;
    final ReadingSeriesSlice? slice = _slice;
    return slice == null ? raw : raw.copyWith(plainText: slice.plainText);
  }

  /// Touch shelf progress and rewrite today's reading pin so home follows
  /// the book just opened (not a stale Pride & Prejudice pin).
  Future<void> _markReadingOpenedForToday(ReadingDoc doc) async {
    await ref.read(readingLibraryProvider.notifier).touchOpened(doc.id);
    try {
      final TodayJourneyStore store = TodayJourneyStore(
        ref.read(studyAccountProvider),
        DateTime.now(),
      );
      await store
          .saveSelectedMaterials(TodayStudyTrack.reading, <JourneyActivity>[
            journeyActivity(
              route: '/reading/${Uri.encodeComponent(doc.id)}',
              title: doc.displayTitle,
            ),
          ]);
    } catch (_) {}
  }

  Future<void> _promptDailyGate(
    ReadingDoc raw,
    ReadingSeriesProgress progress,
  ) async {
    if (_sliceGatePrompted || !mounted) return;
    _sliceGatePrompted = true;
    final int next = progress.completed + 1;
    final String? pick = await showDialog<String>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        backgroundColor: AppDesignTokens.appWhite,
        title: Text(
          '今天的第 ${progress.completed} 片已读完',
          style: TextStyle(
            color: AppDesignTokens.textPrimary,
            fontWeight: FontWeight.w800,
          ),
        ),
        content: Text(
          '明天继续第 $next 片，进度不会丢。每天可免费「再读一片」1 次；'
          '也可以先回看本片或浏览全书。',
          style: TextStyle(color: AppDesignTokens.textSecondary, height: 1.4),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('full'),
            child: Text(
              '浏览全书',
              style: TextStyle(color: AppDesignTokens.textSecondary),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('review'),
            child: Text(
              '回看本片',
              style: TextStyle(color: AppDesignTokens.textSecondary),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('extra'),
            child: Text(
              '再读一片',
              style: TextStyle(color: AppDesignTokens.navAccent),
            ),
          ),
        ],
      ),
    );
    if (!mounted || pick == null) return;
    final String id = Uri.encodeComponent(raw.id);
    switch (pick) {
      case 'full':
        context.pushReplacement('/reading/$id?full=1');
      case 'extra':
        final bool ok = await ref
            .read(readingSliceProvider.notifier)
            .grantFreeExtra(raw.id);
        if (!mounted) return;
        if (ok) {
          context.pushReplacement('/reading/$id?slice=${progress.completed}');
        } else {
          await showReadingSliceExtraVipSheet(context);
        }
      default:
        break; // review: stay on the finished slice
    }
  }

  Future<void> _openSliceEndPractice() async {
    final ReadingSeriesSlice? slice = _slice;
    if (slice == null) return;
    await _stopContinuous();
    if (!mounted) return;
    final ReadingSlicePracticeOutcome? outcome = await context
        .push<ReadingSlicePracticeOutcome>(
          '/reading/slice-practice'
          '?docId=${Uri.encodeQueryComponent(widget.docId)}'
          '&slice=${slice.sliceIndex}',
        );
    if (!mounted || outcome == null) return;
    switch (outcome) {
      case ReadingSlicePracticeOutcome.done:
        context.pop();
      case ReadingSlicePracticeOutcome.nextSlice:
        context.pushReplacement(
          '/reading/${Uri.encodeComponent(widget.docId)}'
          '?slice=${slice.sliceIndex + 1}',
        );
    }
  }

  Future<void> _openCompanion(ReadingDoc doc) async {
    await _stopContinuous();
    if (!mounted) return;
    await openCompanionPassage(context, await prepareCompanion());
  }

  Widget _buildSliceEndCta() {
    final ReadingSeriesSlice slice = _slice!;
    final Color fg = readingForegroundColor(_dark);
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppDesignTokens.navAccentSoft,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                '读完啦 · ${slice.label}',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppDesignTokens.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '做 3 道小题巩固一下，今日阅读词数一并记账。',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: fg.withValues(alpha: 0.7),
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 12),
              FilledButton(
                key: const Key('reading-slice-to-practice'),
                style: FilledButton.styleFrom(
                  backgroundColor: AppDesignTokens.navAccent,
                  foregroundColor: AppDesignTokens.onAccent,
                  minimumSize: const Size.fromHeight(48),
                ),
                onPressed: () => unawaited(_openSliceEndPractice()),
                child: const Text('完成本片 · 去练习'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const Key('reading-slice-share-moments'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppDesignTokens.brandGreen,
                  side: BorderSide(color: AppDesignTokens.brandGreen),
                  minimumSize: const Size.fromHeight(44),
                ),
                onPressed: () {
                  final String title = slice.label.trim().isEmpty
                      ? '今日阅读'
                      : slice.label.trim();
                  final int words = ref
                      .read(learningActivityProvider)
                      .today
                      .savedWordCount;
                  context.push(
                    '/share/moments?kind=reading'
                    '&heroTitle=${Uri.encodeComponent(title)}'
                    '&heroSubtitle=${Uri.encodeComponent('今日阅读完成 · 可理解输入')}'
                    '&words=$words'
                    '&phrases=${(words / 3).round().clamp(0, 99)}',
                  );
                },
                icon: const Icon(Icons.ios_share_rounded, size: 18),
                label: const Text('分享阅读打卡'),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                key: const Key('reading-slice-skip-front'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppDesignTokens.textPrimary,
                  side: BorderSide(color: AppDesignTokens.borderGray),
                  minimumSize: const Size.fromHeight(44),
                ),
                onPressed: () {
                  final ReadingDoc? raw = ref
                      .read(readingLibraryProvider)
                      .docById(widget.docId);
                  final int offset = raw == null
                      ? 0
                      : readingBodyStartOffset(raw.plainText);
                  final String id = Uri.encodeComponent(widget.docId);
                  context.pushReplacement(
                    '/reading/$id?full=1&offset=${offset <= 0 ? 1 : offset}',
                  );
                },
                child: const Text('跳过文前 · 从第一章读'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSliceProgressBar() {
    final ReadingSeriesSlice slice = _slice!;
    final double within = _pages.isEmpty ? 0 : (_pageIndex + 1) / _pages.length;
    return LinearProgressIndicator(
      value: within.clamp(0.0, 1.0),
      minHeight: 3,
      color: AppDesignTokens.navAccent,
      backgroundColor: AppDesignTokens.navAccent.withValues(alpha: 0.15),
      semanticsLabel: '${slice.label} 进度',
    );
  }

  Set<int> _patternWordIndexes(String text) {
    final List<LineCueRange> ranges = LineLessonCatalog.current.cueRanges(text);
    if (ranges.isEmpty) return const <int>{};
    final Set<int> indexes = <int>{};
    var wordIdx = 0;
    for (final ReadingToken token in tokenizeReadingText(text)) {
      if (!token.isWord) continue;
      if (LineLessonCatalog.rangesCover(ranges, token.start, token.end)) {
        indexes.add(wordIdx);
      }
      wordIdx++;
    }
    return indexes;
  }

  @override
  void initState() {
    super.initState();
    _loadPrefs();
    // Warm ECDICT off the critical first paint.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncFreqThresholdFromLevel();
      unawaited(ref.read(offlineWordDictionaryProvider).ensureLoaded());
      unawaited(LineLessonCatalog.ensureLoaded().then((_) {
        if (mounted) setState(() {});
      }));
      if (mounted) _registerCompanionMediaHost();
    });
    _readingTick = Timer.periodic(const Duration(seconds: 20), (_) {
      if (!mounted) return;
      if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        return;
      }
      ref
          .read(learningActivityProvider.notifier)
          .recordReadingDuration(duration: const Duration(seconds: 20));
    });
  }

  Widget _buildPageNavigation(ReadingDoc doc) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: <Widget>[
          TextButton(
            onPressed: _pageIndex == 0
                ? null
                : () => _openPage(doc, _pageIndex - 1),
            child: const Text('上一节'),
          ),
          Expanded(
            child: Text(
              '第 ${_pageIndex + 1} / ${_pages.length} 节',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                color: readingMutedColor(_dark),
              ),
            ),
          ),
          if (_sliceMode && _pageIndex >= _pages.length - 1)
            TextButton(
              onPressed: () => unawaited(_openSliceEndPractice()),
              child: Text(
                '去练习',
                style: TextStyle(
                  color: AppDesignTokens.navAccent,
                  fontWeight: FontWeight.w800,
                ),
              ),
            )
          else
            TextButton(
              onPressed: _pageIndex >= _pages.length - 1
                  ? null
                  : () => _openPage(doc, _pageIndex + 1),
              child: const Text('下一节'),
            ),
        ],
      ),
    );
  }

  Widget _buildReaderLayout(
    ReadingDoc doc,
    Color background,
    Color foreground,
    Widget reader,
  ) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final bool wide = constraints.maxWidth >= 800;
        return Row(
          children: <Widget>[
            if (wide && _pages.length > 1)
              SizedBox(
                width: 208,
                height: double.infinity,
                child: ColoredBox(
                  color: background,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          '章节目录',
                          style: TextStyle(color: foreground),
                        ),
                      ),
                      Expanded(
                        child: ListView.builder(
                          itemCount: _pages.length,
                          itemBuilder: (BuildContext context, int index) =>
                              ListTile(
                                selected: index == _pageIndex,
                                textColor: foreground,
                                title: Text('第 ${index + 1} 节'),
                                onTap: index == _pageIndex
                                    ? null
                                    : () async {
                                        await _stopContinuous();
                                        if (mounted) _openPage(doc, index);
                                      },
                              ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            Expanded(
              key: const ValueKey<String>('reader-content'),
              child: ColoredBox(
                color: background,
                child: Column(
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: <Widget>[
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              foregroundColor: foreground,
                            ),
                            onPressed: () => _showChapterPicker(doc),
                            icon: const Icon(Icons.bookmark_added_outlined),
                            label: const Text('选章节'),
                          ),
                          if (!wide && _pages.length > 1)
                            PopupMenuButton<int>(
                              tooltip: '章节目录',
                              initialValue: _pageIndex,
                              icon: Icon(Icons.list_rounded, color: foreground),
                              onSelected: (int index) async {
                                if (index == _pageIndex) return;
                                await _stopContinuous();
                                if (mounted) _openPage(doc, index);
                              },
                              itemBuilder: (_) => <PopupMenuEntry<int>>[
                                for (
                                  int index = 0;
                                  index < _pages.length;
                                  index++
                                )
                                  PopupMenuItem<int>(
                                    value: index,
                                    child: Text('第 ${index + 1} 节'),
                                  ),
                              ],
                            ),
                          IconButton(
                            tooltip: '缩小字号',
                            color: foreground,
                            onPressed: _fontSize <= 18
                                ? null
                                : () {
                                    setState(() => _fontSize -= 2);
                                    _repaginate(doc);
                                  },
                            icon: const Icon(Icons.remove_rounded),
                          ),
                          Text(
                            '${_fontSize.toInt()}',
                            style: TextStyle(color: foreground),
                          ),
                          IconButton(
                            tooltip: '放大字号',
                            color: foreground,
                            onPressed: _fontSize >= 28
                                ? null
                                : () {
                                    setState(() => _fontSize += 2);
                                    _repaginate(doc);
                                  },
                            icon: const Icon(Icons.add_rounded),
                          ),
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              foregroundColor: foreground,
                            ),
                            onPressed: () => unawaited(_playContinuous(doc)),
                            icon: Icon(
                              _continuousPlaying
                                  ? Icons.stop_rounded
                                  : Icons.play_arrow_rounded,
                            ),
                            label: Text(_continuousPlaying ? '停止朗读' : '朗读'),
                          ),
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              foregroundColor: foreground,
                            ),
                            onPressed: () => unawaited(_openCompanion(doc)),
                            icon: const Icon(Icons.record_voice_over_rounded),
                            label: const Text('AI 伴读'),
                          ),
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              foregroundColor: foreground,
                            ),
                            onPressed: _pageText.isEmpty
                                ? null
                                : () => unawaited(
                                      showPageLineLesson(context, _pageText),
                                    ),
                            icon: const Icon(Icons.highlight_alt_rounded),
                            label: const Text('词句'),
                          ),
                          TextButton.icon(
                            icon: const Icon(Icons.school_outlined),
                            label: const Text('本页外教课'),
                            onPressed: _pageText.isEmpty ? null : () async {
                              final text = _pageText;
                              final page = CompanionPage(
                                title: doc.title,
                                number: _pageIndex + 1,
                                total: _pages.length,
                              );
                              await _stopContinuous();
                              if (!context.mounted) return;
                              await openCompanionPractice(
                                context,
                                doc.id,
                                '${doc.title} · 第 ${page.number} 页',
                                text,
                                level: doc.level,
                                page: page,
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                    Expanded(child: reader),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  void _showChapterPicker(ReadingDoc doc) {
    final ReadingDoc? raw = ref
        .read(readingLibraryProvider)
        .docById(widget.docId);
    final String source = raw?.plainText ?? doc.plainText;
    final List<ReadingChapterAnchor> anchors = readingChapterAnchors(source);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppDesignTokens.appWhite,
      showDragHandle: true,
      builder: (BuildContext ctx) {
        return SafeArea(
          child: SizedBox(
            height: 420,
            child: anchors.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      '这篇没有识别到章节标题，可以用右侧「第 N 节」翻页。',
                      style: TextStyle(color: AppDesignTokens.textSecondary),
                    ),
                  )
                : ListView.builder(
                    itemCount: anchors.length,
                    itemBuilder: (BuildContext context, int index) {
                      final ReadingChapterAnchor anchor = anchors[index];
                      return ListTile(
                        title: Text(
                          anchor.title,
                          style: TextStyle(color: AppDesignTokens.textPrimary),
                        ),
                        subtitle: anchor.isFrontMatter
                            ? Text(
                                '文前',
                                style: TextStyle(
                                  color: AppDesignTokens.textSecondary,
                                ),
                              )
                            : null,
                        onTap: () {
                          Navigator.of(ctx).pop();
                          _jumpToChapter(doc, anchor);
                        },
                      );
                    },
                  ),
          ),
        );
      },
    );
  }

  void _jumpToChapter(ReadingDoc doc, ReadingChapterAnchor anchor) {
    if (!widget.fullBook) {
      final String id = Uri.encodeComponent(widget.docId);
      context.pushReplacement(
        '/reading/$id?full=1&offset=${anchor.charOffset}',
      );
      return;
    }
    _ensurePages(doc);
    if (_pages.isEmpty) {
      // 还在分片排版：直接按字符偏移定位，排完就跳过去。
      unawaited(_paginate(doc, anchor: anchor.charOffset));
      return;
    }
    final String needle = anchor.title.length > 28
        ? anchor.title.substring(0, 28)
        : anchor.title;
    int page = 0;
    for (int i = 0; i < _pages.length; i++) {
      if (_pages[i].contains(needle)) {
        page = i;
        break;
      }
    }
    _openPage(doc, page);
    final double percent = _pages.isEmpty ? 0 : (page + 1) / _pages.length;
    unawaited(
      ref
          .read(readingLibraryProvider.notifier)
          .updateProgress(
            docId: doc.id,
            offsetChars: anchor.charOffset <= 0 ? 1 : anchor.charOffset,
            percent: percent < 0.002 ? 0.002 : percent,
          ),
    );
  }

  /// 返回阅读库；若阅读器本身就是首个路由（冷启动直达），pop 会直接退出应用。
  void _goBack() {
    if (context.canPop()) {
      context.pop();
      return;
    }
    context.go('/reading');
  }

  void _openPage(ReadingDoc doc, int index, {bool automatic = false}) {
    if (!automatic && _continuousPlaying) unawaited(_stopContinuous());
    _saveDebounce?.cancel();
    setState(() {
      _resizeAnchor = null;
      _pageIndex = index;
      _interactiveReady = false;
      _interactivePage = -1;
      _glossPageIndex = -1;
      final cached = _glossByPage[index];
      if (cached != null) _hardGlosses = cached;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    unawaited(_prepareInteractivePage(doc));
    // Slice mode: whole-book progress only moves when a slice is finished.
    if (_sliceMode) return;
    unawaited(
      ref
          .read(readingLibraryProvider.notifier)
          .updateProgress(
            docId: doc.id,
            offsetChars: _pageBaseOffset,
            percent: (index + 1) / _pages.length,
          ),
    );
  }

  void _ensurePages(ReadingDoc doc) {
    if (_pagedDocId == doc.id && _pages.isNotEmpty) return;
    if (_paginating && _pagedDocId == doc.id) return;
    unawaited(_paginate(doc));
  }

  void _restorePageFromProgress(ReadingDoc doc) {
    if (_sliceMode) {
      _pageIndex = 0;
      return;
    }
    final ReadingProgress? progress = ref
        .read(readingLibraryProvider)
        .progressFor(doc.id);
    if (progress != null && doc.plainText.isNotEmpty && _pages.isNotEmpty) {
      int offset = progress.offsetChars.clamp(0, doc.plainText.length);
      // Fresh open used to land on the preface spine file and stay there.
      if (offset == 0 && progress.percent < 0.002 && widget.fullBook) {
        final int body = readingBodyStartOffset(doc.plainText);
        if (body > 0) offset = body;
      }
      _pageIndex = _pageIndexForCharOffset(doc, offset);
    } else if (widget.fullBook &&
        doc.plainText.isNotEmpty &&
        _pages.isNotEmpty) {
      final int body = readingBodyStartOffset(doc.plainText);
      _pageIndex = _pageIndexForCharOffset(doc, body);
    } else {
      _pageIndex = 0;
    }
  }

  int _pageIndexForCharOffset(ReadingDoc doc, int offset) {
    if (_pages.isEmpty) return 0;
    final int target = offset.clamp(0, doc.plainText.length);
    // 页区间已按顺序切好，直接用它定位；逐页 indexOf 在长篇上是 O(n²) 扫描。
    if (_pageRanges.length == _pages.length && _pageRanges.isNotEmpty) {
      for (int index = 0; index < _pageRanges.length; index++) {
        if (target < _pageRanges[index].end) return index;
      }
      return _pageRanges.length - 1;
    }
    int cursor = 0;
    for (int index = 0; index < _pages.length; index++) {
      final int start = doc.plainText.indexOf(_pages[index], cursor);
      if (start < 0) break;
      cursor = start + _pages[index].length;
      if (target < cursor) return index;
    }
    return _pages.length - 1;
  }

  String get _pageText {
    if (_pages.isEmpty) return '';
    return _pages[_pageIndex.clamp(0, _pages.length - 1)];
  }

  Widget _buildChapterIllustration(
    AsyncValue<ReadingChapterIllustrationManifest?> illAsync,
  ) {
    final ReadingChapterIllustrationManifest? manifest = illAsync.asData?.value;
    if (manifest == null || _chapterIndexByPage.isEmpty) {
      return const SizedBox.shrink();
    }
    final int idx = _pageIndex.clamp(0, _chapterIndexByPage.length - 1);
    final int? chapterIndex = _chapterIndexByPage[idx];
    final ReadingChapterIllustration? ill = manifest.forChapterIndex(
      chapterIndex,
    );
    if (ill == null) return const SizedBox.shrink();
    final bool showHeader =
        chapterIndex != null &&
        (idx == 0 || _chapterIndexByPage[idx - 1] != chapterIndex);
    if (!showHeader) return const SizedBox.shrink();
    return ReadingChapterIllustrationBanner(illustration: ill, dark: _dark);
  }

  /// 字号或屏幕变化后重新切页，并把阅读位置锚回原来那段文字。
  void _repaginate(ReadingDoc doc) {
    final int anchor = _resizeAnchor ??= _pageBaseOffset;
    _pagedDocId = null;
    unawaited(_paginate(doc, anchor: anchor));
  }

  /// 按实际渲染高度切页：固定字数在换字号后会溢出或半屏空。
  ///
  /// 分片执行：每切几页就让出一次事件循环。整本长篇一次性排版会长时间占满
  /// UI 线程，进入阅读时表现为“卡死”，这里改成逐页产出 + 让出。
  Future<void> _paginate(ReadingDoc doc, {int? anchor}) async {
    final int gen = ++_paginateGeneration;
    _pagedDocId = doc.id;
    _paginating = true;
    final String body = doc.plainText;
    final Size screen = MediaQuery.sizeOf(context);
    final double width = screen.width - 44;
    // 顶部标题、页导航和底部安全区约占 38%，剩下给正文。
    final double height = (screen.height * 0.62).clamp(240.0, 900.0);
    final TextStyle style = TextStyle(
      fontSize: _fontSize,
      height: _lineHeight,
      fontFamily: 'Georgia',
    );

    final List<TextRange> ranges = <TextRange>[];
    final List<String> pages = <String>[];
    int start = 0;
    int sinceYield = 0;
    // 长篇先放前几页出来，用户不必等整本切完。
    bool firstChunkPublished = false;
    while (start < body.length) {
      final int end = BookPaginator.nextPageEnd(
        body,
        start,
        style: style,
        maxWidth: width,
        maxHeight: height,
      );
      if (end <= start) break;
      ranges.add(TextRange(start: start, end: end));
      pages.add(body.substring(start, end));
      start = end;
      if (++sinceYield >= 6) {
        sinceYield = 0;
        await Future<void>.delayed(Duration.zero);
        if (!mounted || gen != _paginateGeneration) return;
        if (!firstChunkPublished && pages.length >= 6) {
          firstChunkPublished = true;
          setState(() {
            _pageRanges = List<TextRange>.of(ranges);
            _pages = List<String>.of(pages);
            _chapterIndexByPage = chapterIndexByPage(_pages);
          });
        }
      }
    }
    if (!mounted || gen != _paginateGeneration) return;

    setState(() {
      _pageRanges = ranges.isEmpty
          ? <TextRange>[TextRange(start: 0, end: body.length)]
          : ranges;
      _pages = pages.isEmpty ? <String>[body] : pages;
      _chapterIndexByPage = chapterIndexByPage(_pages);
      _paginating = false;
      // 切页结果变了：旧的交互标注/生词页缓存作废，重新按当前页准备。
      _interactiveReady = false;
      _interactivePage = -1;
      _glossPageIndex = -1;
      if (anchor != null) {
        _pageIndex = BookPaginator.pageIndexForOffset(_pageRanges, anchor);
      }
    });
    if (!mounted || gen != _paginateGeneration) return;
    if (anchor != null) {
      if (_scroll.hasClients) _scroll.jumpTo(0);
      _scrollToArticleOffset(anchor - _pageBaseOffset);
      _schedulePrepareInteractive(doc);
      return;
    }
    final int? sliceStart = _slice?.charStart;
    final int? initialOffset = sliceStart == null
        ? widget.initialOffset
        : (widget.initialOffset == null
              ? null
              : widget.initialOffset! - sliceStart);
    if (initialOffset != null && initialOffset >= 0 && _pages.isNotEmpty) {
      _resizeAnchor = initialOffset.clamp(0, body.length);
      setState(() => _pageIndex = _pageIndexForCharOffset(doc, initialOffset));
      final int pageStart = _pageIndex < _pageRanges.length
          ? _pageRanges[_pageIndex].start
          : 0;
      _scrollToArticleOffset(initialOffset - pageStart);
      _schedulePrepareInteractive(doc);
      return;
    }
    setState(() => _restorePageFromProgress(doc));
    if (!_sliceMode && _pages.isNotEmpty) {
      final saved = ref.read(readingLibraryProvider).progressFor(doc.id)?.offsetChars;
      if (saved != null && saved > _pageBaseOffset && saved < _pageBaseOffset + _pageText.length) {
        _scrollToArticleOffset(saved - _pageBaseOffset);
      }
    }
    _schedulePrepareInteractive(doc);
  }

  int get _pageBaseOffset {
    if (_pageRanges.length == _pages.length && _pageRanges.isNotEmpty) {
      return _pageRanges[_pageIndex.clamp(0, _pageRanges.length - 1)].start;
    }
    int offset = 0;
    final int end = _pageIndex.clamp(0, _pages.length);
    for (int i = 0; i < end; i++) {
      offset += _pages[i].length;
    }
    return offset;
  }

  void _loadPrefs() {
    if (!Hive.isBoxOpen('prefs')) return;
    final Box<String> prefs = Hive.box<String>('prefs');
    _mode = ReadingStudyModeX.fromStorage(prefs.get(kReadingStudyModeKey));
    // Migrate legacy chinese toggle if mode key missing.
    if (prefs.get(kReadingStudyModeKey) == null) {
      final String? legacy = prefs.get('reading_show_inline_chinese_v1');
      if (legacy == '1') {
        _mode = ReadingStudyMode.intensive;
      } else if (legacy == '0') {
        _mode = ReadingStudyMode.immersion;
      }
    }
    _dark = readingEyeCareEnabled(prefs.get(kReadingEyeCareKey));
    _sentenceTranslate = prefs.get(kReadingSentenceTranslateKey) == '1';
    _slowMode = prefs.get(kReadingSlowModeKey) == '1';
    _soeEnabled = prefs.get(kReadingSoeEnabledKey) == '1';
    _ttsGender = ReadingTtsGenderX.fromStorage(prefs.get(kReadingTtsGenderKey));
    final int? thr = int.tryParse(prefs.get(kReadingFreqThresholdKey) ?? '');
    if (thr != null && kReadingFreqThresholdBands.contains(thr)) {
      _freqThreshold = thr;
    }
  }

  void _registerCompanionMediaHost() {
    final CompanionMediaHostRegistry host = ref.read(
      companionMediaHostRegistryProvider,
    );
    host.pauseReading = () => _pauseReadingForTeach(captureResume: true);
    host.resumeReading = _resumeReadingAfterTeach;
    host.currentReadingLaunch = () {
      final String page = _pageText.trim();
      final String focus = _focusedSentence.trim();
      if (focus.isEmpty && page.isEmpty) return null;
      return ImmersiveTutorLaunchContext.fromReading(
        docId: widget.docId,
        focusedSentence: focus,
        pageOrDocPassage: page.isNotEmpty ? page : focus,
      );
    };
  }

  Future<void> _pauseReadingForTeach({bool captureResume = false}) async {
    if (captureResume) {
      _resumeContinuousAfterTeach = _continuousPlaying;
    }
    await _pauseReadingForLookup();
  }

  Future<void> _resumeReadingAfterTeach() async {
    if (!_resumeContinuousAfterTeach || !mounted) return;
    _resumeContinuousAfterTeach = false;
    final ReadingDoc? doc = _liveDoc();
    if (doc == null) return;
    await _playContinuous(doc);
  }

  @override
  void dispose() {
    try {
      ref.read(companionMediaHostRegistryProvider).clearReading();
    } catch (_) {}
    _continuousGeneration += 1;
    if (_readingDone?.isCompleted == false) _readingDone!.complete();
    unawaited(_readingAudio?.stop());
    unawaited(_localReader?.stop());
    _saveDebounce?.cancel();
    _readingTick?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _persistPrefs() async {
    if (!Hive.isBoxOpen('prefs')) return;
    final Box<String> prefs = Hive.box<String>('prefs');
    await prefs.put(kReadingStudyModeKey, _mode.storageValue);
    await prefs.put(kReadingEyeCareKey, readingEyeCareStorageValue(_dark));
    await prefs.put(
      kReadingSentenceTranslateKey,
      _sentenceTranslate ? '1' : '0',
    );
    await prefs.put(kReadingFreqThresholdKey, '$_freqThreshold');
    await prefs.put(kReadingSlowModeKey, _slowMode ? '1' : '0');
    await prefs.put(kReadingSoeEnabledKey, _soeEnabled ? '1' : '0');
    await prefs.put(kReadingTtsGenderKey, _ttsGender.storageValue);
  }

  void _toggleEyeCare() {
    final bool next = !_dark;
    setState(() => _dark = next);
    unawaited(_persistPrefs());
    if (!mounted) return;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(next ? kReadingEyeCareOnHint : kReadingEyeCareOffHint),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _syncFreqThresholdFromLevel() {
    final int next = ref.read(adaptiveReadingFreqThresholdProvider);
    syncAdaptiveFreqThresholdToPrefs(next);
    if (!mounted || next == _freqThreshold) return;
    setState(() => _freqThreshold = next);
    _invalidateGlosses(clearCache: true, dropInteractive: false);
    final ReadingDoc? live = _liveDoc();
    if (live != null) unawaited(_ensureGlosses(live));
  }

  Future<bool> _allowReadingAudio() {
    return ensureMemberModule(
      ref,
      context,
      moduleCode: 'reading',
      kind: PremiumGateKind.readingAudio,
    );
  }

  Future<String> _generateSelectedNarration(String text, String voiceId) async {
    final result = await OralCoachPipelineClient().synthesizeSpeechWithProvider(
      rawBaseUrl: ref.read(learningSettingsProvider).oralCoachPipelineUrl,
      digitalHumanId: 'reader',
      ttsVoice: voiceId,
      language: 'en',
      text: text,
      latencyBudget: const Duration(seconds: 15),
    );
    if (result == null) throw StateError('所选音色暂不可用');
    return result.url;
  }

  Future<void> _speakReading(String text, {double? rate}) async {
    if (!await _allowReadingAudio()) return;
    final generation = _continuousGeneration;
    try {
      final reader = ref.read(wordPronunciationServiceProvider);
      final voiceId = _ttsGender.aliyunVoiceId;
      var url = await ref
          .read(acquireApiClientProvider)
          .readingSpeech(text, voiceId)
          .timeout(const Duration(seconds: 4))
          .catchError((Object _) => '');
      if (!mounted || generation != _continuousGeneration) return;
      if (url.isEmpty) url = await _generateSelectedNarration(text, voiceId);
      if (!mounted || generation != _continuousGeneration || voiceId != _ttsGender.aliyunVoiceId) return;
      _localReader = reader;
      await reader.playRecordingOnly(
        text,
        rate: rate ?? _effectiveRate,
        recordedUrl: url,
      );
      if (generation == _continuousGeneration) _localReader = null;
    } catch (error) {
      if (!mounted || generation != _continuousGeneration) return;
      // 云端音色还没生成 / 已停用：退回设备英文语音，不直接报「朗读暂不可用」。
      try {
        final reader = ref.read(wordPronunciationServiceProvider);
        _localReader = reader;
        await reader.speak(
          text,
          rate: rate ?? _effectiveRate,
          preferCloud: false,
          allowSynthesisFallback: true,
        );
        if (generation == _continuousGeneration) _localReader = null;
        _noticeDeviceFallbackOnce();
      } catch (_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(readingSpeechFailureMessage(error))),
        );
      }
    }
  }

  void _noticeDeviceFallbackOnce() {
    if (_deviceFallbackNoticed || !mounted) return;
    _deviceFallbackNoticed = true;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('云端音色暂不可用，已改用设备语音朗读')),
    );
  }

  Future<void> _toggleTtsGender() async {
    final ReadingTtsGender current = _ttsGender.asBookPairVoice;
    final selected = await showModalBottomSheet<ReadingTtsGender>(
      context: context,
      builder: (BuildContext context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 14, 16, 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '朗读音色',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                ),
              ),
            ),
            for (final ReadingTtsGender voice
                in ReadingTtsGenderX.selectableBookVoices)
              ListTile(
                title: Text(voice.labelCn),
                trailing: voice == current
                    ? Icon(
                        Icons.check_rounded,
                        color: AppDesignTokens.brandGreenDark,
                      )
                    : null,
                onTap: () => Navigator.pop(context, voice),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (selected == null || !mounted) return;
    final ReadingTtsGender next = selected.asBookPairVoice;
    await _stopContinuous();
    if (!mounted) return;
    setState(() => _ttsGender = next);
    await saveReadingTtsGender(next);
  }

  double get _effectiveRate {
    final double base =
        _playbackRate ?? ref.read(learningSettingsProvider).ttsRate;
    return _slowMode ? (base * 0.55).clamp(0.5, 1.0) : base.clamp(0.5, 3.0);
  }

  /// Cloud CosyVoice MP3 already has natural pacing. Slowing media_kit below
  /// ~0.85 chops the last syllable; keep UI "慢读" labels but clamp decode rate.
  double get _cloudPlaybackRate => _effectiveRate.clamp(0.85, 1.8);

  String get _rateLabel {
    final double rate = _effectiveRate;
    final String raw = rate == rate.roundToDouble()
        ? rate.toStringAsFixed(0)
        : rate
              .toStringAsFixed(2)
              .replaceFirst(RegExp(r'0+$'), '')
              .replaceFirst(RegExp(r'\.$'), '');
    return '${raw}×';
  }

  Future<void> _stopContinuous() async {
    _localReader = null;
    _continuousGeneration += 1;
    if (_readingDone?.isCompleted == false) _readingDone!.complete();
    unawaited(_readingAudio?.stop());
    await ref.read(wordPronunciationServiceProvider).stop();
    if (!mounted) return;
    setState(() {
      _continuousPlaying = false;
      _highlightWordIndex = null;
      _audioPos = Duration.zero;
      _audioDur = Duration.zero;
      _speakUnitIndex = 0;
      _speakUnitCount = 0;
      _audioSeeking = false;
    });
  }

  Future<void> _seekReadingAudio(double fraction) async {
    final Player? player = _readingAudio;
    if (player == null) return;
    final Duration dur = player.state.duration;
    if (dur <= Duration.zero) return;
    final Duration target = Duration(
      milliseconds: (dur.inMilliseconds * fraction.clamp(0.0, 1.0)).round(),
    );
    await player.seek(target);
    if (!mounted) return;
    setState(() {
      _audioPos = target;
      _audioDur = dur;
      _audioSeeking = false;
    });
  }

  Future<void> _applyPlaybackRate(double rate) async {
    final double next = rate.clamp(ttsRateOptions.first, ttsRateOptions.last);
    if (!mounted) return;
    setState(() {
      _playbackRate = next;
      _slowMode = false;
    });
    ref.read(learningSettingsProvider.notifier).setTtsRate(next);
    unawaited(_persistPrefs());
    final Player? player = _readingAudio;
    if (player != null) {
      try {
        await player.setRate(_cloudPlaybackRate);
      } catch (_) {}
    }
  }

  Future<void> _openReadingSpeedSheet() async {
    final double current = _effectiveRate;
    final double? picked = await showModalBottomSheet<double>(
      context: context,
      isScrollControlled: true,
      backgroundColor: readingControlSurfaceColor(_dark),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (BuildContext ctx) {
        final double maxHeight = MediaQuery.sizeOf(ctx).height * 0.7;
        final Color sheetInk = readingControlInkColor(_dark);
        return Theme(
          data: Theme.of(ctx).copyWith(
            listTileTheme: ListTileThemeData(
              textColor: sheetInk,
              iconColor: sheetInk,
            ),
          ),
          child: SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxHeight),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  const SizedBox(height: 12),
                  Text(
                    '朗读语速',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                      color: readingControlInkColor(_dark),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      children: <Widget>[
                        for (final double rate in ttsRateOptions)
                          ListTile(
                            title: Text('${rate}×'),
                            trailing: (current - rate).abs() < 0.01
                                ? Icon(
                                    Icons.check_rounded,
                                    color: AppDesignTokens.brandGreenDark,
                                  )
                                : null,
                            onTap: () => Navigator.pop(ctx, rate),
                          ),
                        const SizedBox(height: 8),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    if (picked == null || !mounted) return;
    await _applyPlaybackRate(picked);
  }

  /// Warm page packs: enqueue GPU pregen + seed client cache when ready.
  Future<Map<String, dynamic>?> _warmPageSpeech(
    ReadingDoc doc, {
    required int pageIndex,
    bool fetchIfMissing = true,
  }) async {
    if (pageIndex < 0 || pageIndex >= _pages.length) return null;
    final String page = _pages[pageIndex].trim();
    if (page.isEmpty) return null;
    final AcquireApiClient api = ref.read(acquireApiClientProvider);
    final String voiceId = _ttsGender.aliyunVoiceId;
    try {
      // Finished books already have public packs. Read those before any
      // authenticated enqueue, so a stale login cannot hide existing audio.
      final published = await api.fetchPublishedReadingSpeechPack(
        relativePath: readingSharedPackRelativePath(
          docId: doc.id,
          voice: voiceId,
          pageIndex: pageIndex,
        ),
        voice: voiceId,
      );
      if (published != null) {
        final publishedUrls = readingPackUrlByText(
          published,
          absoluteUrl: api.absoluteReadingMediaUrl,
        );
        if (readingPackHasPlayableAudio(publishedUrls)) return published;
      }
      final Map<String, dynamic>? enqueued = await api
          .enqueueReadingSpeechPregen(
            docId: doc.id,
            text: page,
            voice: voiceId,
            pageIndex: pageIndex,
          );
      final Object? packFromJob = enqueued?['pack'];
      if (packFromJob is Map) {
        final Map<String, dynamic> pack = packFromJob is Map<String, dynamic>
            ? packFromJob
            : Map<String, dynamic>.from(packFromJob);
        api.seedReadingSpeechPackUrls(pack: pack, voice: voiceId);
        return pack;
      }
      if (!fetchIfMissing) return null;
      return await api.fetchReadingSpeechPack(
        docId: doc.id,
        voice: voiceId,
        pageIndex: pageIndex,
      );
    } catch (_) {
      return null;
    }
  }

  Future<String> _resolveSpeakUrl({
    required ReadingSpeakUnit unit,
    required String voiceId,
    required Map<String, String> packUrls,
  }) {
    final String key = normalizeReadingSpeechText(unit.text);
    final String? packUrl = packUrls[key];
    if (packUrl != null && packUrl.isNotEmpty) {
      return Future<String>.value(packUrl);
    }
    return ref
        .read(acquireApiClientProvider)
        .readingSpeech(unit.text, voiceId)
        .timeout(const Duration(seconds: 90));
  }

  Future<void> _playContinuous(ReadingDoc doc) async {
    if (_continuousPlaying) {
      await _stopContinuous();
      return;
    }
    if (!await _allowReadingAudio()) return;
    if (!mounted || _continuousPlaying) return;
    final int generation = ++_continuousGeneration;
    bool active() => mounted && generation == _continuousGeneration;
    _ensurePages(doc);
    final api = ref.read(acquireApiClientProvider);
    final voiceId = _ttsGender.aliyunVoiceId;
    final narration = ReadingNarration();
    final player = Player();
    _readingAudio = player;
    setState(() => _continuousPlaying = true);
    try {
      Future<Map<String, dynamic>?>? ahead;
      final String bookKey = readingSharedPackSegment(doc.id);
      Map<String, dynamic> index = const {};
      if (bookKey == 'catalog_00e44c299d02edf8' ||
          bookKey == 'se-l-frank-baum-the-wonderful-wizard-of-oz' ||
          bookKey == 'ebook-harry-potter-01') {
        final published = await api.fetchPublishedReadingSpeechPack(
          relativePath: '/media/reading/packs/$bookKey/${readingVoiceSegment(voiceId)}/sentence-index-v1.json',
          voice: voiceId,
        ).timeout(const Duration(seconds: 2), onTimeout: () => null).catchError((Object _) => null);
        if (published?['index'] is Map<String, dynamic>) {
          index = published!['index'] as Map<String, dynamic>;
        }
      }
      bool spoke = false;
      while (active()) {
        final pageIndex = _pageIndex;
        final pageText = _pageText;
        final initial = splitReadingSpeakUnits(pageText);
        if (initial.isEmpty) ahead = null;
        if (initial.isNotEmpty) {
          spoke = true;
          final pack = index.isNotEmpty
              ? null
              : await (ahead ?? _warmPageSpeech(doc, pageIndex: pageIndex))
                    .timeout(
                      const Duration(milliseconds: 1500),
                      onTimeout: () => null,
                    );
          if (!active()) return;
          ahead = null;
          final urls = <String, String>{...readingPackUrlsInPage(
            pageText,
            readingPackUrlByText(
              pack,
              absoluteUrl: api.absoluteReadingMediaUrl,
            ),
          )};
          final units = alignPublishedNarration(pageText, initial, index, voiceId,
            api.absoluteReadingMediaUrl, urls);
          await narration.page(
            units: units,
            active: active,
            resolve: (unit) =>
                _resolveSpeakUrl(unit: unit, voiceId: voiceId, packUrls: urls),
            onUnit: (i) {
              if (index.isEmpty &&
                  i == units.length - 1 &&
                  pageIndex + 1 < _pages.length) {
                ahead = _warmPageSpeech(doc, pageIndex: pageIndex + 1);
              }
              setState(() {
                _speakUnitIndex = i;
                _speakUnitCount = units.length;
                _highlightWordIndex = units[i].firstWordIndex;
                _audioPos = _audioDur = Duration.zero;
              });
            },
            synthesize: (unit) => _generateSelectedNarration(unit.text, voiceId),
            fallback: (unit) async {
              if (!active()) return;
              _noticeDeviceFallbackOnce();
              await ref.read(wordPronunciationServiceProvider).speak(
                unit.text,
                rate: _effectiveRate,
                preferCloud: false,
                allowSynthesisFallback: true,
              );
            },
            play: (url, unit) async {
              try {
                await player.stop();
                if (!active()) return;
                final Completer<void> done = Completer<void>();
                _readingDone = done;
                // Errors can arrive before open() returns.
                done.future.ignore();
                Timer? stalled;
                void resetWatchdog() {
                  stalled?.cancel();
                  stalled = Timer(const Duration(seconds: 8), () {
                    if (!done.isCompleted)
                      done.completeError(TimeoutException('audio stalled'));
                  });
                }

                resetWatchdog();
                Duration lastPosition = Duration.zero;
                bool started = false;
                bool sawProgress = false;
                bool finishing = false;
                const endGrace = Duration(milliseconds: 60);
                // media_kit often keeps completed=true across open(); ignore EOS until
                // this unit has actually started and advanced.
                void scheduleFinish() {
                  if (done.isCompleted || finishing) return;
                  if (!started || !sawProgress) return;
                  finishing = true;
                  unawaited(() async {
                    await Future<void>.delayed(endGrace);
                    if (!done.isCompleted) done.complete();
                  }());
                }

                final StreamSubscription<bool> playing = player.stream.playing
                    .listen((bool value) {
                      if (value) {
                        started = true;
                        return;
                      }
                      if (started && sawProgress && player.state.completed)
                        scheduleFinish();
                    });
                final StreamSubscription<bool> completed = player
                    .stream
                    .completed
                    .listen((bool value) {
                      if (value && started && sawProgress) scheduleFinish();
                    });
                final StreamSubscription<String> errors = player.stream.error
                    .listen((String error) {
                      if (!done.isCompleted)
                        done.completeError(StateError(error));
                    });
                final int pageWordBase = unit.firstWordIndex;
                final StreamSubscription<Duration>
                position = player.stream.position.listen((Duration position) {
                  if (!mounted || generation != _continuousGeneration) {
                    if (!done.isCompleted) done.complete();
                    return;
                  }
                  if (position > lastPosition) {
                    lastPosition = position;
                    sawProgress = true;
                    resetWatchdog();
                  }
                  final Duration total = player.state.duration;
                  final int durationMs = total.inMilliseconds;
                  if (durationMs <= 0) return;
                  // Near the end, treat as finished even if completed is sticky.
                  if (started &&
                      sawProgress &&
                      position.inMilliseconds >= durationMs - 40) {
                    scheduleFinish();
                  }
                  final int local =
                      (position.inMilliseconds / durationMs * unit.wordCount)
                          .floor()
                          .clamp(0, unit.wordCount - 1);
                  if (_audioSeeking) {
                    setState(() => _highlightWordIndex = pageWordBase + local);
                    return;
                  }
                  setState(() {
                    _audioPos = position;
                    _audioDur = total;
                    _highlightWordIndex = pageWordBase + local;
                  });
                });
                try {
                  await player
                      .open(Media(url), play: true)
                      .timeout(const Duration(seconds: 8));
                  final double cloudRate = _cloudPlaybackRate;
                  if ((cloudRate - 1.0).abs() > 0.02) {
                    await player.setRate(cloudRate);
                  }
                  await done.future.timeout(
                    const Duration(minutes: 5) + endGrace,
                  );
                } finally {
                  stalled?.cancel();
                  if (identical(_readingDone, done)) _readingDone = null;
                  await playing.cancel();
                  await completed.cancel();
                  await errors.cancel();
                  await position.cancel();
                }
              } catch (_) {
                await player.stop();
                rethrow;
              }
            },
          );
        }
        if (!active() || pageIndex + 1 >= _pages.length) break;
        _openPage(doc, pageIndex + 1, automatic: true);
        await Future<void>.delayed(Duration.zero);
      }
      if (!spoke && active()) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('没有可朗读的英文句子')));
      }
    } catch (error) {
      if (mounted && generation == _continuousGeneration) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '所选音色暂时无法播放，请稍后重试。',
            ),
          ),
        );
      }
    } finally {
      if (identical(_readingAudio, player)) _readingAudio = null;
      try {
        await player.dispose();
      } catch (_) {}
      if (mounted && generation == _continuousGeneration) {
        setState(() {
          _continuousPlaying = false;
          _highlightWordIndex = null;
          _audioPos = Duration.zero;
          _audioDur = Duration.zero;
          _speakUnitIndex = 0;
          _speakUnitCount = 0;
          _audioSeeking = false;
        });
      }
    }
  }

  Future<void> _openMouthVideo(String lexeme) async {
    final FoundationMediaManifest manifest = await ref.read(
      foundationMediaManifestProvider.future,
    );
    final String key = normalizeWord(lexeme);
    FoundationMediaItem? hit;
    for (final String book in const <String>[
      'foundation_ipa_48',
      'foundation_phonics',
      'phonics_jolly',
      'ipa',
    ]) {
      hit = manifest.lookup(book, key);
      if (hit?.hasVideo ?? false) break;
      hit = null;
    }
    // Fall back: any item whose key matches.
    if (hit == null) {
      final String want = FoundationMediaManifest.normKey(key);
      for (final FoundationMediaItem item in manifest.items) {
        if (FoundationMediaManifest.normKey(item.key) == want &&
            item.hasVideo) {
          hit = item;
          break;
        }
      }
    }
    if (!mounted) return;
    if (hit == null || !(hit.hasVideo)) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('暂无该词/音素的口型视频（需已上传到服务器）')));
      return;
    }
    await showFoundationMediaVideoSheet(
      context,
      title: '口型示范 · $key',
      videoUrl: hit.videoUrl!,
    );
  }

  int _listsSignature(ReadingVocabLists lists, Set<String> learned) {
    final List<String> knownSorted = lists.known.toList()..sort();
    final List<String> focusSorted = lists.focus.toList()..sort();
    return Object.hash(
      Object.hashAll(knownSorted),
      Object.hashAll(focusSorted),
      learned.length,
    );
  }

  void _invalidateGlosses({
    bool clearCache = false,
    bool dropInteractive = true,
  }) {
    _glossDocId = null;
    _glossPageIndex = -1;
    if (dropInteractive) {
      _interactiveReady = false;
      _interactivePage = -1;
    }
    if (clearCache) {
      _glossByPage.clear();
      _hardGlosses = const <String, String>{};
    }
  }

  Future<Map<String, String>> _buildPageGlosses({
    required ReadingDoc doc,
    required int pageIndex,
    required ReadingFrequencyLexicon lexicon,
    required OfflineWordDictionary dictionary,
    required ReadingVocabLists lists,
    required Set<String> known,
  }) async {
    if (pageIndex < 0 || pageIndex >= _pages.length) {
      return const <String, String>{};
    }
    final Map<String, String>? cached = _glossByPage[pageIndex];
    if (cached != null &&
        _glossDocId == doc.id &&
        _glossThreshold == _freqThreshold) {
      return cached;
    }
    final List<String> tokens = extractReadingWordTokens(_pages[pageIndex]);
    final Map<String, String> glosses = await buildHardWordGlosses(
      words: tokens.toSet(),
      lexicon: lexicon,
      dictionary: dictionary,
      threshold: _freqThreshold,
      known: known,
      focus: lists.focus,
    );
    _glossByPage[pageIndex] = glosses;
    return glosses;
  }

  Future<void> _ensureGlosses(ReadingDoc doc) async {
    final ReadingVocabLists lists = ref.read(readingVocabListsProvider);
    final Set<String> learned = ref.read(learnedVocabularyProvider);
    final int listsSig = _listsSignature(lists, learned);
    _ensurePages(doc);
    final int page = _pageIndex;
    if (_glossDocId == doc.id &&
        _glossThreshold == _freqThreshold &&
        _glossListsSig == listsSig &&
        _glossPageIndex == page &&
        _glossByPage.containsKey(page)) {
      _hardGlosses = _glossByPage[page]!;
      return;
    }
    final bool settingsChanged =
        _glossDocId != doc.id ||
        _glossThreshold != _freqThreshold ||
        _glossListsSig != listsSig;
    if (settingsChanged) {
      _glossByPage.clear();
    }
    _glossDocId = doc.id;
    _glossThreshold = _freqThreshold;
    _glossListsSig = listsSig;
    _glossPageIndex = page;
    if (mounted) setState(() => _glossLoading = true);
    try {
      final ReadingFrequencyLexicon lexicon = await ref.read(
        readingFrequencyLexiconProvider.future,
      );
      final OfflineWordDictionary dictionary = ref.read(
        offlineWordDictionaryProvider,
      );
      await dictionary.ensureLoaded();
      final Set<String> known = effectiveKnownWords(
        lists: lists,
        learned: learned,
      );
      final Map<String, String> glosses = await _buildPageGlosses(
        doc: doc,
        pageIndex: page,
        lexicon: lexicon,
        dictionary: dictionary,
        lists: lists,
        known: known,
      );
      final List<String> tokens = extractReadingWordTokens(
        page < _pages.length ? _pages[page] : '',
      );
      final double rate = unknownWordRate(
        words: tokens,
        lexicon: lexicon,
        threshold: _freqThreshold,
        known: known,
        focus: lists.focus,
      );
      if (!mounted || _glossDocId != doc.id || _pageIndex != page) return;
      setState(() {
        _hardGlosses = glosses;
        _unknownRate = rate;
        _glossLoading = false;
      });
      // Prefetch the next page while the user reads.
      final int next = page + 1;
      if (next < _pages.length && !_glossByPage.containsKey(next)) {
        unawaited(
          _buildPageGlosses(
            doc: doc,
            pageIndex: next,
            lexicon: lexicon,
            dictionary: dictionary,
            lists: lists,
            known: known,
          ),
        );
      }
    } catch (_) {
      if (!mounted || _glossDocId != doc.id) return;
      setState(() {
        _hardGlosses = const <String, String>{};
        _unknownRate = null;
        _glossLoading = false;
      });
    }
  }

  void _schedulePrepareInteractive(ReadingDoc doc) {
    if (_prepareScheduled) return;
    if (_interactiveReady && _interactivePage == _pageIndex) return;
    _prepareScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _prepareScheduled = false;
      if (!mounted) return;
      unawaited(_prepareInteractivePage(doc));
    });
  }

  /// Plain text first; enable taps ASAP. Glosses fill in without blocking open
  /// (ECDICT + hard-word pass used to stall 绿野仙踪 on「正在打开」).
  Future<void> _prepareInteractivePage(ReadingDoc doc) async {
    final int gen = ++_prepareGeneration;
    final int page = _pageIndex;
    if (_interactiveReady && _interactivePage == page) return;
    _ensurePages(doc);
    if (!_continuousPlaying) unawaited(_warmPageSpeech(doc, pageIndex: page));
    // Yield so the plain-text frame can paint before heavy span build.
    await Future<void>.delayed(Duration.zero);
    if (!mounted || gen != _prepareGeneration || _pageIndex != page) return;
    setState(() {
      _interactiveReady = true;
      _interactivePage = page;
    });
    unawaited(_ensureGlosses(doc));
  }

  Future<void> _playRemoteAudio(FoundationMediaItem item) async {
    final String? url = item.audioUrl;
    if (url == null || url.isEmpty || _playingRemote) return;
    setState(() => _playingRemote = true);
    try {
      await ref
          .read(wordPronunciationServiceProvider)
          .speak(item.key, recordedUrl: url, allowSynthesisFallback: false);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('朗读音频暂不可用（需已上传到服务器）')));
      }
    } finally {
      if (mounted) setState(() => _playingRemote = false);
    }
  }

  void _scheduleProgressSave(ReadingDoc doc, {bool flush = false}) {
    _saveDebounce?.cancel();
    if (_sliceMode) return;
    if (!_scroll.hasClients || !mounted || _pages.isEmpty || doc.plainText.isEmpty) return;
    final max = _scroll.position.maxScrollExtent;
    if (max <= 0) return;
    final fraction = (_scroll.offset / max).clamp(0.0, 1.0);
    // The scroll view covers one page, not the whole book.
    final offset = (_pageBaseOffset + (fraction * (_pageText.length - 1).clamp(0, _pageText.length)).round())
        .clamp(0, doc.plainText.length);
    void save() {
      if (!mounted) return;
      unawaited(ref.read(readingLibraryProvider.notifier).updateProgress(
        docId: doc.id, offsetChars: offset, percent: offset / doc.plainText.length,
      ));
    }
    if (flush) {
      save();
    } else {
      _saveDebounce = Timer(const Duration(milliseconds: 400), save);
    }
  }

  Future<void> _recordLearnedContext(String rawWord, String sentence) async {
    final String word = normalizeWord(rawWord);
    if (word.isEmpty || sentence.trim().isEmpty) return;
    try {
      await WordEncounterStore(
        account: ref.read(studyAccountProvider),
      ).recordContext(word, sentence);
    } catch (_) {}
  }

  Future<String> _translateSentenceQuiet(String sentence) async {
    final String text = sentence.trim();
    if (text.isEmpty) return '';
    try {
      final String? zh = await ref
          .read(wordLookupServiceProvider)
          .translateSentence(
            sentence: text,
            settings: ref.read(learningSettingsProvider),
          )
          .timeout(const Duration(seconds: 4), onTimeout: () => null);
      return (zh ?? '').trim();
    } catch (_) {
      return '';
    }
  }

  Future<void> _favoriteFromReading({
    required ReadingDoc doc,
    required String lexeme,
    required String sentence,
    String? definitionCn,
  }) async {
    final String chinese = await _translateSentenceQuiet(sentence);
    if (!mounted) return;
    final bool ok = ref
        .read(wordBookProvider.notifier)
        .addFavoriteWord(
          rawWord: lexeme,
          episodeId: doc.episodeId ?? 'reading:${doc.id}',
          course: '阅读 · ${doc.title}',
          episode: doc.episodeTitle.isEmpty ? doc.title : doc.episodeTitle,
          time: '',
          lineKey: 'reading:${doc.id}:$lexeme',
          sentence: sentence,
          chinese: chinese,
          generatedDefinition: (definitionCn ?? '').trim().isEmpty
              ? null
              : definitionCn!.trim(),
        );
    if (!mounted) return;
    if (!ok) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('无法加入：$lexeme')));
      return;
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('已收藏 $lexeme · 正在生成 AI 解析')));
    await showVocabPreviewSheet(context, word: lexeme);
  }

  Future<void> _pauseReadingForLookup() async {
    // Opening a word/sentence card should not compete with continuous TTS.
    await _stopContinuous();
    if (_speakingSentence && mounted) {
      setState(() => _speakingSentence = false);
    }
    unawaited(_enqueueJingjiangReadingMoment());
  }

  /// 精讲模式: silently record current page/sentence (do not open teach sheet).
  Future<void> _enqueueJingjiangReadingMoment() async {
    final String focus = _focusedSentence.trim();
    final String page = _pageText.trim();
    if (focus.isEmpty && page.isEmpty) return;
    final ImmersiveTutorLaunchContext launch =
        ImmersiveTutorLaunchContext.fromReading(
          docId: widget.docId,
          focusedSentence: focus,
          pageOrDocPassage: page.isNotEmpty ? page : focus,
        );
    final CompanionTeachPolicy policy = ref.read(companionBallProvider).mode;
    final bool queued = await enqueueJingjiangIfEnabled(
      account: companionTeachAccount().isNotEmpty
          ? companionTeachAccount()
          : ref.read(studyAccountProvider),
      materialType: launch.materialType,
      materialId: launch.materialId,
      excerpt: launch.contextExcerpt,
      passage: launch.contextPassage,
      chinese: launch.chinese,
      policy: policy,
    );
    if (queued) {
      ref.read(companionBallProvider.notifier).syncPendingFromStore();
    }
  }

  List<String> _sentencesForPageQuiz() {
    String raw = _pageText.trim();
    List<String> sentences = splitReadingSentences(raw)
        .map((String s) => s.trim())
        .where((String s) => s.isNotEmpty)
        .take(30)
        .toList(growable: false);
    if (sentences.length < 2 &&
        _pageIndex + 1 < _pages.length &&
        _pages[_pageIndex + 1].trim().isNotEmpty) {
      raw = '$raw\n${_pages[_pageIndex + 1].trim()}';
      sentences = splitReadingSentences(raw)
          .map((String s) => s.trim())
          .where((String s) => s.isNotEmpty)
          .take(30)
          .toList(growable: false);
    }
    return sentences;
  }

  List<String> _targetWordsForPageQuiz() {
    final List<String> out = <String>[];
    final Set<String> seen = <String>{};
    void add(String raw) {
      final String key = normalizeWord(raw);
      if (key.length < 2 || !seen.add(key)) return;
      out.add(key);
    }

    for (final String w in ref.read(readingVocabListsProvider).focus) {
      add(w);
      if (out.length >= 20) return out;
    }
    for (final String w in _hardGlosses.keys) {
      add(w);
      if (out.length >= 20) return out;
    }
    return out;
  }

  Future<ReadingPageQuizBundle?> _preparePageComprehensionQuiz(
    ReadingDoc doc,
  ) async {
    if (_loadingPageQuiz) return null;
    if (!ref.read(authSessionProvider).isLoggedIn) {
      throw StateError('请先登录后再使用 AI 伴读出题');
    }
    final List<String> sentences = _sentencesForPageQuiz();
    if (sentences.length < 2) {
      throw StateError('本节内容太短，翻到内容更完整的一页再试');
    }
    final List<String> targetWords = _targetWordsForPageQuiz();
    final String topic = '${doc.displayTitle} · 第 ${_pageIndex + 1} 节';
    await _pauseReadingForLookup();
    if (!mounted) return null;
    setState(() => _loadingPageQuiz = true);
    try {
      try {
        final List<Map<String, dynamic>> raw = await ref
            .read(acquireApiClientProvider)
            .generateReadingQuiz(
              sentences: sentences,
              targetWords: targetWords,
            );
        final List<CourseQuizItem> quiz = raw
            .map(CourseQuizItem.fromJson)
            .where((CourseQuizItem item) => item.options.length == 4)
            .toList(growable: false);
        if (quiz.isNotEmpty) {
          return ReadingPageQuizBundle(
            quiz: quiz,
            sentences: sentences,
            topic: topic,
          );
        }
      } catch (_) {
        // Fall through to local grounded items so伴读出题 still works offline/API-slow.
      }
      final List<CourseQuizItem> fallback = buildReadingPageQuizFallback(
        sentences: sentences,
        targetWords: targetWords,
      );
      if (fallback.isEmpty) return null;
      return ReadingPageQuizBundle(
        quiz: fallback,
        sentences: sentences,
        topic: topic,
        fromFallback: true,
      );
    } finally {
      if (mounted) setState(() => _loadingPageQuiz = false);
    }
  }

  Future<void> _openPreparedPageQuiz(
    ReadingDoc doc,
    ReadingPageQuizBundle bundle,
  ) async {
    if (!mounted || bundle.quiz.isEmpty) return;
    if (bundle.fromFallback && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('DeepSeek 暂不可用，已用本节原文生成练习题')),
      );
    }
    final CourseQuizResult? result = await Navigator.of(context).push(
      MaterialPageRoute<CourseQuizResult>(
        builder: (_) => CourseUnitQuizScreen(
          topic: bundle.topic,
          quiz: bundle.quiz,
          sentences: bundle.sentences,
        ),
      ),
    );
    if (!mounted || result == null) return;
    final double accuracy = result.total <= 0
        ? 0
        : result.correct / result.total;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '本节理解题 ${result.correct}/${result.total}'
          '${accuracy >= 0.75 ? ' · 很棒' : ''}',
        ),
      ),
    );
    if (accuracy >= 0.7) {
      try {
        await ref
            .read(acquireApiClientProvider)
            .commerceEarnPoints(
              reason: 'reading_quiz_pass',
              meta: <String, dynamic>{
                'accuracy': accuracy,
                'content_id': '${doc.id}:p$_pageIndex',
                'duration_ratio': 1.0,
              },
            );
      } catch (_) {}
    }
  }

  Future<void> _refreshReadingGlosses(ReadingDoc doc) async {
    _invalidateGlosses(clearCache: true, dropInteractive: false);
    if (mounted) setState(() {});
    await _ensureGlosses(doc);
  }

  /// After lookup: keep Chinese under the word until the learner 斩掉 it.
  Future<void> _markLookedUpWordForGloss({
    required ReadingDoc doc,
    required String lexeme,
  }) async {
    final ReadingVocabLists lists = ref.read(readingVocabListsProvider);
    if (lists.isKnown(lexeme)) return;
    await ref.read(readingVocabListsProvider.notifier).markFocus(lexeme);
    if (!mounted) return;
    await _refreshReadingGlosses(doc);
  }

  /// Manual 斩: hide inline Chinese for this word from now on.
  Future<void> _slashWordTranslation({
    required ReadingDoc doc,
    required String lexeme,
  }) async {
    await ref.read(readingVocabListsProvider.notifier).markKnown(lexeme);
    if (!mounted) return;
    await _refreshReadingGlosses(doc);
  }

  Future<void> _showLookupCard({
    required ReadingDoc doc,
    required String rawLexeme,
    required String sentence,
  }) async {
    final String lexeme = rawLexeme.trim();
    if (lexeme.length < 2) return;
    await _pauseReadingForLookup();
    if (!mounted) return;
    if (sentence.trim().isNotEmpty) {
      setState(() => _focusedSentence = sentence.trim());
    }
    unawaited(_recordLearnedContext(lexeme, sentence));
    unawaited(_markLookedUpWordForGloss(doc: doc, lexeme: lexeme));
    if (!mounted) return;
    final String fallback =
        _hardGlosses[normalizeWord(lexeme)] ??
        _hardGlosses[lexeme.toLowerCase()] ??
        '';
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (BuildContext ctx) {
        final double maxH = MediaQuery.sizeOf(ctx).height * 0.62;
        final bool alreadySlashed = ref
            .read(readingVocabListsProvider)
            .isKnown(lexeme);
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              12,
              0,
              12,
              MediaQuery.paddingOf(ctx).bottom + 12,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Wrap(
                  spacing: 8,
                  children: <Widget>[
                    TextButton.icon(
                      onPressed: () {
                        unawaited(
                          _speakReading(
                            lexeme,
                            rate: (_effectiveRate * 0.7).clamp(0.5, 1.0),
                          ),
                        );
                      },
                      icon: const Icon(Icons.slow_motion_video_rounded),
                      label: const Text('慢读'),
                    ),
                    TextButton.icon(
                      onPressed: () => unawaited(_openMouthVideo(lexeme)),
                      icon: const Icon(Icons.face_retouching_natural_outlined),
                      label: const Text('口型'),
                    ),
                    TextButton.icon(
                      onPressed: alreadySlashed
                          ? null
                          : () {
                              Navigator.pop(ctx);
                              unawaited(
                                _slashWordTranslation(
                                  doc: doc,
                                  lexeme: lexeme,
                                ).then((_) {
                                  if (!mounted) return;
                                  showMasteryFx(context);
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text('已斩掉：$lexeme · 不再显示中文'),
                                    ),
                                  );
                                }),
                              );
                            },
                      icon: Icon(
                        alreadySlashed
                            ? Icons.check_circle_rounded
                            : Icons.content_cut_rounded,
                      ),
                      label: Text(alreadySlashed ? '已斩' : '斩掉'),
                    ),
                    TextButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        unawaited(
                          ref
                              .read(readingVocabListsProvider.notifier)
                              .markFocus(lexeme)
                              .then((_) => _refreshReadingGlosses(doc))
                              .then((_) {
                                if (!mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text('继续显示中文：$lexeme')),
                                );
                              }),
                        );
                      },
                      icon: const Icon(Icons.translate_rounded),
                      label: const Text('显示中文'),
                    ),
                  ],
                ),
                WordLookupPopupCard(
                  flashcardModule: 'reading',
                  rawWord: lexeme,
                  contextSentence: sentence,
                  episodeId: doc.episodeId ?? 'reading:${doc.id}',
                  fallbackDefinitionCn: fallback.isEmpty ? null : fallback,
                  maxHeight: maxH,
                  // Never let device/Edge/CosyVoice “偷跑”; reading uses book voice only.
                  allowSynthesisFallback: false,
                  onClose: () => Navigator.pop(ctx),
                  onPronounce: () {
                    unawaited(
                      ref.read(wordPronunciationServiceProvider).stop(),
                    );
                  },
                  pronounceOverride:
                      (String text, {String language = 'en-US'}) async {
                        if (language.toLowerCase().startsWith('zh')) {
                          // Chinese gloss: stay silent rather than OEM TTS.
                          return;
                        }
                        await _speakReading(text);
                      },
                  onFavorite: (String? definitionCn) {
                    Navigator.pop(ctx);
                    unawaited(
                      _favoriteFromReading(
                        doc: doc,
                        lexeme: lexeme,
                        sentence: sentence,
                        definitionCn: definitionCn,
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _onSentenceLongPress({
    required ReadingDoc doc,
    required int start,
    required int end,
  }) async {
    final ({int start, int end, String text}) bounds = sentenceBounds(
      doc.plainText,
      start,
      end,
    );
    final String sentence = bounds.text;
    if (sentence.isEmpty) return;
    await _pauseReadingForLookup();
    if (!mounted) return;
    setState(() => _focusedSentence = sentence);

    String? zh;
    if (_sentenceTranslate) {
      try {
        zh = await ref
            .read(wordLookupServiceProvider)
            .translateSentence(
              sentence: sentence,
              settings: ref.read(learningSettingsProvider),
            );
      } catch (_) {
        zh = null;
      }
    }
    if (!mounted) return;

    // Do not auto-speak on long-press — that felt like “AI 语音偷跑”.
    // User explicitly taps「朗读」below when they want audio.

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext ctx) {
        return Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            8,
            20,
            MediaQuery.paddingOf(ctx).bottom + 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const Text(
                '整句',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
              const SizedBox(height: 8),
              Text(
                sentence,
                style: const TextStyle(height: 1.45, fontSize: 16),
              ),
              if ((zh ?? '').trim().isNotEmpty) ...<Widget>[
                const SizedBox(height: 10),
                Text(
                  zh!.trim(),
                  style: const TextStyle(
                    height: 1.4,
                    fontSize: 15,
                    color: Color(0xFF4A4A52),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: _speakingSentence
                    ? null
                    : () async {
                        setState(() => _speakingSentence = true);
                        try {
                          await _speakReading(sentence);
                        } finally {
                          if (mounted) {
                            setState(() => _speakingSentence = false);
                          }
                        }
                      },
                icon: Icon(
                  _speakingSentence
                      ? Icons.hourglass_top_rounded
                      : Icons.volume_up_rounded,
                ),
                label: Text(_speakingSentence ? '朗读中…' : '再读一遍'),
                style: FilledButton.styleFrom(
                  backgroundColor: AppDesignTokens.brandGreenDark,
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () {
                  final bool next = !_sentenceTranslate;
                  setState(() => _sentenceTranslate = next);
                  unawaited(_persistPrefs());
                  Navigator.pop(ctx);
                  if (next) {
                    unawaited(
                      _onSentenceLongPress(doc: doc, start: start, end: end),
                    );
                  }
                },
                child: Text(_sentenceTranslate ? '句译：开（点此关闭）' : '句译：关（点此开启）'),
              ),
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  unawaited(
                    showAiGrammarAnalysisSheet(
                      context,
                      english: sentence,
                      chinese: (zh ?? '').trim(),
                      episodeId: 'reading:${doc.id}',
                    ),
                  );
                },
                icon: const Icon(Icons.auto_awesome_outlined),
                label: const Text('句子语法解析'),
              ),
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  final String gloss = (zh ?? '').trim();
                  unawaited(
                    openCompanionPassage(
                      context,
                      CompanionPassage(
                        doc.displayTitle,
                        gloss.isEmpty ? sentence : '$sentence\n$gloss',
                        type: 'reading',
                        id: doc.id,
                        level: doc.level,
                        page: CompanionPage(
                          title: doc.displayTitle,
                          number: _pageIndex + 1,
                          total: _pages.length,
                        ),
                      ),
                    ),
                  );
                },
                icon: const Icon(Icons.psychology_alt_outlined),
                label: const Text('随时问伴读'),
              ),
              if (_soeEnabled) ...<Widget>[
                const SizedBox(height: 12),
                AssessmentPanel(reference: sentence),
              ] else
                TextButton(
                  onPressed: () {
                    setState(() => _soeEnabled = true);
                    unawaited(_persistPrefs());
                    Navigator.pop(ctx);
                    unawaited(
                      _onSentenceLongPress(doc: doc, start: start, end: end),
                    );
                  },
                  child: const Text('开启跟读评测（可选）'),
                ),
            ],
          ),
        );
      },
    );
  }

  void _addHardWordsToBook(ReadingDoc doc) {
    int added = 0;
    final List<String> enrolled = <String>[];
    for (final MapEntry<String, String> e in _hardGlosses.entries.take(25)) {
      final bool ok = ref
          .read(wordBookProvider.notifier)
          .addFavoriteWord(
            rawWord: e.key,
            episodeId: doc.episodeId ?? 'reading:${doc.id}',
            course: '阅读难词 · ${doc.title}',
            episode: doc.title,
            time: '',
            lineKey: 'reading:${doc.id}:hard:${e.key}',
            sentence: '',
            chinese: e.value,
            generatedDefinition: e.value,
          );
      if (ok) {
        added += 1;
        if (ref.read(wordBookProvider.notifier).enrollForReview(e.key)) {
          enrolled.add(e.key);
        }
      }
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          added == 0
              ? '没有可加入的难词'
              : '已加入 $added 个难词到复习'
                    '${enrolled.isEmpty ? '' : '（${enrolled.length} 个已入队）'}',
        ),
      ),
    );
  }

  void _openFreqSheet() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext ctx) {
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setModal) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                8,
                20,
                MediaQuery.paddingOf(ctx).bottom + 20,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  const Text(
                    '自动生词阈值（随水平）',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '按估计词汇量自动对齐 i+1：高亮 / 词下中文为词频 > $_freqThreshold。'
                    '水平变化后会自动更新；也可临时拖动。',
                    style: const TextStyle(color: Color(0xFF626262)),
                  ),
                  Slider(
                    value: kReadingFreqThresholdBands
                        .indexOf(_freqThreshold)
                        .clamp(0, kReadingFreqThresholdBands.length - 1)
                        .toDouble(),
                    min: 0,
                    max: (kReadingFreqThresholdBands.length - 1).toDouble(),
                    divisions: kReadingFreqThresholdBands.length - 1,
                    label: '$_freqThreshold',
                    onChanged: (double v) {
                      final int next = kReadingFreqThresholdBands[v.round()];
                      setModal(() => _freqThreshold = next);
                      setState(() {
                        _freqThreshold = next;
                        _glossDocId = null;
                      });
                      unawaited(_persistPrefs());
                    },
                  ),
                  Wrap(
                    spacing: 8,
                    children: <Widget>[
                      for (final int band in kReadingFreqThresholdBands)
                        ChoiceChip(
                          label: Text('${band ~/ 1000}k'),
                          selected: _freqThreshold == band,
                          onSelected: (_) {
                            setModal(() => _freqThreshold = band);
                            setState(() {
                              _freqThreshold = band;
                              _invalidateGlosses(clearCache: true);
                            });
                            unawaited(_persistPrefs());
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      unawaited(showReadingVocabListsSheet(context, ref));
                    },
                    icon: const Icon(Icons.rule_folder_outlined),
                    label: const Text('管理黑白名单'),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(adaptiveReadingFreqThresholdProvider, (
      int? prev,
      int next,
    ) {
      if (prev == next) return;
      syncAdaptiveFreqThresholdToPrefs(next);
      if (!mounted || next == _freqThreshold) return;
      setState(() => _freqThreshold = next);
      // Keep the page interactive; only refresh glosses (avoid reopen loop).
      _invalidateGlosses(clearCache: true, dropInteractive: false);
      final ReadingDoc? live = _liveDoc();
      if (live != null) unawaited(_ensureGlosses(live));
    });
    final ReadingLibraryState library = ref.watch(readingLibraryProvider);
    final ReadingDoc? rawDoc = library.docById(widget.docId);
    final ReadingDoc? doc = rawDoc == null ? null : _applySlice(rawDoc);
    if (!library.ready) {
      return PadScaffold(
        currentDestination: AppNavDestination.reading,
        showNavigation: false,
        showContinueLearning: false,
        topBar: PadTopBar(
          title: '阅读',
          leading: PadBackButton(onPressed: _goBack),
        ),
        body: Center(
          child: CircularProgressIndicator(color: AppDesignTokens.navAccent),
        ),
      );
    }
    if (doc == null) {
      return PadScaffold(
        currentDestination: AppNavDestination.reading,
        showNavigation: false,
        showContinueLearning: false,
        topBar: PadTopBar(
          title: '阅读',
          leading: PadBackButton(onPressed: _goBack),
        ),
        body: Center(
          child: Text(
            '找不到这篇读物',
            style: TextStyle(color: AppDesignTokens.textSecondary),
          ),
        ),
      );
    }
    // Keep watching long-novel TTS prep so continuous read can use it when
    // ready — but never block the first paint of the book text.
    if (readingDocNeedsCloudPrep(doc)) {
      ref.watch(readingBookPrepProvider(doc.id));
    }
    _ensurePages(doc);
    if (!_opened) {
      _opened = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_markReadingOpenedForToday(doc));
        if (_scroll.hasClients) {
          _scroll.jumpTo(0);
        }
      });
    }
    _schedulePrepareInteractive(doc);

    final bool showChinese = _mode.showInlineChinese;
    final bool useInteractive =
        _interactiveReady && _interactivePage == _pageIndex;
    final Set<int> patternWordIndexes = _patternWordIndexes(_pageText);
    final Color bg = readingBackgroundColor(_dark);
    final Color fg = readingForegroundColor(_dark);
    final AsyncValue<FoundationMediaManifest> mediaAsync = ref.watch(
      readingContentMediaProvider,
    );
    final AsyncValue<ReadingChapterIllustrationManifest?> illAsync = ref.watch(
      readingChapterIllustrationsProvider(doc.id),
    );
    final FoundationMediaItem? remoteMedia = mediaAsync.maybeWhen(
      data: (FoundationMediaManifest m) =>
          readingMediaForDoc(m, doc.id) ??
          readingMediaForDoc(m, doc.title) ??
          readingMediaForDoc(m, doc.sourceLabel),
      orElse: () => null,
    );
    final SubtitleChunkHighlighter? chunks = ref
        .watch(readingChunkHighlighterProvider)
        .asData
        ?.value;
    final Set<String> learned = ref.watch(learnedVocabularyProvider);
    final String rateLabel = _unknownRate == null
        ? ''
        : ' · 生词率 ${(_unknownRate! * 100).toStringAsFixed(1)}%';

    return PadScaffold(
      currentDestination: AppNavDestination.reading,
      showContinueLearning: false,
      showNavigation: false,
      topBar: PadTopBar(
        title: _slice == null
            ? doc.displayTitle
            : '${_slice!.topicLabel} · ${_slice!.fraction}',
        trailing: const SizedBox.shrink(),
        description: !useInteractive
            ? '正在打开 · 可先阅读，标注稍后出现'
            : _slice != null
            ? '${doc.displayTitle} · 约 ${_slice!.estimatedMinutes} 分钟 · ${_slice!.wordCount} 词'
            : (_mode == ReadingStudyMode.immersion
                  ? '沉浸 · ${_ttsGender.labelCn} · 连续朗读${_slowMode ? ' · 慢读' : ''}$rateLabel'
                  : '精读 · ${_ttsGender.labelCn} · 难词(>$_freqThreshold)${_slowMode ? ' · 慢读' : ''}$rateLabel'),
        leading: PadBackButton(onPressed: _goBack),
        actions: <Widget>[
          IconButton(tooltip: '语块情景课', icon: const Icon(Icons.extension_outlined), onPressed: () => openChunkStudio(context, sentence: _pageText, fromPage: true)),
          TextButton(
            key: const Key('reading-eye-care-toggle'),
            onPressed: _toggleEyeCare,
            child: Text(
              readingEyeCareButtonLabel(_dark),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          IconButton(
            tooltip: '选择朗读音色（当前：${_ttsGender.labelCn}）',
            onPressed: () => unawaited(_toggleTtsGender()),
            icon: Icon(
              _ttsGender.asBookPairVoice == ReadingTtsGender.female
                  ? Icons.woman_rounded
                  : Icons.man_rounded,
              color: AppDesignTokens.brandGreenDark,
            ),
          ),
          IconButton(
            tooltip: _mode == ReadingStudyMode.immersion ? '切换精读' : '切换沉浸',
            onPressed: () {
              setState(() {
                _mode = _mode == ReadingStudyMode.immersion
                    ? ReadingStudyMode.intensive
                    : ReadingStudyMode.immersion;
              });
              unawaited(_persistPrefs());
            },
            icon: Icon(
              _mode == ReadingStudyMode.immersion
                  ? Icons.menu_book_outlined
                  : Icons.auto_stories_rounded,
              color: _mode == ReadingStudyMode.intensive
                  ? AppDesignTokens.brandGreenDark
                  : null,
            ),
          ),
          PopupMenuButton<String>(
            tooltip: '更多',
            onSelected: (String value) {
              switch (value) {
                case 'voice_female':
                  setState(() => _ttsGender = ReadingTtsGender.female);
                  unawaited(saveReadingTtsGender(_ttsGender));
                case 'voice_male':
                  setState(() => _ttsGender = ReadingTtsGender.male);
                  unawaited(saveReadingTtsGender(_ttsGender));
                case 'slow':
                  setState(() => _slowMode = !_slowMode);
                  unawaited(_persistPrefs());
                  final Player? player = _readingAudio;
                  if (player != null) {
                    unawaited(player.setRate(_cloudPlaybackRate));
                  }
                case 'freq':
                  _openFreqSheet();
                case 'hard':
                  _addHardWordsToBook(doc);
                case 'remote':
                  if (remoteMedia != null) {
                    unawaited(_playRemoteAudio(remoteMedia));
                  }
                case 'lists':
                  unawaited(showReadingVocabListsSheet(context, ref));
                case 'theme':
                  _toggleEyeCare();
                case 'episode':
                  if ((doc.episodeId ?? '').isNotEmpty) {
                    context.push(
                      '/episodes/${Uri.encodeComponent(doc.episodeId!)}',
                    );
                  }
                case 'slice_full':
                  context.pushReplacement(
                    '/reading/${Uri.encodeComponent(widget.docId)}?full=1',
                  );
                case 'slice_today':
                  context.pushReplacement(
                    '/reading/${Uri.encodeComponent(widget.docId)}',
                  );
                case 'course_mode':
                  unawaited(
                    showEnableCourseModeSheet(
                      context: context,
                      ref: ref,
                      type: CoursePlanType.reading,
                      sourceId: doc.id,
                      title: doc.title,
                      plainText: doc.plainText,
                    ),
                  );
              }
            },
            itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
              PopupMenuItem<String>(
                value: 'voice_female',
                child: Text(
                  _ttsGender == ReadingTtsGender.female
                      ? '女声 · 龙安风悦有感情（当前）'
                      : '女声 · 龙安风悦有感情',
                ),
              ),
              PopupMenuItem<String>(
                value: 'voice_male',
                child: Text(
                  _ttsGender == ReadingTtsGender.male
                      ? '男声 · 龙泽有感情（当前）'
                      : '男声 · 龙泽有感情',
                ),
              ),
              const PopupMenuDivider(),
              PopupMenuItem<String>(
                value: 'slow',
                child: Text(_slowMode ? '关闭慢读' : '慢读模式'),
              ),
              const PopupMenuItem<String>(
                value: 'freq',
                child: Text('词频阈值 / 名单'),
              ),
              const PopupMenuItem<String>(value: 'lists', child: Text('黑白名单')),
              if (_hardGlosses.isNotEmpty)
                const PopupMenuItem<String>(
                  value: 'hard',
                  child: Text('难词进词书'),
                ),
              if (remoteMedia?.hasAudio ?? false)
                PopupMenuItem<String>(
                  value: 'remote',
                  enabled: !_playingRemote,
                  child: Text(_playingRemote ? '朗读中…' : '服务器朗读'),
                ),
              PopupMenuItem<String>(
                value: 'theme',
                child: Text(readingEyeCareButtonLabel(_dark)),
              ),
              if (doc.sourceType == ReadingSourceType.video &&
                  (doc.episodeId ?? '').isNotEmpty)
                const PopupMenuItem<String>(
                  value: 'episode',
                  child: Text('打开原集'),
                ),
              const PopupMenuDivider(),
              if (_sliceMode)
                const PopupMenuItem<String>(
                  value: 'slice_full',
                  child: Text('浏览全书'),
                )
              else if (widget.fullBook && isReadingSeriesCandidate(doc))
                const PopupMenuItem<String>(
                  value: 'slice_today',
                  child: Text('回到今日片'),
                ),
              const PopupMenuItem<String>(
                value: 'course_mode',
                child: Text('开启课程学习模式'),
              ),
            ],
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          if (_sliceMode) _buildSliceProgressBar(),
          Expanded(
            child: _buildReaderLayout(
              doc,
              bg,
              fg,
              ReadingDigitalHumanBallHost(
                doc: doc,
                focusedSentence: _focusedSentence,
                pagePassage: _pageText,
                onPauseForTeach: () =>
                    _pauseReadingForTeach(captureResume: true),
                onResumeAfterTeach: _resumeReadingAfterTeach,
                onPreparePageQuiz: () => _preparePageComprehensionQuiz(doc),
                onOpenPageQuiz: (ReadingPageQuizBundle bundle) =>
                    _openPreparedPageQuiz(doc, bundle),
                child: ColoredBox(
                  key: Key('reading-surface-${readingSurfaceTheme(_dark)}'),
                  color: bg,
                  child: Stack(
                    children: <Widget>[
                      NotificationListener<ScrollNotification>(
                        onNotification: (ScrollNotification n) {
                          if (n is ScrollUpdateNotification ||
                              n is ScrollEndNotification) {
                            if (n.depth == 0 && n.metrics.axis == Axis.vertical) {
                              _scheduleProgressSave(doc, flush: n is ScrollEndNotification);
                            }
                          }
                          return false;
                        },
                        child: BookFlipSwipe(
                          pageIndex: _pageIndex,
                          enabled: _pages.length > 1,
                          onPrev: _pageIndex == 0
                              ? null
                              : () => _openPage(doc, _pageIndex - 1),
                          onNext: _pageIndex >= _pages.length - 1
                              ? null
                              : () => _openPage(doc, _pageIndex + 1),
                          child: SingleChildScrollView(
                            controller: _scroll,
                            padding: EdgeInsets.fromLTRB(
                              22,
                              12,
                              22,
                              _continuousPlaying ? 132 : 40,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: <Widget>[
                                Text(
                                  doc.displayTitle,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 26,
                                    height: 1.25,
                                    fontFamily: 'Georgia',
                                    color: fg,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  '${doc.level} · ${doc.wordCount} words',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: fg.withValues(alpha: 0.6),
                                    fontSize: 12,
                                  ),
                                ),
                                const SizedBox(height: 28),
                                if (_paginating && doc.plainText.trim().isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 12),
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: <Widget>[
                                        SizedBox(
                                          width: 14,
                                          height: 14,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: fg.withValues(alpha: 0.5),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          _pages.isEmpty
                                              ? '正在排版…'
                                              : '正在排版后续页面…',
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: fg.withValues(alpha: 0.6),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                if (_mode.showChunkLegend || showChinese)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 10),
                                    child: Wrap(
                                      spacing: 8,
                                      runSpacing: 6,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: <Widget>[
                                        if (_mode.showChunkLegend) ...<Widget>[
                                          _LegendChip(
                                            color:
                                                SubtitleChunkHighlighter.legendColor(
                                                  SubtitleChunkKind.phrase,
                                                ),
                                            label: '词组',
                                            dark: _dark,
                                          ),
                                          _LegendChip(
                                            color:
                                                SubtitleChunkHighlighter.legendColor(
                                                  SubtitleChunkKind.chunk,
                                                ),
                                            label: '语块',
                                            dark: _dark,
                                          ),
                                          _LegendChip(
                                            color:
                                                SubtitleChunkHighlighter.legendColor(
                                                  SubtitleChunkKind.vocab,
                                                ),
                                            label: '生词',
                                            dark: _dark,
                                          ),
                                        ],
                                        if (patternWordIndexes.isNotEmpty)
                                          _LegendChip(
                                            color: const Color(0xFFFFC800),
                                            label: '句型',
                                            dark: _dark,
                                          ),
                                        Text(
                                          showChinese
                                              ? (_glossLoading
                                                    ? '难词释义加载中…'
                                                    : '词下灰字 = 难词/查词 · 斩掉后不再显示 · 双击语块 · 长按整句')
                                              : '沉浸模式 · 查词仍可显示中文 · 斩掉后隐藏 · 点词查释义',
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: readingMutedColor(_dark),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                if (_pages.length > 1)
                                  _buildPageNavigation(doc),
                                _buildChapterIllustration(illAsync),
                                if (!useInteractive)
                                  Text(
                                    _pageText,
                                    key: _articleTextKey,
                                    style: TextStyle(
                                      color: fg,
                                      fontSize: _fontSize,
                                      height: _lineHeight,
                                      fontFamily: 'Georgia',
                                    ),
                                  )
                                else
                                  Text.rich(
                                    TextSpan(
                                      children: buildReadingTextSpans(
                                        text: _pageText,
                                        textColor: fg,
                                        fontSize: _fontSize,
                                        lineHeight: _lineHeight,
                                        dark: _dark,
                                        patternWordIndexes: patternWordIndexes,
                                        showChinese: showChinese,
                                        showChunks: true,
                                        learnedWords: learned,
                                        hardGlosses: _hardGlosses,
                                        forceGlossWords: ref
                                            .watch(readingVocabListsProvider)
                                            .focus,
                                        chunkHighlighter: chunks,
                                        onWordTap:
                                            (String word, int start, int end) {
                                              final String sentence =
                                                  sentenceBounds(
                                                    _pageText,
                                                    start,
                                                    end,
                                                  ).text;
                                              unawaited(
                                                _showLookupCard(
                                                  doc: doc,
                                                  rawLexeme: word,
                                                  sentence: sentence,
                                                ),
                                              );
                                            },
                                        onWordLongPress:
                                            (String word, int start, int end) {
                                              unawaited(
                                                _onSentenceLongPress(
                                                  doc: doc,
                                                  start:
                                                      _pageBaseOffset + start,
                                                  end: _pageBaseOffset + end,
                                                ),
                                              );
                                            },
                                        onChunkDoubleTap:
                                            (
                                              String phrase,
                                              int start,
                                              int end,
                                            ) {
                                              final String sentence =
                                                  sentenceBounds(
                                                    _pageText,
                                                    start,
                                                    end,
                                                  ).text;
                                              unawaited(
                                                _showLookupCard(
                                                  doc: doc,
                                                  rawLexeme: phrase,
                                                  sentence: sentence,
                                                ),
                                              );
                                            },
                                        onChunkLongPress:
                                            (
                                              String phrase,
                                              int start,
                                              int end,
                                            ) {
                                              unawaited(
                                                _onSentenceLongPress(
                                                  doc: doc,
                                                  start:
                                                      _pageBaseOffset + start,
                                                  end: _pageBaseOffset + end,
                                                ),
                                              );
                                            },
                                        highlightWordIndex: _highlightWordIndex,
                                      ),
                                    ),
                                    key: _articleTextKey,
                                  ),
                                if (_pages.length > 1)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 20),
                                    child: _buildPageNavigation(doc),
                                  ),
                                if (_sliceMode &&
                                    _pageIndex >= _pages.length - 1)
                                  _buildSliceEndCta(),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (_continuousPlaying)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: _ReadingAudioBar(
                            dark: _dark,
                            position: _audioPos,
                            duration: _audioDur,
                            unitIndex: _speakUnitIndex,
                            unitCount: _speakUnitCount,
                            rateLabel: _rateLabel,
                            onStop: () => unawaited(_stopContinuous()),
                            onSeekChanged: (double value) {
                              final Duration dur = _audioDur;
                              if (dur <= Duration.zero) return;
                              setState(() {
                                _audioSeeking = true;
                                _audioPos = Duration(
                                  milliseconds:
                                      (dur.inMilliseconds *
                                              value.clamp(0.0, 1.0))
                                          .round(),
                                );
                              });
                            },
                            onSeekEnd: (double value) {
                              unawaited(_seekReadingAudio(value));
                            },
                            onOpenSpeed: () =>
                                unawaited(_openReadingSpeedSheet()),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String _formatReadingClock(Duration value) {
  final int total = value.inMilliseconds < 0 ? 0 : value.inSeconds;
  final int m = total ~/ 60;
  final int s = total % 60;
  return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
}

class _ReadingAudioBar extends StatelessWidget {
  const _ReadingAudioBar({
    required this.dark,
    required this.position,
    required this.duration,
    required this.unitIndex,
    required this.unitCount,
    required this.rateLabel,
    required this.onStop,
    required this.onSeekChanged,
    required this.onSeekEnd,
    required this.onOpenSpeed,
  });

  final bool dark;
  final Duration position;
  final Duration duration;
  final int unitIndex;
  final int unitCount;
  final String rateLabel;
  final VoidCallback onStop;
  final ValueChanged<double> onSeekChanged;
  final ValueChanged<double> onSeekEnd;
  final VoidCallback onOpenSpeed;

  @override
  Widget build(BuildContext context) {
    final Color surface = readingControlSurfaceColor(dark);
    final Color ink = readingControlInkColor(dark);
    final Color muted = readingMutedColor(dark);
    final double progress = duration.inMilliseconds <= 0
        ? 0
        : (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
    final String unitLabel = unitCount <= 0
        ? '朗读中'
        : '句 ${unitIndex + 1}/$unitCount';

    return Material(
      elevation: 10,
      color: surface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                children: <Widget>[
                  IconButton(
                    tooltip: '停止朗读',
                    onPressed: onStop,
                    icon: Icon(
                      Icons.stop_circle_outlined,
                      color: AppDesignTokens.brandGreenDark,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      unitLabel,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: ink,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: onOpenSpeed,
                    style: TextButton.styleFrom(
                      foregroundColor: AppDesignTokens.brandGreenDark,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      minimumSize: const Size(0, 36),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(
                      '语速 $rateLabel',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
              Row(
                children: <Widget>[
                  Text(
                    _formatReadingClock(position),
                    style: TextStyle(
                      color: muted,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Expanded(
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 2.5,
                        thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius: 6,
                        ),
                        overlayShape: const RoundSliderOverlayShape(
                          overlayRadius: 12,
                        ),
                        activeTrackColor: AppDesignTokens.brandGreenDark,
                        inactiveTrackColor: muted.withValues(alpha: 0.28),
                        thumbColor: AppDesignTokens.brandGreenDark,
                      ),
                      child: Slider(
                        value: progress,
                        onChanged: duration.inMilliseconds <= 0
                            ? null
                            : onSeekChanged,
                        onChangeEnd: duration.inMilliseconds <= 0
                            ? null
                            : onSeekEnd,
                      ),
                    ),
                  ),
                  Text(
                    _formatReadingClock(duration),
                    style: TextStyle(
                      color: muted,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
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
}

class _LegendChip extends StatelessWidget {
  const _LegendChip({
    required this.color,
    required this.label,
    required this.dark,
  });

  final Color color;
  final String label;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: dark ? const Color(0xFFF2F2F7) : const Color(0xFF2A2A32),
        ),
      ),
    );
  }
}
