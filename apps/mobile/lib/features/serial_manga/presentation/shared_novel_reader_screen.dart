import '../../shared/presentation/study_motion.dart';
import '../../shared/presentation/learning_motion.dart';
import 'dart:async';
import '../../ai_tutor/presentation/page_companion.dart';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../home/presentation/learning_dashboard_provider.dart';
import '../../reading/presentation/reading_recent_provider.dart';
import '../../shared/data/word_pronunciation_service.dart';
import '../../shared/presentation/book_page_flip.dart';
import '../../shared/presentation/book_paginator.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../sync/data/acquire_api_client.dart';
import '../../words/presentation/word_book_provider.dart';
import '../domain/novel_reader_prefs.dart';
import '../domain/shared_vocab_novel.dart';
import 'novel_lemma_card_sheet.dart';
import 'shared_novel_chapter_drill_screen.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';

/// Read one shared vocab-novel chapter (book × genre).
/// Layout mirrors bilingual vocab novels: word rail + gloss-chip body.
class SharedNovelReaderScreen extends ConsumerStatefulWidget {
  const SharedNovelReaderScreen({
    super.key,
    required this.bookId,
    required this.genre,
    this.initialChapter = 1,
    this.knownChapterCount,
    this.storyTitle = '',
  });

  final String bookId;
  final String genre;
  final int initialChapter;

  /// Catalog already knows how many chapters exist — avoid blocking on TOC.
  final int? knownChapterCount;
  final String storyTitle;

  @override
  ConsumerState<SharedNovelReaderScreen> createState() =>
      _SharedNovelReaderScreenState();
}

