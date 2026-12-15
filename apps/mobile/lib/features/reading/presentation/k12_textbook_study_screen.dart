import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../player/domain/pronunciation_assessment.dart';
import '../../player/presentation/widgets/pronunciation_assessment_dialog.dart';
import '../../sync/data/acquire_api_client.dart';
import '../../words/presentation/word_book_provider.dart';
import '../data/k12_textbook_audio_cache.dart';
import '../domain/caption_lines.dart';
import '../domain/k12_pdf_audio_sync.dart';
import '../domain/k12_textbook_media.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';

class K12TextbookStudyScreen extends ConsumerStatefulWidget {
  const K12TextbookStudyScreen({
    required this.mediaBookId,
    this.catalogTitle = '',
    super.key,
  });

  final String mediaBookId;
  final String catalogTitle;

  @override
  ConsumerState<K12TextbookStudyScreen> createState() =>
      _K12TextbookStudyScreenState();
}

class _K12TextbookStudyScreenState
    extends ConsumerState<K12TextbookStudyScreen> {
  K12TextbookMedia? _book;
  String? _error;
  bool _loading = true;
  bool _caching = false;
  bool _aligning = false;
  bool _followPages = true;
  int? _playingSeq;
  bool _playing = false;
  int _pageNumber = 1;
  K12PdfAudioSyncMap _sync = const K12PdfAudioSyncMap(
    pageToSeq: <int, int>{},
    seqToStartPage: <int, int>{},
  );
  late final Player _player;
  late final PdfViewerController _pdfController;
  StreamSubscription<bool>? _completedSub;

  /// 打开后的 PDF 文档，用来按页抽取文字做字幕与跟读参考。
  PdfDocument? _doc;
  final Map<int, String> _pageTextCache = <int, String>{};
  List<CaptionLine> _lines = const <CaptionLine>[];
  int _activeLine = 0;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  double _rate = 1.0;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration>? _durationSub;

  @override
  void initState() {
    super.initState();
    _player = Player();
    _pdfController = PdfViewerController();
    _player.stream.playing.listen((bool value) {
      if (!mounted) return;
      setState(() => _playing = value);
    });
    _completedSub = _player.stream.completed.listen((bool done) {
      if (!done || !mounted) return;
      unawaited(_onTrackCompleted());
    });
    _positionSub = _player.stream.position.listen((Duration value) {
      if (!mounted) return;
      setState(() {
        _position = value;
        _activeLine = _lineForPosition();
      });
    });
    _durationSub = _player.stream.duration.listen((Duration value) {
      if (!mounted) return;
      setState(() => _duration = value);
    });
    unawaited(_load());
  }

  @override
  void dispose() {
    unawaited(_completedSub?.cancel() ?? Future<void>.value());
    unawaited(_positionSub?.cancel() ?? Future<void>.value());
    unawaited(_durationSub?.cancel() ?? Future<void>.value());
    unawaited(_player.dispose());
    super.dispose();
  }

  /// 整段音频没有句级时间戳，只能按句长比例估当前句。
  int _lineForPosition() {
    if (_lines.isEmpty) return 0;
    final int total = _duration.inMilliseconds;
    if (total <= 0) return _activeLine.clamp(0, _lines.length - 1);
    return captionLineForRatio(_lines, _position.inMilliseconds / total);
  }

  /// 抽当前页文字并按句切分。已抽过的页直接命中缓存。
  Future<void> _loadPageLines(int page) async {
    final PdfDocument? doc = _doc;
    if (doc == null || page < 1 || page > doc.pages.length) return;
    String? text = _pageTextCache[page];
    if (text == null) {
      try {
        final PdfPageRawText? raw = await doc.pages[page - 1].loadText();
        text = raw?.fullText ?? '';
      } catch (_) {
        text = '';
      }
      _pageTextCache[page] = text;
    }
    if (!mounted || _pageNumber != page) return;
    setState(() {
      _lines = splitCaptionLines(text!);
      _activeLine = _lineForPosition();
    });
  }

  Future<void> _seekLine(int delta) async {
    if (_lines.isEmpty) return;
    final int next = (_activeLine + delta).clamp(0, _lines.length - 1);
    if (next == _activeLine) return;
    final Duration target = _seekTargetForLine(next);
    setState(() => _activeLine = next);
    await _player.seek(target);
  }

  Duration _seekTargetForLine(int index) {
    final int total = _duration.inMilliseconds;
    if (total <= 0 || _lines.isEmpty) return _position;
    final int words = _lines.last.endWord;
    if (words <= 0) return Duration.zero;
    final int offset = _lines[index].startWord;
    final int ms = (total * offset / words).round().clamp(0, total);
    return Duration(milliseconds: ms);
  }

  String get _activeLineText => _lines.isEmpty
      ? ''
      : _lines[_activeLine.clamp(0, _lines.length - 1)].text;

  bool _isLineFavorited(String english) {
    if (english.trim().isEmpty) return false;
    return ref
        .read(wordBookProvider.notifier)
        .containsFavoriteSentence(
          english: english,
          lineKey: 'k12:${widget.mediaBookId}:p$_pageNumber:l$_activeLine',
          episodeId: 'k12:${widget.mediaBookId}',
        );
  }

  Future<void> _collectLine() async {
    final String english = _activeLineText.trim();
    final K12TextbookMedia? book = _book;
    if (english.isEmpty || book == null) return;
    if (_isLineFavorited(english)) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('本句已在词书')));
      return;
    }
    final bool ok = ref
        .read(wordBookProvider.notifier)
        .addFavoriteWord(
          rawWord: english,
          episodeId: 'k12:${widget.mediaBookId}',
          course:
              '教材 · ${book.displayTitle.isNotEmpty ? book.displayTitle : widget.catalogTitle}',
          episode: '第 $_pageNumber 页',
          time: 'p$_pageNumber',
          lineKey: 'k12:${widget.mediaBookId}:p$_pageNumber:l$_activeLine',
          sentence: english,
          chinese: '',
          cardKind: VocabCardKind.pattern,
        );
    if (!ok) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('无法收藏本句')));
      return;
    }
    ref.read(wordBookProvider.notifier).enrollForReview(english);
    setState(() {});
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('已收藏本句并进入复习')));
  }

  Future<void> _shadowLine() async {
    final String text = _activeLineText.trim();
    if (text.isEmpty) return;
    final bool wasPlaying = _playing;
    if (wasPlaying) await _player.pause();
    if (!mounted) return;
    await showPronunciationAssessmentDialog(
      context,
      target: PronunciationAssessmentTarget.wordOnly(text),
      readingPractice: true,
      episodeId: 'k12:${widget.mediaBookId}',
    );
  }

  Future<void> _cycleRate() async {
    final List<double> steps = <double>[1.0, 1.25, 1.5, 0.75];
    final int index = steps.indexOf(_rate);
    final double next = steps[(index + 1) % steps.length];
    await _player.setRate(next);
    if (mounted) setState(() => _rate = next);
  }

  /// PDF 缩放三连：− / 百分比 / ＋，浮在页面右上角。
  Widget _zoomPad() {
    return ValueListenableBuilder<Matrix4>(
      valueListenable: _pdfController,
      builder: (BuildContext context, Matrix4 _, Widget? __) {
        final int percent = (_pdfController.currentZoom * 100).round();
        return Material(
          color: AppDesignTokens.appWhite,
          elevation: 2,
          borderRadius: BorderRadius.circular(22),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                _zoomButton(
                  icon: Icons.remove_rounded,
                  onTap: () => unawaited(_pdfController.zoomDown()),
                ),
                SizedBox(
                  width: 46,
                  child: Text(
                    '$percent%',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppDesignTokens.textPrimary,
                    ),
                  ),
                ),
                _zoomButton(
                  icon: Icons.add_rounded,
                  onTap: () => unawaited(_pdfController.zoomUp()),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _zoomButton({required IconData icon, required VoidCallback onTap}) {
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(7),
        child: Icon(icon, size: 18, color: AppDesignTokens.textPrimary),
      ),
    );
  }

  String _fmt(Duration value) {
    final int totalSeconds = value.inSeconds;
    final String m = (totalSeconds ~/ 60).toString().padLeft(2, '0');
    final String s = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  /// 视频播放器式的底部条：当前句 + 进度 + 上一句/下一句 + 收藏 + 跟读 + 倍速。
  Widget _playerBar(K12TextbookMedia book) {
    final K12TextbookLesson? current = _playingSeq == null
        ? null
        : _lessonBySeq(_playingSeq!);
    final int totalMs = _duration.inMilliseconds;
    final int posMs = _position.inMilliseconds.clamp(
      0,
      totalMs > 0 ? totalMs : 0,
    );
    final String line = _activeLineText;
    final bool favorited = _isLineFavorited(line);

    return Material(
      color: AppDesignTokens.appWhite,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _lines.isEmpty ? null : _openLinesSheet,
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        line.isEmpty ? '本页暂无可读文本' : line,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.35,
                          fontWeight: line.isEmpty
                              ? FontWeight.w400
                              : FontWeight.w600,
                          color: line.isEmpty
                              ? AppDesignTokens.textSecondary
                              : AppDesignTokens.textPrimary,
                        ),
                      ),
                    ),
                    if (_lines.isNotEmpty) ...<Widget>[
                      const SizedBox(width: 8),
                      Text(
                        '${_activeLine + 1}/${_lines.length}',
                        style: TextStyle(
                          fontSize: 11,
                          color: AppDesignTokens.textSecondary,
                        ),
                      ),
                      Icon(
                        Icons.unfold_more_rounded,
                        size: 16,
                        color: AppDesignTokens.textSecondary,
                      ),
                    ],
                  ],
                ),
              ),
              Row(
                children: <Widget>[
                  Text(
                    _fmt(_position),
                    style: TextStyle(
                      fontSize: 11,
                      color: AppDesignTokens.textSecondary,
                    ),
                  ),
                  Expanded(
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 2,
                        thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius: 6,
                        ),
                        overlayShape: const RoundSliderOverlayShape(
                          overlayRadius: 12,
                        ),
                      ),
                      child: Slider(
                        value: posMs.toDouble(),
                        max: totalMs > 0 ? totalMs.toDouble() : 1,
                        onChanged: totalMs > 0
                            ? (double value) => unawaited(
                                _player.seek(
                                  Duration(milliseconds: value.round()),
                                ),
                              )
                            : null,
                      ),
                    ),
                  ),
                  Text(
                    _fmt(_duration),
                    style: TextStyle(
                      fontSize: 11,
                      color: AppDesignTokens.textSecondary,
                    ),
                  ),
                ],
              ),
              Row(
                children: <Widget>[
                  _barIcon(
                    icon: Icons.skip_previous_rounded,
                    tooltip: '上一句',
                    onTap: _lines.isEmpty
                        ? null
                        : () => unawaited(_seekLine(-1)),
                  ),
                  _barIcon(
                    icon: _caching
                        ? Icons.hourglass_top_rounded
                        : _playing
                        ? Icons.pause_circle_filled_rounded
                        : Icons.play_circle_fill_rounded,
                    tooltip: _playing ? '暂停' : '播放',
                    size: 32,
                    color: AppDesignTokens.brandGreen,
                    onTap: current == null
                        ? null
                        : () => unawaited(_toggle(current)),
                  ),
                  _barIcon(
                    icon: Icons.skip_next_rounded,
                    tooltip: '下一句',
                    onTap: _lines.isEmpty
                        ? null
                        : () => unawaited(_seekLine(1)),
                  ),
                  const Spacer(),
                  _barIcon(
                    icon: favorited
                        ? Icons.bookmark_rounded
                        : Icons.bookmark_border_rounded,
                    tooltip: '收藏本句',
                    color: favorited
                        ? AppDesignTokens.brandGreen
                        : AppDesignTokens.textPrimary,
                    onTap: line.isEmpty
                        ? null
                        : () => unawaited(_collectLine()),
                  ),
                  _barIcon(
                    icon: Icons.record_voice_over_outlined,
                    tooltip: '跟读本句',
                    onTap: line.isEmpty ? null : () => unawaited(_shadowLine()),
                  ),
                  TextButton(
                    onPressed: () => unawaited(_cycleRate()),
                    child: Text(
                      _rate == 1.0
                          ? '1.0×'
                          : '${_rate.toStringAsFixed(2).replaceAll(RegExp(r'0$'), '')}×',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppDesignTokens.textPrimary,
                      ),
                    ),
                  ),
                  _barIcon(
                    icon: Icons.queue_music_rounded,
                    tooltip: '课次列表',
                    onTap: _showAudioSheet,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _barIcon({
    required IconData icon,
    required String tooltip,
    VoidCallback? onTap,
    double size = 22,
    Color? color,
  }) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
      icon: Icon(
        icon,
        size: size,
        color: onTap == null
            ? AppDesignTokens.textSecondary
            : (color ?? AppDesignTokens.textPrimary),
      ),
    );
  }

  /// 全文抽屉：这一页所有句子，点一句就跳过去。
  Future<void> _openLinesSheet() async {
    final List<CaptionLine> lines = _lines;
    if (lines.isEmpty) return;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppDesignTokens.appWhite,
      showDragHandle: true,
      builder: (BuildContext ctx) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.45,
          maxChildSize: 0.85,
          builder: (BuildContext context, ScrollController controller) {
            return ListView.separated(
              controller: controller,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
              itemCount: lines.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (BuildContext context, int index) {
                final bool active = index == _activeLine;
                return ListTile(
                  dense: true,
                  selected: active,
                  contentPadding: EdgeInsets.zero,
                  leading: Text(
                    '${index + 1}',
                    style: TextStyle(
                      fontSize: 12,
                      color: active
                          ? AppDesignTokens.brandGreen
                          : AppDesignTokens.textSecondary,
                    ),
                  ),
                  title: Text(
                    lines[index].text,
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.4,
                      color: active
                          ? AppDesignTokens.brandGreen
                          : AppDesignTokens.textPrimary,
                    ),
                  ),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    unawaited(_player.seek(_seekTargetForLine(index)));
                    setState(() => _activeLine = index);
                  },
                );
              },
            );
          },
        );
      },
    );
  }

  void _onPageChanged(int? page) {
    if (page == null) return;
    final bool pageChanged = page != _pageNumber;
    _pageNumber = page;
    unawaited(_loadPageLines(page));
    if (!pageChanged) {
      if (mounted) setState(() {});
      return;
    }
    if (!_followPages) {
      if (mounted) setState(() {});
      return;
    }
    unawaited(_playForPage(page));
  }

  Future<void> _playForPage(int page) async {
    if (!_followPages) return;
    final int? seq = _sync.seqForPage(page);
    if (seq == null) {
      if (mounted) setState(() {});
      return;
    }
    // Same lesson already audible — keep it; otherwise (idle / finished / other
    // track) start the track that belongs to this PDF page.
    if (seq == _playingSeq && (_playing || _caching)) {
      if (mounted) setState(() {});
      return;
    }
    final K12TextbookLesson? lesson = _lessonBySeq(seq);
    if (lesson == null) return;
    await _play(lesson, fromPageSync: true);
  }

  void _applySync(K12PdfAudioSyncMap sync, {required String source}) {
    if (!mounted) return;
    setState(() {
      _sync = sync;
      _aligning = false;
    });
    // ignore: avoid_print
    debugPrint('k12 sync ready via $source pages=${sync.pageToSeq.length}');
    if (_followPages && !sync.isEmpty) {
      unawaited(_playForPage(_pageNumber));
    }
  }

  K12TextbookLesson? _lessonBySeq(int seq) {
    final K12TextbookMedia? book = _book;
    if (book == null) return null;
    for (final K12TextbookLesson lesson in book.lessons) {
      if (lesson.seq == seq) return lesson;
    }
    return null;
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final Map<String, dynamic>? raw = await ref
          .read(acquireApiClientProvider)
          .getReadingTextbook(widget.mediaBookId);
      if (!mounted) return;
      if (raw == null) {
        setState(() {
          _loading = false;
          _error = '服务器上还没有这本教材的 PDF / 音频包';
        });
        return;
      }
      final K12TextbookMedia book = K12TextbookMedia.fromJson(raw);
      setState(() {
        _book = book;
        _loading = false;
      });
      // Prefer server-baked page maps (no second PDF download on phone).
      if (book.pageToSeq.isNotEmpty) {
        _applySync(
          K12PdfAudioSyncMap(
            pageToSeq: book.pageToSeq,
            seqToStartPage: book.seqToStartPage,
          ),
          source: 'book.json',
        );
      } else if (book.lessons.isNotEmpty) {
        if (mounted) setState(() => _aligning = true);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$error';
      });
    }
  }

  Future<void> _alignFromViewerDocument(PdfDocument doc) async {
    final K12TextbookMedia? book = _book;
    if (book == null || book.lessons.isEmpty) return;
    // Already have a rich server map — keep it.
    if (!_sync.isEmpty && book.pageToSeq.isNotEmpty) return;
    if (mounted) setState(() => _aligning = true);
    try {
      // Instant proportional map so flip-to-play works while OCR text loads.
      final K12PdfAudioSyncMap quick = buildK12PdfAudioSyncMap(
        lessons: book.lessons,
        pageTexts: List<String>.filled(doc.pages.length, ''),
      );
      if (!mounted) return;
      if (_sync.isEmpty && !quick.isEmpty) {
        _applySync(quick, source: 'proportional');
      }
      final List<String> texts = <String>[];
      for (final PdfPage page in doc.pages) {
        final PdfPageRawText? raw = await page.loadText();
        texts.add(raw?.fullText ?? '');
      }
      for (int i = 0; i < texts.length; i++) {
        _pageTextCache[i + 1] = texts[i];
      }
      if (mounted && _lines.isEmpty) {
        setState(() {
          _lines = splitCaptionLines(_pageTextCache[_pageNumber] ?? '');
          _activeLine = _lineForPosition();
        });
      }
      final K12PdfAudioSyncMap sync = buildK12PdfAudioSyncMap(
        lessons: book.lessons,
        pageTexts: texts,
      );
      if (!mounted) return;
      if (!sync.isEmpty) {
        _applySync(sync, source: 'viewer-text');
      } else if (mounted) {
        setState(() => _aligning = false);
      }
    } catch (_) {
      if (mounted) setState(() => _aligning = false);
    }
  }

  Future<void> _play(
    K12TextbookLesson lesson, {
    bool fromPageSync = false,
  }) async {
    // Always retarget the desired seq so a mid-download page flip wins.
    setState(() {
      _playingSeq = lesson.seq;
      _caching = true;
    });
    try {
      final File cached = await ensureK12TextbookAudioCached(
        client: ref.read(acquireApiClientProvider),
        bookId: widget.mediaBookId,
        seq: lesson.seq,
        fallbackAudioUrl: lesson.audioUrl,
      );
      if (!mounted) return;
      // Another page flip may have requested a newer track.
      if (_playingSeq != lesson.seq) {
        return;
      }
      setState(() => _caching = false);
      await _player.open(Media(cached.uri.toString()));
      if (!mounted || _playingSeq != lesson.seq) return;
      await _player.play();
      if (mounted) setState(() {});
    } catch (error) {
      if (!mounted) return;
      setState(() {
        if (_playingSeq == lesson.seq) {
          _caching = false;
          _playingSeq = null;
        }
      });
      if (!fromPageSync) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('音频下载失败，请重试：$error')));
      }
    }
  }

  Future<void> _toggle(K12TextbookLesson lesson) async {
    if (_caching) return;
    if (_playingSeq == lesson.seq && _playing) {
      await _player.pause();
      return;
    }
    if (_playingSeq == lesson.seq && !_playing) {
      await _player.play();
      return;
    }
    await _play(lesson);
  }

  Future<void> _onTrackCompleted() async {
    setState(() {
      _playing = false;
    });
    if (!_followPages || _sync.isEmpty) {
      setState(() => _playingSeq = null);
      return;
    }
    final int page = _pageNumber;
    final List<int> onPage = _sync.seqsStartingOnPage(page);
    final int? current = _playingSeq;
    if (current == null) return;
    final int idx = onPage.indexOf(current);
    if (idx >= 0 && idx + 1 < onPage.length) {
      final K12TextbookLesson? next = _lessonBySeq(onPage[idx + 1]);
      if (next != null) {
        await _play(next, fromPageSync: true);
        return;
      }
    }
    setState(() => _playingSeq = null);
  }

  Future<void> _showAudioSheet() async {
    final K12TextbookMedia? book = _book;
    if (book == null || book.lessons.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('这本教材还没有课次音频')));
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppDesignTokens.appWhite,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (BuildContext context) {
        return SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.72,
            child: _AudioLessonList(
              book: book,
              caching: _caching,
              playingSeq: _playingSeq,
              playing: _playing,
              onToggle: _toggle,
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final K12TextbookMedia? book = _book;
    final String title = (book?.displayTitle.isNotEmpty ?? false)
        ? book!.displayTitle
        : (widget.catalogTitle.isEmpty ? '英语教材' : widget.catalogTitle);
    final String pdfUrl = book?.pdfUrl.trim() ?? '';
    final Uri? pdfUri = pdfUrl.isEmpty ? null : Uri.tryParse(pdfUrl);
    final K12TextbookLesson? current = _playingSeq == null
        ? null
        : _lessonBySeq(_playingSeq!);

    return Scaffold(
      backgroundColor: AppDesignTokens.softWhite,
      appBar: AppBar(
        leading: secondaryBackLeading(context),
        backgroundColor: AppDesignTokens.softWhite,
        title: Text(title),
        actions: <Widget>[
          if (book != null && book.lessons.isNotEmpty)
            IconButton(
              tooltip: _followPages ? '翻页跟读：开' : '翻页跟读：关',
              onPressed: () {
                final bool next = !_followPages;
                setState(() => _followPages = next);
                if (next) {
                  unawaited(_playForPage(_pageNumber));
                }
              },
              icon: Icon(
                _followPages ? Icons.sync_rounded : Icons.sync_disabled_rounded,
                color: _followPages
                    ? AppDesignTokens.brandGreen
                    : AppDesignTokens.textSecondary,
              ),
            ),
          if (book != null && book.lessons.isNotEmpty)
            TextButton(
              onPressed: _showAudioSheet,
              child: Text(
                '课次',
                style: TextStyle(color: AppDesignTokens.textPrimary),
              ),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppDesignTokens.textPrimary),
                    ),
                    const SizedBox(height: 16),
                    FilledButton(onPressed: _load, child: const Text('重试')),
                  ],
                ),
              ),
            )
          : pdfUri == null
          ? Center(
              child: Text(
                '这本教材还没有 PDF',
                style: TextStyle(color: AppDesignTokens.textSecondary),
              ),
            )
          : Column(
              children: <Widget>[
                if (_aligning || _caching || current != null)
                  Material(
                    color: AppDesignTokens.appWhite,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                      child: Row(
                        children: <Widget>[
                          if (_aligning || _caching)
                            const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          if (_aligning || _caching) const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _aligning
                                  ? '正在对齐课次音频与页码…'
                                  : _caching
                                  ? '正在下载本页音频…'
                                  : '第 $_pageNumber 页 · ${current?.displayTitle ?? ''}',
                              style: TextStyle(
                                color: AppDesignTokens.textSecondary,
                                fontSize: 13,
                              ),
                            ),
                          ),
                          if (_playing)
                            IconButton(
                              onPressed: () => unawaited(_player.pause()),
                              icon: Icon(
                                Icons.pause_circle_filled,
                                color: AppDesignTokens.brandGreen,
                              ),
                            )
                          else if (current != null)
                            IconButton(
                              onPressed: () => unawaited(_player.play()),
                              icon: Icon(
                                Icons.play_circle_fill,
                                color: AppDesignTokens.brandGreen,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                Expanded(
                  child: Stack(
                    children: <Widget>[
                      Positioned.fill(
                        child: PdfViewer.uri(
                          pdfUri,
                          controller: _pdfController,
                          params: PdfViewerParams(
                            backgroundColor: AppDesignTokens.softWhite,
                            onPageChanged: _onPageChanged,
                            onViewerReady:
                                (PdfDocument document, PdfViewerController _) {
                                  // Align against the same document the viewer already
                                  // downloaded — do not open a second OSS PDF copy.
                                  _doc = document;
                                  Future<void>.microtask(() {
                                    if (!mounted) return;
                                    final int page =
                                        _pdfController.pageNumber ??
                                        _pageNumber;
                                    _pageNumber = page;
                                    unawaited(_loadPageLines(page));
                                    unawaited(
                                      _alignFromViewerDocument(document),
                                    );
                                  });
                                },
                            loadingBannerBuilder:
                                (
                                  BuildContext context,
                                  int bytesDownloaded,
                                  int? totalBytes,
                                ) {
                                  final double? progress =
                                      totalBytes == null || totalBytes <= 0
                                      ? null
                                      : bytesDownloaded / totalBytes;
                                  return Center(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: <Widget>[
                                        SizedBox(
                                          width: 160,
                                          child: LinearProgressIndicator(
                                            value: progress,
                                          ),
                                        ),
                                        const SizedBox(height: 12),
                                        Text(
                                          '正在加载课本 PDF…',
                                          style: TextStyle(
                                            color:
                                                AppDesignTokens.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                            errorBannerBuilder:
                                (
                                  BuildContext context,
                                  Object error,
                                  StackTrace? stackTrace,
                                  PdfDocumentRef documentRef,
                                ) {
                                  return Center(
                                    child: Padding(
                                      padding: const EdgeInsets.all(24),
                                      child: Text(
                                        'PDF 打开失败：$error',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          color: AppDesignTokens.textPrimary,
                                        ),
                                      ),
                                    ),
                                  );
                                },
                          ),
                        ),
                      ),
                      Positioned(top: 10, right: 10, child: _zoomPad()),
                    ],
                  ),
                ),
                if (book != null && book.lessons.isNotEmpty) _playerBar(book),
              ],
            ),
    );
  }
}

class _AudioLessonList extends StatelessWidget {
  const _AudioLessonList({
    required this.book,
    required this.caching,
    required this.playingSeq,
    required this.playing,
    required this.onToggle,
  });

  final K12TextbookMedia book;
  final bool caching;
  final int? playingSeq;
  final bool playing;
  final Future<void> Function(K12TextbookLesson lesson) onToggle;

  @override
  Widget build(BuildContext context) {
    final Map<String, List<K12TextbookLesson>> grouped =
        <String, List<K12TextbookLesson>>{};
    for (final K12TextbookLesson lesson in book.lessons) {
      final String key = lesson.unitLabel.isEmpty ? '其他' : lesson.unitLabel;
      grouped.putIfAbsent(key, () => <K12TextbookLesson>[]).add(lesson);
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
      children: <Widget>[
        Text(
          '${book.edition} · ${book.volume} · ${book.lessons.length} 课音频',
          style: TextStyle(
            color: AppDesignTokens.textPrimary,
            fontWeight: FontWeight.w800,
            fontSize: 16,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '翻页会自动播放本页课次；也可在这里手动点选。',
          style: TextStyle(color: AppDesignTokens.textSecondary, height: 1.35),
        ),
        if (caching) ...<Widget>[
          const SizedBox(height: 12),
          const LinearProgressIndicator(minHeight: 2),
          const SizedBox(height: 4),
          Text(
            '正在下载到手机…',
            style: TextStyle(
              color: AppDesignTokens.textSecondary,
              fontSize: 12,
            ),
          ),
        ],
        const SizedBox(height: 12),
        for (final MapEntry<String, List<K12TextbookLesson>> entry
            in grouped.entries) ...<Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 4),
            child: Text(
              entry.key,
              style: TextStyle(
                color: AppDesignTokens.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          for (final K12TextbookLesson lesson in entry.value)
            Card(
              color: AppDesignTokens.appWhite,
              child: ListTile(
                title: Text(
                  lesson.displayTitle,
                  style: TextStyle(color: AppDesignTokens.textPrimary),
                ),
                subtitle: Text(
                  lesson.kind,
                  style: TextStyle(color: AppDesignTokens.textSecondary),
                ),
                trailing: Icon(
                  playingSeq == lesson.seq && playing
                      ? Icons.pause_circle_filled
                      : Icons.play_circle_fill,
                  color: AppDesignTokens.brandGreen,
                  size: 32,
                ),
                onTap: () => unawaited(onToggle(lesson)),
              ),
            ),
        ],
      ],
    );
  }
}