class _SharedNovelReaderScreenState
    extends ConsumerState<SharedNovelReaderScreen> implements CompanionSource {
  @override
  Future<CompanionPassage> prepareCompanion() async {
    final text = _pageIndex < _pages.length ? _pages[_pageIndex] : '';
    final title = _detail?.title.trim().isNotEmpty == true
        ? _detail!.title.trim()
        : '小说';
    return CompanionPassage(
      title,
      text,
      type: 'reading',
      id: _detail?.bookId ?? '',
      page: CompanionPage(
        title: '$title · 第 $_chapterNum 章',
        number: _pageIndex + 1,
        total: _pages.length,
      ),
    );
  }

  SharedNovelDetail? _detail;
  SharedNovelChapterContent? _chapter;
  int _chapterNum = 1;
  bool _loading = true;
  String? _error;
  Timer? _progressPoll;
  Timer? _readingTick;
  double _fontSize = 17;
  String _wordQuery = '';
  final TextEditingController _searchCtrl = TextEditingController();
  final Set<String> _starred = <String>{};
  Set<String> _clozeLemmas = <String>{};
  final Map<String, TextEditingController> _clozeCtrls =
      <String, TextEditingController>{};
  final PageController _pageController = PageController();
  int _pageIndex = 0;

  /// 当前页在正文里的起始字符位置，换字号重新切页时用它找回阅读位置。
  int _anchor = 0;
  String _pagesKey = '';
  List<TextRange> _ranges = const <TextRange>[];
  List<String> _pages = const <String>[];
  final GlobalKey _focusHitKey = GlobalKey();
  String? _focusLemma;
  int? _focusOffset;

  static final RegExp _chipRe = RegExp(
    r"【\s*([A-Za-z][A-Za-z']*)\s+([^】]+?)\s*】",
  );
  static final RegExp _bareRe = RegExp(r"[A-Za-z][A-Za-z']*");

  @override
  void initState() {
    super.initState();
    _chapterNum = widget.initialChapter < 1 ? 1 : widget.initialChapter;
    unawaited(_load());
    const Duration interval = Duration(seconds: 1);
    bool wasReading = false;
    _readingTick = Timer.periodic(interval, (Timer _) {
      if (!mounted) return;
      final bool reading =
          !_loading &&
          _error == null &&
          _pages.isNotEmpty &&
          ModalRoute.of(context)?.isCurrent == true &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
      final bool creditInterval = reading && wasReading;
      wasReading = reading;
      if (!creditInterval) return;
      ref
          .read(learningActivityProvider.notifier)
          .recordReadingDuration(duration: interval);
    });
  }

  @override
  void dispose() {
    _readingTick?.cancel();
    _progressPoll?.cancel();
    _searchCtrl.dispose();
    _pageController.dispose();
    for (final TextEditingController c in _clozeCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _speakLemma(String word) async {
    final String lemma = word.trim();
    if (lemma.isEmpty) return;
    try {
      await ref.read(wordPronunciationServiceProvider).speak(lemma);
    } catch (_) {}
  }

  void _scheduleFocusScroll() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final BuildContext? target = _focusHitKey.currentContext;
      if (target == null) return;
      unawaited(
        Scrollable.ensureVisible(
          target,
          alignment: 0.28,
          duration: const Duration(milliseconds: 380),
          curve: Curves.easeOutCubic,
        ),
      );
    });
  }

  void _armProgressPoll(SharedNovelDetail detail) {
    _progressPoll?.cancel();
    if (!detail.isGenerating) return;
    _progressPoll = Timer.periodic(const Duration(seconds: 10), (_) {
      if (!mounted) return;
      unawaited(_refreshProgress());
    });
  }

  int _maxReadableChapter([SharedNovelDetail? detail]) {
    final SharedNovelDetail? d = detail ?? _detail;
    if (d != null) {
      if (d.chapters.isNotEmpty) return d.chapters.last.chapterNum;
      if (d.chapterCount > 0) return d.chapterCount;
    }
    final int known = widget.knownChapterCount ?? 0;
    if (known > 0) return known;
    return _chapterNum < 1 ? 1 : _chapterNum;
  }

  SharedNovelDetail _placeholderDetail(SharedNovelChapterContent chapter) {
    final int count = _maxReadableChapter();
    return SharedNovelDetail(
      novelId: chapter.novelId,
      bookId: chapter.bookId.isNotEmpty ? chapter.bookId : widget.bookId,
      genre: chapter.genre.isNotEmpty ? chapter.genre : widget.genre,
      status: 'ready',
      ready: true,
      title: chapter.storyTitle.isNotEmpty
          ? chapter.storyTitle
          : (widget.storyTitle.isNotEmpty ? widget.storyTitle : widget.genre),
      chapterCount: count < 1 ? 1 : count,
      plannedChapters: count < 1 ? 1 : count,
      chapters: const <SharedNovelChapterSummary>[],
    );
  }

  Future<void> _refreshProgress() async {
    try {
      final SharedNovelDetail? detail = await ref
          .read(acquireApiClientProvider)
          .fetchSharedNovelDetail(
            bookId: widget.bookId,
            genre: widget.genre,
          );
      if (!mounted || detail == null) return;
      setState(() => _detail = detail);
      if (!detail.isGenerating) {
        _progressPoll?.cancel();
        _progressPoll = null;
      }
    } catch (_) {
      // Keep current chapter readable even if TOC is slow/unavailable.
    }
  }

  Future<void> _loadDetailInBackground() async {
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!mounted) return;
    await _refreshProgress();
    final SharedNovelDetail? detail = _detail;
    if (detail != null) _armProgressPoll(detail);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final AcquireApiClient api = ref.read(acquireApiClientProvider);
    final int hintMax = _maxReadableChapter();
    final int n = _chapterNum.clamp(1, hintMax < 1 ? 1 : hintMax);

    // Open path: single chapter first (one SQLite row). Do not wait on TOC,
    // which used to SELECT every chapter body and time out into a black spinner.
    SharedNovelChapterContent? chapter;
    Object? chapterError;
    try {
      chapter = await api.fetchSharedNovelChapter(
        bookId: widget.bookId,
        genre: widget.genre,
        chapterNum: n,
      );
    } catch (error) {
      chapterError = error;
    }
    if (!mounted) return;

    if (chapter != null) {
      final SharedNovelChapterContent loaded = chapter;
      setState(() {
        _chapter = loaded;
        _chapterNum = n;
        _resetToFirstPage();
        _detail = _detail ?? _placeholderDetail(loaded);
        _loading = false;
        _error = null;
      });
      _recordRecentChapter(loaded, n);
      unawaited(_loadDetailInBackground());
      return;
    }

    SharedNovelDetail? detail;
    try {
      detail = await api.fetchSharedNovelDetail(
        bookId: widget.bookId,
        genre: widget.genre,
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = AcquireApiClient.sharedNovelLoadError(
          chapterError ?? error,
        );
      });
      return;
    }
    if (!mounted) return;

    final int available = detail == null ? 0 : _maxReadableChapter(detail);
    if (detail == null || available < 1) {
      setState(() {
        _loading = false;
        _error = detail?.isGenerating == true
            ? '第一章还在生成，稍等片刻即可开读'
            : AcquireApiClient.sharedNovelLoadError(
                chapterError ?? '章节暂未就绪，请稍后重试',
              );
      });
      if (detail?.isGenerating == true) {
        _armProgressPoll(detail!);
      }
      return;
    }

    final int retryN = _chapterNum.clamp(1, available);
    try {
      chapter = await api.fetchSharedNovelChapter(
        bookId: widget.bookId,
        genre: widget.genre,
        chapterNum: retryN,
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _detail = detail;
        _error = AcquireApiClient.sharedNovelLoadError(error);
      });
      _armProgressPoll(detail);
      return;
    }
    if (!mounted) return;
    if (chapter == null) {
      setState(() {
        _loading = false;
        _error = detail?.isGenerating == true
            ? '章节还在生成，请稍后再试'
            : '章节内容为空，请稍后重试';
        _detail = detail;
      });
      _armProgressPoll(detail);
      return;
    }
    setState(() {
      _detail = detail;
      _chapter = chapter;
      _chapterNum = retryN;
      _loading = false;
    });
    _recordRecentChapter(chapter, retryN);
    _armProgressPoll(detail);
  }

  void _recordRecentChapter(SharedNovelChapterContent chapter, int number) {
    final String title = chapter.storyTitle.isNotEmpty
        ? chapter.storyTitle
        : (_detail?.title ?? widget.storyTitle);
    unawaited(
      ref.read(readingRecentProvider.notifier).record(
        ReadingRecentItem(
          kind: ReadingRecentKind.comic,
          bookId: widget.bookId,
          title: title.trim().isEmpty ? '漫画' : title,
          openedAtMs: DateTime.now().millisecondsSinceEpoch,
          genre: widget.genre,
          chapter: number,
        ),
      ),
    );
  }

  Future<void> _goChapter(int n) async {
    final SharedNovelDetail? detail = _detail;
    if (_loading || (detail == null && _chapter == null)) return;
    final int next = n.clamp(1, _maxReadableChapter(detail));
    if (next == _chapterNum) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final chapter = await ref
          .read(acquireApiClientProvider)
          .fetchSharedNovelChapter(
            bookId: widget.bookId,
            genre: widget.genre,
            chapterNum: next,
          );
      if (!mounted) return;
      if (chapter == null) {
        _error = detail?.isGenerating == true ? '章节还在生成，请稍后再试' : '章节内容为空，请稍后重试';
      } else {
        setState(() {
          _chapter = chapter;
          _chapterNum = next;
          _wordQuery = '';
          _searchCtrl.clear();
          _focusLemma = null;
          _focusOffset = null;
          _resetToFirstPage();
        });
        _recordRecentChapter(chapter, next);
      }
    } catch (error) {
      if (mounted) _error = AcquireApiClient.sharedNovelLoadError(error);
    } finally {
      if (mounted) {
        setState(() => _loading = false);
        if (_error != null) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(_error!)));
        }
      }
    }
  }

  Future<void> _onTapWord(String word) async {
    final String lemma = word.trim().toLowerCase();
    if (lemma.isEmpty) return;
    if (!mounted) return;
    final SharedNovelLemmaOccurrence? jump = await showNovelLemmaCardSheet(
      context: context,
      ref: ref,
      bookId: widget.bookId,
      genre: widget.genre,
      lemma: lemma,
      storyTitle: _detail?.title ?? '',
      fallbackMeaning: _chapter?.meaningFor(lemma) ?? '',
      initiallyStarred: _starred.contains(lemma),
      onStarChanged: (String key, bool starred) {
        setState(() {
          if (starred) {
            _starred.add(key);
          } else {
            _starred.remove(key);
          }
        });
      },
    );
    if (!mounted || jump == null) return;
    await _jumpToOccurrence(jump, lemma: lemma);
  }

  Future<void> _jumpToOccurrence(
    SharedNovelLemmaOccurrence hit, {
    required String lemma,
  }) async {
    if (_chapterNum != hit.chapterNum) {
      await _goChapter(hit.chapterNum);
      if (!mounted || _chapter == null || _chapterNum != hit.chapterNum) return;
    }
    setState(() {
      _focusLemma = lemma.toLowerCase();
      _focusOffset = hit.offset;
    });
    _scheduleFocusScroll();
    // Clear flash highlight after a short review window.
    Future<void>.delayed(const Duration(seconds: 4), () {
      if (!mounted) return;
      if (_focusLemma == lemma.toLowerCase() && _focusOffset == hit.offset) {
        setState(() {
          _focusLemma = null;
          _focusOffset = null;
        });
      }
    });
  }

  void _toggleStar(String lemma, BuildContext source) {
    final String key = lemma.trim().toLowerCase();
    if (key.isEmpty) return;
    if (_starred.contains(key)) {
      setState(() => _starred.remove(key));
      return;
    }
    // Persist into 情景记忆 / favorites as soon as user stars.
    final SharedNovelChapterContent? chapter = _chapter;
    final String meaning = chapter?.meaningFor(key) ?? '';
    final saved = ref
        .read(wordBookProvider.notifier)
        .addFavoriteWord(
          rawWord: key,
          episodeId: 'novel:${widget.bookId}:${widget.genre}',
          course: _detail?.title.isNotEmpty == true
              ? _detail!.title
              : '漫剧 · ${widget.genre}',
          episode: '第$_chapterNum章',
          time: '',
          lineKey: 'novel:${widget.bookId}:${widget.genre}:$key',
          sentence: key,
          chinese: meaning,
          generatedDefinition: meaning.isEmpty ? null : meaning,
        );
    if (saved) {
      setState(() => _starred.add(key));
      showFavoriteFlight(source, key);
    }
  }

  Future<void> _finishChapter() async {
    final SharedNovelChapterContent? chapter = _chapter;
    if (chapter == null) return;
    final Set<String>? drilled = await Navigator.of(context).push<Set<String>>(
      MaterialPageRoute<Set<String>>(
        builder: (_) => SharedNovelChapterDrillScreen(
          bookId: widget.bookId,
          genre: widget.genre,
          chapterNum: _chapterNum,
          storyTitle: _detail?.title ?? '',
          vocab: chapter.vocabList,
          starredLemmas: <String>{..._starred},
        ),
      ),
    );
    if (!mounted || drilled == null || drilled.isEmpty) return;
    for (final TextEditingController c in _clozeCtrls.values) {
      c.dispose();
    }
    setState(() {
      _clozeCtrls.clear();
      _clozeLemmas = drilled.map((String e) => e.toLowerCase()).toSet();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已进入挖空：请填回刚才复习/收藏的单词')),
    );
  }

  List<SharedNovelVocabItem> get _filteredVocab {
    final SharedNovelChapterContent? chapter = _chapter;
    if (chapter == null) return const <SharedNovelVocabItem>[];
    final String q = _wordQuery.trim().toLowerCase();
    if (q.isEmpty) return chapter.vocabList;
    return chapter.vocabList
        .where(
          (SharedNovelVocabItem v) =>
              v.word.contains(q) || v.meaning.contains(q),
        )
        .toList(growable: false);
  }

  /// 换章时回到第一页；控制器还没挂上时只改索引。
  void _resetToFirstPage() {
    _pageIndex = 0;
    _anchor = 0;
    _pagesKey = '';
    if (_pageController.hasClients) _pageController.jumpToPage(0);
  }

  /// 正文去掉 【word 释义】 内联注记后的纯文本，切页和排版都用这一份。
  String _plainBody(SharedNovelChapterContent chapter) =>
      chapter.content.replaceAllMapped(_chipRe, (Match m) => m.group(1) ?? '');

  /// 按实际渲染高度重新切页；字号、宽度、高度不变就直接复用。
  void _syncPages(
    SharedNovelChapterContent chapter,
    double width,
    double height,
  ) {
    final String plain = _plainBody(chapter);
    final String key =
        '${chapter.chapterNum}|$_fontSize|${width.round()}x${height.round()}|${plain.length}';
    if (key == _pagesKey) return;
    final List<TextRange> ranges = BookPaginator.ranges(
      text: plain,
      style: TextStyle(fontSize: _fontSize, height: 1.7),
      maxWidth: width,
      maxHeight: height,
    );
    _pagesKey = key;
    _ranges = ranges;
    _pages = <String>[
      for (final TextRange r in ranges) plain.substring(r.start, r.end),
    ];
    _pageIndex = BookPaginator.pageIndexForOffset(ranges, _anchor);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_pageController.hasClients) return;
      _pageController.jumpToPage(_pageIndex);
    });
  }

  List<InlineSpan> _buildSpans(
    SharedNovelChapterContent chapter, {
    String? overrideText,
  }) {
    final Color ink = AppDesignTokens.textPrimary;
    final Color chipBg = AppDesignTokens.isDark
        ? const Color(0xFF3A3228)
        : const Color(0xFFF3E4C8);
    final Color glossColor = AppDesignTokens.isDark
        ? const Color(0xFFE0B46A)
        : const Color(0xFF8A5A1C);
    final Color accent = AppDesignTokens.navAccent;
    final bool showGloss = ref.watch(novelReaderPrefsProvider).glossMode ==
        NovelInlineGlossMode.englishWithGloss;
    final TextStyle bodyStyle = TextStyle(
      color: ink,
      fontSize: _fontSize,
      height: 1.7,
    );
    final TextStyle enStyle = TextStyle(
      color: accent,
      fontSize: _fontSize,
      height: 1.7,
      fontWeight: FontWeight.w900,
      backgroundColor: chipBg,
    );
    final TextStyle zhStyle = TextStyle(
      color: glossColor,
      fontSize: _fontSize * 0.86,
      height: 1.7,
      fontWeight: FontWeight.w700,
      backgroundColor: chipBg,
    );

    // Canonical store format is bare English; strip legacy chips if present.
    // Keep offsets aligned with API lemma scan (same strip).
    String text = overrideText ?? chapter.content;
    text = text.replaceAllMapped(_chipRe, (Match m) => m.group(1) ?? '');
    final Set<String> lemmas = chapter.highlightLemmas;
    final List<InlineSpan> spans = <InlineSpan>[];
    int cursor = 0;
    int clozeOcc = 0;
    final bool focusActive =
        _focusLemma != null && _focusOffset != null;
    for (final RegExpMatch m in _bareRe.allMatches(text)) {
      if (m.start > cursor) {
        spans.add(
          TextSpan(text: text.substring(cursor, m.start), style: bodyStyle),
        );
      }
      final String word = m.group(0)!;
      final String key = word.toLowerCase();
      final bool isFocusHit = focusActive &&
          key == _focusLemma &&
          m.start == _focusOffset;
      if (lemmas.contains(key)) {
        if (_clozeLemmas.contains(key)) {
          final String ctrlKey = '$key#${clozeOcc++}';
          final TextEditingController ctrl = _clozeCtrls.putIfAbsent(
            ctrlKey,
            () => TextEditingController(),
          );
          spans.add(
            WidgetSpan(
              alignment: PlaceholderAlignment.baseline,
              baseline: TextBaseline.alphabetic,
              child: SizedBox(
                key: isFocusHit ? _focusHitKey : null,
                width: 92,
                child: TextField(
                  controller: ctrl,
                  style: TextStyle(
                    color: accent,
                    fontWeight: FontWeight.w800,
                    fontSize: _fontSize * 0.92,
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: '____',
                    hintStyle: TextStyle(color: glossColor),
                    contentPadding: const EdgeInsets.symmetric(vertical: 2),
                    enabledBorder: UnderlineInputBorder(
                      borderSide: BorderSide(color: accent),
                    ),
                    focusedBorder: UnderlineInputBorder(
                      borderSide: BorderSide(color: accent, width: 2),
                    ),
                  ),
                ),
              ),
            ),
          );
        } else if (isFocusHit) {
          spans.add(
            WidgetSpan(
              alignment: PlaceholderAlignment.baseline,
              baseline: TextBaseline.alphabetic,
              child: Container(
                key: _focusHitKey,
                padding: const EdgeInsets.symmetric(horizontal: 2),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.28),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: accent, width: 1.4),
                ),
                child: GestureDetector(
                  onTap: () => unawaited(_onTapWord(word)),
                  child: Text(word, style: enStyle.copyWith(height: 1.2)),
                ),
              ),
            ),
          );
          if (showGloss) {
            final String meaning = chapter.meaningFor(key);
            if (meaning.isNotEmpty) {
              spans.add(TextSpan(text: ' $meaning', style: zhStyle));
            }
          }
        } else {
          spans.add(
            TextSpan(
              text: word,
              style: enStyle,
              recognizer: TapGestureRecognizer()
                ..onTap = () => unawaited(_onTapWord(word)),
            ),
          );
          if (showGloss) {
            final String meaning = chapter.meaningFor(key);
            if (meaning.isNotEmpty) {
              spans.add(TextSpan(text: ' $meaning', style: zhStyle));
            }
          }
        }
      } else {
        spans.add(TextSpan(text: word, style: bodyStyle));
      }
      cursor = m.end;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor), style: bodyStyle));
    }
    return spans;
  }

  Widget _wordRail(Color ink, Color muted, Color accent, Color card, Color border) {
    final List<SharedNovelVocabItem> words = _filteredVocab;
    final SharedNovelChapterContent? chapter = _chapter;
    return Container(
      width: 300,
      decoration: BoxDecoration(
        color: card,
        border: Border(right: BorderSide(color: border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
            child: Text(
              '本章单词 共 ${chapter?.vocabList.length ?? 0} 词',
              style: TextStyle(
                color: ink,
                fontWeight: FontWeight.w900,
                fontSize: 15,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            child: TextField(
              controller: _searchCtrl,
              onChanged: (String v) => setState(() => _wordQuery = v),
              style: TextStyle(color: ink, fontSize: 13),
              decoration: InputDecoration(
                hintText: '搜索英文或中文',
                hintStyle: TextStyle(color: muted, fontSize: 13),
                isDense: true,
                filled: true,
                fillColor: AppDesignTokens.softWhite,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: border),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: border),
                ),
                prefixIcon: Icon(Icons.search_rounded, color: muted, size: 18),
              ),
            ),
          ),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 16),
              itemCount: words.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (BuildContext context, int i) {
                final SharedNovelVocabItem v = words[i];
                final bool starred = _starred.contains(
                  v.word.trim().toLowerCase(),
                );
                return Material(
                  color: AppDesignTokens.softWhite,
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => unawaited(_onTapWord(v.word)),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              Expanded(
                                child: Text(
                                  v.word,
                                  style: TextStyle(
                                    color: ink,
                                    fontWeight: FontWeight.w900,
                                    fontSize: 16,
                                  ),
                                ),
                              ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                  minWidth: 28,
                                  minHeight: 28,
                                ),
                                tooltip: '朗读',
                                onPressed: () => unawaited(_speakLemma(v.word)),
                                icon: Icon(
                                  Icons.volume_up_rounded,
                                  size: 18,
                                  color: accent,
                                ),
                              ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                  minWidth: 28,
                                  minHeight: 28,
                                ),
                                tooltip: starred ? '已收藏' : '收藏并进入复习',
                                onPressed: () => _toggleStar(v.word, context),
                                icon: Icon(
                                  starred
                                      ? Icons.star_rounded
                                      : Icons.star_border_rounded,
                                  size: 18,
                                  color: starred ? accent : muted,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            [
                              if (v.pos.isNotEmpty) v.pos,
                              if (v.meaning.isNotEmpty) v.meaning,
                            ].join(' · '),
                            style: TextStyle(
                              color: muted,
                              fontSize: 12,
                              height: 1.35,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _readingPane(Color ink, Color muted, Color accent, Color card) {
    final SharedNovelChapterContent? chapter = _chapter;
    final SharedNovelDetail? detail = _detail;
    return Column(
      children: <Widget>[
        Container(
          width: double.infinity,
          margin: const EdgeInsets.fromLTRB(12, 10, 12, 0),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(
            color: AppDesignTokens.isDark
                ? const Color(0xFF2A2430)
                : const Color(0xFF2C3340),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              LessonSwap(
                child: Text(
                  '第$_chapterNum章 · ${chapter?.chapterTitle ?? ''}',
                  key: ValueKey(_chapterNum),
                  style: const TextStyle(
                    color: Color(0xFFF5F5F5),
                    fontWeight: FontWeight.w900,
                    fontSize: 16,
                  ),
                ),
              ),
              if ((chapter?.highlight ?? '').isNotEmpty) ...<Widget>[
                const SizedBox(height: 4),
                Text(
                  chapter!.highlight,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.78),
                    fontSize: 12,
                    height: 1.35,
                  ),
                ),
              ],
              const SizedBox(height: 6),
              Text(
                '本章核心词汇 ${chapter?.vocabList.length ?? 0} 词'
                '${detail?.isGenerating == true ? ' · 后台续写中' : ''}',
                style: TextStyle(
                  color: accent.withValues(alpha: 0.95),
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Row(
            children: <Widget>[
              IconButton(
                tooltip: '缩小字号',
                onPressed: () => setState(
                  () => _fontSize = (_fontSize - 1).clamp(14, 24),
                ),
                icon: Icon(Icons.text_decrease_rounded, color: muted),
              ),
              Text(
                '${_fontSize.round()}',
                style: TextStyle(color: muted, fontWeight: FontWeight.w700),
              ),
              IconButton(
                tooltip: '放大字号',
                onPressed: () => setState(
                  () => _fontSize = (_fontSize + 1).clamp(14, 24),
                ),
                icon: Icon(Icons.text_increase_rounded, color: muted),
              ),
              const Spacer(),
              TextButton(
                onPressed: () {
                  showModalBottomSheet<void>(
                    context: context,
                    backgroundColor: AppDesignTokens.appWhite,
                    builder: (BuildContext context) {
                      return SafeArea(
                        child: SizedBox(
                          height: MediaQuery.of(context).size.height * 0.7,
                          child: _wordRail(
                            ink,
                            muted,
                            accent,
                            AppDesignTokens.appWhite,
                            AppDesignTokens.borderGray,
                          ),
                        ),
                      );
                    },
                  );
                },
                child: Text(
                  '本章词表',
                  style: TextStyle(
                    color: accent,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 2,
          child: _loading && chapter != null
              ? const LinearProgressIndicator()
              : null,
        ),
        Expanded(
          child: chapter == null
              ? const SizedBox.shrink()
              : LayoutBuilder(
                  builder: (BuildContext context, BoxConstraints box) {
                    _syncPages(chapter, box.maxWidth - 32, box.maxHeight - 40);
                    final List<String> pages = _pages;
                    return NovelShot(
                      chapter: _chapterNum,
                      child: PageView.builder(
                        controller: _pageController,
                        // Keep one neighbor laid out in ordinary reading mode.
                        // Editors and focused search results stay single-page.
                        allowImplicitScrolling:
                            _clozeLemmas.isEmpty && _focusLemma == null,
                        itemCount: pages.length,
                        onPageChanged: (int i) {
                          if (!mounted || i == _pageIndex || i >= _ranges.length) {
                            return;
                          }
                          // PageView renders its own index. The companion reads
                          // these fields on demand, without rebuilding all spans.
                          _pageIndex = i;
                          _anchor = _ranges[i].start;
                        },
                        itemBuilder: (BuildContext context, int i) {
                          final bool last = i == pages.length - 1;
                          return NovelPage(
                            controller: _pageController,
                            index: i,
                            child: ListView(
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                              children: <Widget>[
                                Text.rich(
                                  TextSpan(
                                    children: _buildSpans(
                                      chapter,
                                      overrideText: pages[i],
                                    ),
                                  ),
                                ),
                                if (last &&
                                    chapter.cliffhanger.isNotEmpty) ...<Widget>[
                                  const SizedBox(height: 18),
                                  Text(
                                    '本章悬念：${chapter.cliffhanger}',
                                    style: TextStyle(
                                      color: muted,
                                      fontSize: 14,
                                      height: 1.45,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                                if (pages.length > 1)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 10),
                                    child: BookPageHint(
                                      index: i,
                                      total: pages.length,
                                      color: muted,
                                      onPrev: i == 0
                                          ? null
                                          : () =>
                                                MediaQuery.disableAnimationsOf(
                                                  context,
                                                )
                                                ? _pageController.jumpToPage(
                                                    i - 1,
                                                  )
                                                : _pageController.previousPage(
                                                    duration:
                                                        BookFlip.turnDuration,
                                                    curve: Curves.easeOutCubic,
                                                  ),
                                      onNext: last
                                          ? null
                                          : () =>
                                                MediaQuery.disableAnimationsOf(
                                                  context,
                                                )
                                                ? _pageController.jumpToPage(
                                                    i + 1,
                                                  )
                                                : _pageController.nextPage(
                                                    duration:
                                                        BookFlip.turnDuration,
                                                    curve: Curves.easeOutCubic,
                                                  ),
                                    ),
                                  ),
                                if (!last) const SizedBox(height: 8),
                                if (last) ...<Widget>[
                                  const SizedBox(height: 20),
                                  Row(
                                    children: <Widget>[
                                      Expanded(
                                        child: OutlinedButton(
                                          onPressed:
                                              _chapterNum <= 1 || _loading
                                              ? null
                                              : () => unawaited(
                                                  _goChapter(_chapterNum - 1),
                                                ),
                                          child: const Text('上一章'),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: FilledButton(
                                          onPressed: () {
                                            if (_loading) return;
                                            final int maxN =
                                                _maxReadableChapter(detail);
                                            if (_chapterNum < maxN) {
                                              unawaited(
                                                _goChapter(_chapterNum + 1),
                                              );
                                              return;
                                            }
                                            if (detail?.isGenerating == true) {
                                              ScaffoldMessenger.of(
                                                context,
                                              ).showSnackBar(
                                                const SnackBar(
                                                  content: Text('下一章还在生成，稍后再翻'),
                                                ),
                                              );
                                              unawaited(_refreshProgress());
                                            }
                                          },
                                          style: FilledButton.styleFrom(
                                            backgroundColor: accent,
                                          ),
                                          child: Text(
                                            detail != null &&
                                                    _chapterNum >=
                                                        _maxReadableChapter(
                                                          detail,
                                                        ) &&
                                                    detail.isGenerating
                                                ? '生成中…'
                                                : '下一章',
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          );
                        },
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final Color bg = AppDesignTokens.softWhite;
    final Color ink = AppDesignTokens.textPrimary;
    final Color muted = AppDesignTokens.textSecondary;
    final Color accent = AppDesignTokens.navAccent;
    final Color card = AppDesignTokens.appWhite;
    final Color border = AppDesignTokens.borderGray;
    final SharedNovelChapterContent? chapter = _chapter;
    final SharedNovelDetail? detail = _detail;

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        leading: secondaryBackLeading(context),
        backgroundColor: bg,
        foregroundColor: ink,
        title: Text(
          detail?.title.isNotEmpty == true
              ? detail!.title
              : '${widget.genre} · 漫剧',
          style: TextStyle(color: ink, fontWeight: FontWeight.w800),
        ),
        actions: <Widget>[
          PopupMenuButton<NovelInlineGlossMode>(
            tooltip: '生词显示',
            initialValue: ref.watch(novelReaderPrefsProvider).glossMode,
            onSelected: (NovelInlineGlossMode mode) {
              unawaited(
                ref.read(novelReaderPrefsProvider.notifier).setGlossMode(mode),
              );
            },
            itemBuilder: (BuildContext context) => <PopupMenuEntry<NovelInlineGlossMode>>[
              for (final NovelInlineGlossMode mode in NovelInlineGlossMode.values)
                PopupMenuItem<NovelInlineGlossMode>(
                  value: mode,
                  child: Text(mode.label),
                ),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Icon(Icons.translate_rounded, color: ink),
            ),
          ),
          if (chapter != null && _clozeLemmas.isEmpty)
            TextButton(
              onPressed: () => unawaited(_finishChapter()),
              child: Text('学完本章', style: TextStyle(color: accent)),
            ),
          if (_clozeLemmas.isNotEmpty)
            TextButton(
              onPressed: () {
                setState(() {
                  for (final TextEditingController c in _clozeCtrls.values) {
                    c.dispose();
                  }
                  _clozeCtrls.clear();
                  _clozeLemmas = <String>{};
                });
              },
              child: Text('完成挖空', style: TextStyle(color: accent)),
            ),
        ],
      ),
      body: _loading && chapter == null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  const CircularProgressIndicator(
                    color: AppDesignTokens.brandGreen,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    '正在打开漫剧章节…',
                    style: TextStyle(color: muted),
                  ),
                ],
              ),
            )
          : _error != null && chapter == null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: muted, height: 1.4),
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () => unawaited(_load()),
                      style: FilledButton.styleFrom(
                        backgroundColor: accent,
                        foregroundColor: AppDesignTokens.onAccent,
                      ),
                      child: const Text('重试'),
                    ),
                  ],
                ),
              ),
            )
          : LayoutBuilder(
              builder: (BuildContext context, BoxConstraints c) {
                final bool wide = c.maxWidth >= 860;
                if (!wide) {
                  return _readingPane(ink, muted, accent, card);
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _wordRail(ink, muted, accent, card, border),
                    Expanded(
                      child: _readingPane(ink, muted, accent, card),
                    ),
                  ],
                );
              },
            ),
    );
  }
}
