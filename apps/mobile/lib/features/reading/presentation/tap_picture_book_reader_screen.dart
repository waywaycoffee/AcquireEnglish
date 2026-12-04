import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';

import '../../ai_tutor/presentation/immersive_tutor_launch.dart';
import '../../player/presentation/widgets/subtitle_word_highlight_style.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../sync/data/acquire_api_client.dart';
import '../data/tapbook_progress_store.dart';
import '../domain/tap_picture_book.dart';

TapPictureBookMedia _parseTapbookIsolate(Map<String, dynamic> raw) =>
    TapPictureBookMedia.fromJson(raw);

enum _TapAudioKind { idle, englishPage, chinesePage, word }

/// Karaoke-first TapBook reader: caption words highlight by audio clock.
/// Canvas OCR hotspots are optional secondary (toggle「点词」).
class TapPictureBookReaderScreen extends ConsumerStatefulWidget {
  const TapPictureBookReaderScreen({required this.bookId, super.key});

  final String bookId;

  @override
  ConsumerState<TapPictureBookReaderScreen> createState() =>
      _TapPictureBookReaderScreenState();
}

class _TapPictureBookReaderScreenState
    extends ConsumerState<TapPictureBookReaderScreen> {
  TapPictureBookMedia? _book;
  String? _error;
  bool _loading = true;
  int _pageIndex = 0;
  int _karaokeIndex = -1;
  TapPictureWord? _activeHotspotWord;
  /// Show OCR outlines; point-read works even when this is off.
  bool _hotspotMode = true;
  bool _playing = false;
  bool _pageSwipeEnabled = true;
  /// Sequential EN (prefer) narration across pages until the end.
  bool _playAll = false;
  /// True while we animate/jump to the next page during play-all.
  bool _playAllAdvancing = false;
  _TapAudioKind _audioKind = _TapAudioKind.idle;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  late final PageController _pageController;
  late final Player _player;
  final TransformationController _zoomController = TransformationController();
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration>? _durationSub;
  StreamSubscription<bool>? _playingSub;
  StreamSubscription<bool>? _completedSub;

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
    _player = Player();
    _positionSub = _player.stream.position.listen(_onPosition);
    _durationSub = _player.stream.duration.listen((Duration value) {
      if (!mounted) return;
      if (value == _duration) return;
      setState(() => _duration = value);
    });
    _playingSub = _player.stream.playing.listen((bool value) {
      if (!mounted) return;
      setState(() => _playing = value);
    });
    _completedSub = _player.stream.completed.listen((bool done) {
      if (!done || !mounted) return;
      if (_playAll &&
          (_audioKind == _TapAudioKind.englishPage ||
              _audioKind == _TapAudioKind.chinesePage)) {
        unawaited(_advancePlayAllAfterPageDone());
        return;
      }
      setState(() {
        _karaokeIndex = -1;
        _activeHotspotWord = null;
        _audioKind = _TapAudioKind.idle;
        _position = Duration.zero;
      });
    });
    unawaited(_load());
  }

  @override
  void dispose() {
    unawaited(_positionSub?.cancel());
    unawaited(_durationSub?.cancel());
    unawaited(_playingSub?.cancel());
    unawaited(_completedSub?.cancel());
    unawaited(
      TapbookProgressStore.save(bookId: widget.bookId, pageIndex: _pageIndex),
    );
    unawaited(_player.dispose());
    _pageController.dispose();
    _zoomController.dispose();
    super.dispose();
  }

  void _onPosition(Duration position) {
    if (!mounted) return;
    final TapPictureBookMedia? book = _book;
    if (book == null || book.pages.isEmpty) {
      if (_position != position) {
        setState(() => _position = position);
      }
      return;
    }
    if (_audioKind != _TapAudioKind.englishPage) {
      if (_position != position) {
        setState(() => _position = position);
      }
      return;
    }
    final TapPicturePage page =
        book.pages[_pageIndex.clamp(0, book.pages.length - 1)];
    int next = -1;
    if (page.wordTimings.isNotEmpty) {
      next = TapKaraokeClock.timingIndexAt(
        page.wordTimings,
        position.inMilliseconds / 1000.0,
      );
    } else {
      final List<String> tokens = TapKaraokeClock.captionTokens(page);
      next = TapKaraokeClock.proportionalIndex(
        tokens: tokens,
        position: position,
        total: _duration > Duration.zero ? _duration : _player.state.duration,
      );
    }
    TapPictureWord? glow = _activeHotspotWord;
    if (next != _karaokeIndex) {
      final int preferFrom = _activeHotspotWord == null
          ? next.clamp(0, page.words.length)
          : page.words.indexOf(_activeHotspotWord!).clamp(0, page.words.length);
      final int wordIdx = TapKaraokeClock.wordIndexForTiming(
        page,
        next,
        preferFrom: preferFrom,
      );
      if (wordIdx >= 0 && wordIdx < page.words.length) {
        glow = page.words[wordIdx];
      }
    }
    setState(() {
      _position = position;
      if (next != _karaokeIndex) {
        _karaokeIndex = next;
        _activeHotspotWord = glow;
      }
    });
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final Map<String, dynamic>? raw = await ref
          .read(acquireApiClientProvider)
          .getReadingTapbook(widget.bookId);
      if (!mounted) return;
      if (raw == null) {
        setState(() {
          _loading = false;
          _error = '服务器上还没有这本互动绘本';
        });
        return;
      }
      // OCR packs can be multi‑MB — parse off the UI isolate.
      final TapPictureBookMedia book = await compute(
        _parseTapbookIsolate,
        raw,
      );
      if (!mounted) return;
      setState(() {
        _book = book;
        _loading = false;
      });
      unawaited(_restoreProgress(book));
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _prefetchOpenAssets(book);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '绘本打开超时或失败，请稍后重试';
      });
    }
  }

  Future<void> _restoreProgress(TapPictureBookMedia book) async {
    if (book.pages.isEmpty) return;
    final int saved = await TapbookProgressStore.pageFor(widget.bookId);
    if (!mounted) return;
    final int page = saved.clamp(0, book.pages.length - 1);
    setState(() => _pageIndex = page);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_pageController.hasClients) return;
      _pageController.jumpToPage(page);
    });
    unawaited(
      TapbookProgressStore.save(bookId: widget.bookId, pageIndex: page),
    );
  }

  /// Easy-win open speed: precache first page image (+ next) and warm EN audio.
  void _prefetchOpenAssets(TapPictureBookMedia book) {
    if (book.pages.isEmpty) return;
    final TapPicturePage first = book.pages.first;
    if (first.imageUrl.isNotEmpty) {
      unawaited(precacheImage(NetworkImage(first.imageUrl), context));
    }
    if (book.pages.length > 1 && book.pages[1].imageUrl.isNotEmpty) {
      unawaited(precacheImage(NetworkImage(book.pages[1].imageUrl), context));
    }
    final String en = first.englishAudioUrl.trim();
    if (en.isNotEmpty) {
      // Warm decoder without autoplay; first user/page play reuses buffer.
      unawaited(_player.open(Media(en), play: false));
    }
  }

  void _prefetchPage(TapPicturePage page) {
    if (page.imageUrl.isNotEmpty && mounted) {
      unawaited(precacheImage(NetworkImage(page.imageUrl), context));
    }
  }

  Future<void> _playUrl(
    String url, {
    required _TapAudioKind kind,
    TapPictureWord? word,
  }) async {
    if (url.isEmpty) return;
    setState(() {
      _audioKind = kind;
      _karaokeIndex = -1;
      _activeHotspotWord = word;
      _position = Duration.zero;
      _duration = Duration.zero;
    });
    await _player.open(Media(url), play: true);
  }

  Future<void> _playSentenceKaraoke(TapPicturePage page) async {
    final String? url = TapBookPlayAll.sentenceAudioUrl(page);
    if (url == null) return;
    final bool isEn = page.englishAudioUrl.trim() == url;
    await _playUrl(
      url,
      kind: isEn ? _TapAudioKind.englishPage : _TapAudioKind.chinesePage,
    );
  }

  Future<void> _playWord(TapPictureWord word) async {
    final String url = word.audioUrl;
    if (url.isEmpty) return;
    // Word tap is an explicit interrupt of whole-book mode.
    if (_playAll) {
      setState(() {
        _playAll = false;
        _playAllAdvancing = false;
      });
    }
    await _playUrl(url, kind: _TapAudioKind.word, word: word);
  }

  void _stopPlayAll({bool stopPlayer = false}) {
    if (!_playAll && !_playAllAdvancing) {
      if (stopPlayer) {
        unawaited(_player.stop());
      }
      return;
    }
    setState(() {
      _playAll = false;
      _playAllAdvancing = false;
    });
    if (stopPlayer) {
      unawaited(_player.stop());
    }
  }

  /// Start (or stop) sequential page narration from the current page.
  Future<void> _togglePlayAll() async {
    final TapPictureBookMedia? book = _book;
    if (book == null || book.pages.isEmpty) return;
    if (_playAll) {
      _stopPlayAll(stopPlayer: true);
      setState(() {
        _karaokeIndex = -1;
        _activeHotspotWord = null;
        _audioKind = _TapAudioKind.idle;
        _playing = false;
        _position = Duration.zero;
        _duration = Duration.zero;
      });
      return;
    }
    final int? start = TapBookPlayAll.nextPlayablePageIndex(
      book.pages,
      fromIndex: _pageIndex,
    );
    if (start == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '后面没有可播放的页面音频',
            style: TextStyle(color: AppDesignTokens.textPrimary),
          ),
          backgroundColor: AppDesignTokens.appWhite,
        ),
      );
      return;
    }
    setState(() => _playAll = true);
    if (start != _pageIndex) {
      await _goToPlayAllPage(start);
    } else {
      await _playSentenceKaraoke(book.pages[start]);
    }
  }

  Future<void> _goToPlayAllPage(int index) async {
    final TapPictureBookMedia? book = _book;
    if (book == null || index < 0 || index >= book.pages.length) {
      _stopPlayAll();
      return;
    }
    if (index == _pageIndex) {
      _playAllAdvancing = false;
      await _playSentenceKaraoke(book.pages[index]);
      return;
    }
    _playAllAdvancing = true;
    if (_pageController.hasClients) {
      try {
        await _pageController.animateToPage(
          index,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        );
      } catch (_) {
        if (_pageController.hasClients) {
          _pageController.jumpToPage(index);
        }
      }
    } else {
      setState(() => _pageIndex = index);
      _playAllAdvancing = false;
      await _playSentenceKaraoke(book.pages[index]);
      return;
    }
    if (!mounted || !_playAll) return;
    // Fallback if onPageChanged did not clear the advancing flag
    // (e.g. controller already reported the target page).
    if (_playAllAdvancing && _pageIndex == index) {
      _playAllAdvancing = false;
      await _playSentenceKaraoke(book.pages[index]);
    }
  }

  Future<void> _advancePlayAllAfterPageDone() async {
    final TapPictureBookMedia? book = _book;
    if (!_playAll || book == null || book.pages.isEmpty) {
      setState(() {
        _karaokeIndex = -1;
        _activeHotspotWord = null;
        _audioKind = _TapAudioKind.idle;
        _position = Duration.zero;
      });
      return;
    }
    final int? next = TapBookPlayAll.nextPlayablePageIndex(
      book.pages,
      fromIndex: _pageIndex + 1,
    );
    if (next == null) {
      if (!mounted) return;
      setState(() {
        _playAll = false;
        _playAllAdvancing = false;
        _karaokeIndex = -1;
        _activeHotspotWord = null;
        _audioKind = _TapAudioKind.idle;
        _playing = false;
        _position = Duration.zero;
        _duration = Duration.zero;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '整本播放完毕',
            style: TextStyle(color: AppDesignTokens.textPrimary),
          ),
          backgroundColor: AppDesignTokens.appWhite,
        ),
      );
      return;
    }
    await _goToPlayAllPage(next);
  }

  Future<void> _playCaptionWord(TapPicturePage page, int tokenIndex) async {
    if (tokenIndex < 0) return;
    if (_playAll) {
      _stopPlayAll();
    }
    // Prefer matching OCR word audio when available.
    if (tokenIndex < page.words.length) {
      final TapPictureWord word = page.words[tokenIndex];
      if (word.audioUrl.isNotEmpty) {
        await _playWord(word);
        return;
      }
    }
    if (page.wordTimings.isNotEmpty &&
        tokenIndex < page.wordTimings.length &&
        page.englishAudioUrl.isNotEmpty) {
      final TapWordTiming timing = page.wordTimings[tokenIndex];
      setState(() {
        _audioKind = _TapAudioKind.englishPage;
        _karaokeIndex = tokenIndex;
        final int wi = TapKaraokeClock.wordIndexForTiming(page, tokenIndex);
        _activeHotspotWord = wi >= 0 && wi < page.words.length
            ? page.words[wi]
            : null;
      });
      await _player.open(Media(page.englishAudioUrl));
      try {
        await _player.seek(
          Duration(milliseconds: (timing.start * 1000).round()),
        );
      } catch (_) {}
      return;
    }
    await _playSentenceKaraoke(page);
  }

  void _onPageTap(TapPicturePage page, Offset local, Size frameSize) {
    // Always try OCR word hit first — users expect point-read without a
    // hidden mode switch. Hotspot mode only toggles outline visibility.
    if (page.words.isNotEmpty) {
      final TapPictureWord? hit = TapHotspotGeometry.wordAtPoint(
        words: page.words,
        point: OffsetLike(local.dx, local.dy),
        frameWidth: frameSize.width,
        frameHeight: frameSize.height,
      );
      if (hit != null) {
        unawaited(_playWord(hit));
        return;
      }
    }
    final bool hasSentence =
        page.englishAudioUrl.isNotEmpty || page.chineseAudioUrl.isNotEmpty;
    if (!hasSentence) return;
    if (_playing &&
        (_audioKind == _TapAudioKind.englishPage ||
            _audioKind == _TapAudioKind.chinesePage)) {
      unawaited(_player.pause());
      return;
    }
    if (!_playing &&
        _position > Duration.zero &&
        _duration > Duration.zero &&
        (_audioKind == _TapAudioKind.englishPage ||
            _audioKind == _TapAudioKind.chinesePage)) {
      unawaited(_player.play());
      return;
    }
    unawaited(_playSentenceKaraoke(page));
  }

  Future<void> _togglePagePlayback(TapPicturePage page) async {
    final bool hasSentence = TapBookPlayAll.pageHasSentenceAudio(page);
    if (!hasSentence && !_playAll) return;
    if (_playing &&
        (_audioKind == _TapAudioKind.englishPage ||
            _audioKind == _TapAudioKind.chinesePage)) {
      // Pause keeps play-all armed so resume continues the book.
      await _player.pause();
      return;
    }
    if (!_playing &&
        _position > Duration.zero &&
        (_audioKind == _TapAudioKind.englishPage ||
            _audioKind == _TapAudioKind.chinesePage)) {
      await _player.play();
      return;
    }
    await _playSentenceKaraoke(page);
  }

  Future<void> _seekPlayback(double fraction) async {
    if (_duration.inMilliseconds <= 0) return;
    final int ms =
        (fraction.clamp(0.0, 1.0) * _duration.inMilliseconds).round();
    await _player.seek(Duration(milliseconds: ms));
  }

  void _resetZoom() {
    _zoomController.value = Matrix4.identity();
    if (!_pageSwipeEnabled) {
      setState(() => _pageSwipeEnabled = true);
    }
  }

  void _onZoomInteraction(ScaleUpdateDetails _) {
    final double scale = _zoomController.value.getMaxScaleOnAxis();
    final bool allowSwipe = scale <= 1.05;
    if (allowSwipe != _pageSwipeEnabled) {
      setState(() => _pageSwipeEnabled = allowSwipe);
    }
  }

  ImmersiveTutorLaunchContext _companionLaunchForPage(TapPicturePage page) {
    final List<String> tokens = TapKaraokeClock.captionTokens(page);
    String excerpt = '';
    if (_karaokeIndex >= 0 && _karaokeIndex < tokens.length) {
      excerpt = tokens[_karaokeIndex].trim();
    }
    if (excerpt.isEmpty && _activeHotspotWord != null) {
      excerpt = _activeHotspotWord!.text.trim();
    }
    if (excerpt.isEmpty) {
      excerpt = page.enText.trim();
    }
    if (excerpt.isEmpty && tokens.isNotEmpty) {
      excerpt = tokens.join(' ');
    }
    final String zh = page.zhText.trim();
    final String en = page.enText.trim().isNotEmpty
        ? page.enText.trim()
        : tokens.join(' ');
    final String passage = zh.isEmpty ? en : (en.isEmpty ? zh : '$en\n$zh');
    return ImmersiveTutorLaunchContext.fromTapBook(
      bookId: widget.bookId,
      excerpt: excerpt.isNotEmpty ? excerpt : '绘本第 ${page.index} 页',
      passage: passage.isNotEmpty ? passage : excerpt,
      chinese: zh,
      pageIndex: page.index,
    );
  }

  Future<void> _openCompanionAsk() async {
    final TapPictureBookMedia? book = _book;
    if (book == null || book.pages.isEmpty) return;
    final TapPicturePage page =
        book.pages[_pageIndex.clamp(0, book.pages.length - 1)];
    await openImmersiveTutorOrGrammar(
      context,
      ref,
      launch: _companionLaunchForPage(page),
      episodeId: 'tapbook:${widget.bookId}',
      asSheet: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppDesignTokens.softWhite,
      appBar: AppBar(
        backgroundColor: AppDesignTokens.appWhite,
        foregroundColor: AppDesignTokens.textPrimary,
        title: Text(
          (_book?.title.isNotEmpty ?? false) ? _book!.title : '互动点读',
          style: TextStyle(color: AppDesignTokens.textPrimary),
        ),
        actions: <Widget>[
          IconButton(
            tooltip: '随时问伴读',
            onPressed: _book == null || _book!.pages.isEmpty
                ? null
                : () => unawaited(_openCompanionAsk()),
            icon: Icon(
              Icons.psychology_alt_rounded,
              color: AppDesignTokens.navAccent,
            ),
          ),
          IconButton(
            tooltip: _hotspotMode ? '关闭画布点词' : '开启画布点词（次要）',
            onPressed: () => setState(() => _hotspotMode = !_hotspotMode),
            icon: Icon(
              _hotspotMode ? Icons.touch_app : Icons.touch_app_outlined,
              color: _hotspotMode
                  ? AppDesignTokens.navAccent
                  : AppDesignTokens.textSecondary,
            ),
          ),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const CircularProgressIndicator(color: AppDesignTokens.brandGreen),
            const SizedBox(height: 16),
            Text(
              '正在打开绘本…',
              style: TextStyle(color: AppDesignTokens.textSecondary),
            ),
          ],
        ),
      );
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: TextStyle(color: AppDesignTokens.textSecondary),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => unawaited(_load()),
                style: FilledButton.styleFrom(
                  backgroundColor: AppDesignTokens.brandGreen,
                  foregroundColor: AppDesignTokens.onAccent,
                ),
                child: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    }
    final TapPictureBookMedia book = _book!;
    if (book.pages.isEmpty) {
      return Center(
        child: Text(
          '这本绘本还没有页面数据',
          style: TextStyle(color: AppDesignTokens.textSecondary),
        ),
      );
    }
    final TapPicturePage current =
        book.pages[_pageIndex.clamp(0, book.pages.length - 1)];
    return Column(
      children: <Widget>[
        Expanded(
          child: PageView.builder(
            controller: _pageController,
            physics: _pageSwipeEnabled
                ? const PageScrollPhysics()
                : const NeverScrollableScrollPhysics(),
            itemCount: book.pages.length,
            onPageChanged: (int i) {
              final bool advancingPlayAll = _playAll && _playAllAdvancing;
              if (!advancingPlayAll) {
                // Manual swipe cancels whole-book mode.
                if (_playAll) {
                  _playAll = false;
                }
                unawaited(_player.stop());
              }
              _resetZoom();
              setState(() {
                _pageIndex = i;
                _karaokeIndex = -1;
                _activeHotspotWord = null;
                if (!advancingPlayAll) {
                  _audioKind = _TapAudioKind.idle;
                  _playing = false;
                  _position = Duration.zero;
                  _duration = Duration.zero;
                }
              });
              unawaited(
                TapbookProgressStore.save(bookId: widget.bookId, pageIndex: i),
              );
              final TapPicturePage page = book.pages[i];
              _prefetchPage(page);
              if (i + 1 < book.pages.length) {
                _prefetchPage(book.pages[i + 1]);
              }
              if (advancingPlayAll) {
                _playAllAdvancing = false;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!mounted || !_playAll) return;
                  unawaited(_playSentenceKaraoke(page));
                });
              }
              // Otherwise do not auto-play — user taps page / play button.
            },
            itemBuilder: (BuildContext context, int index) {
              final TapPicturePage page = book.pages[index];
              return _PageCanvas(
                page: page,
                activeWord: index == _pageIndex ? _activeHotspotWord : null,
                hotspotMode: _hotspotMode,
                zoomController: _zoomController,
                onZoomInteraction: _onZoomInteraction,
                onTapAt: (Offset local, Size size) =>
                    _onPageTap(page, local, size),
              );
            },
          ),
        ),
        _CaptionBar(
          page: current,
          karaokeIndex: _karaokeIndex,
          playing: _playing &&
              (_audioKind == _TapAudioKind.englishPage ||
                  _audioKind == _TapAudioKind.chinesePage),
          playAll: _playAll,
          hotspotMode: _hotspotMode,
          position: _position,
          duration: _duration,
          onTogglePlay: () => unawaited(_togglePagePlayback(current)),
          onTogglePlayAll: () => unawaited(_togglePlayAll()),
          onSeek: (double v) => unawaited(_seekPlayback(v)),
          onTapWord: (int i) => unawaited(_playCaptionWord(current, i)),
          onToggleHotspot: () => setState(() => _hotspotMode = !_hotspotMode),
          onResetZoom: _resetZoom,
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Text(
                  _playAll
                      ? '整本播放中 · 第 ${current.index} / ${book.pages.length} 页'
                      : '第 ${current.index} / ${book.pages.length} 页',
                  style: TextStyle(
                    color: _playAll
                        ? AppDesignTokens.navAccent
                        : AppDesignTokens.textSecondary,
                    fontSize: 13,
                    fontWeight: _playAll ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
                Text(
                  book.level,
                  style: TextStyle(
                    color: AppDesignTokens.textSecondary,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _PageCanvas extends StatefulWidget {
  const _PageCanvas({
    required this.page,
    required this.activeWord,
    required this.hotspotMode,
    required this.zoomController,
    required this.onZoomInteraction,
    required this.onTapAt,
  });

  final TapPicturePage page;
  final TapPictureWord? activeWord;
  final bool hotspotMode;
  final TransformationController zoomController;
  final GestureScaleUpdateCallback onZoomInteraction;
  final void Function(Offset local, Size frameSize) onTapAt;

  @override
  State<_PageCanvas> createState() => _PageCanvasState();
}

class _PageCanvasState extends State<_PageCanvas> {
  /// width / height of the decoded page image; null until resolved.
  double? _imageAspect;
  ImageStream? _stream;
  ImageStreamListener? _listener;

  @override
  void initState() {
    super.initState();
    _resolveImageAspect(widget.page.imageUrl);
  }

  @override
  void didUpdateWidget(covariant _PageCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.page.imageUrl != widget.page.imageUrl) {
      _resolveImageAspect(widget.page.imageUrl);
    }
  }

  @override
  void dispose() {
    _detachImageListener();
    super.dispose();
  }

  void _detachImageListener() {
    final ImageStream? stream = _stream;
    final ImageStreamListener? listener = _listener;
    if (stream != null && listener != null) {
      stream.removeListener(listener);
    }
    _stream = null;
    _listener = null;
  }

  void _resolveImageAspect(String url) {
    _detachImageListener();
    _imageAspect = null;
    if (url.trim().isEmpty) return;
    final ImageStream stream = NetworkImage(
      url,
    ).resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    listener = ImageStreamListener((ImageInfo info, bool _) {
      final double w = info.image.width.toDouble();
      final double h = info.image.height.toDouble();
      if (!mounted || w <= 0 || h <= 0) return;
      final double aspect = w / h;
      if (_imageAspect != null && (_imageAspect! - aspect).abs() < 0.001) {
        return;
      }
      setState(() => _imageAspect = aspect);
    }, onError: (Object _, StackTrace? __) {});
    _stream = stream;
    _listener = listener;
    stream.addListener(listener);
  }

  @override
  Widget build(BuildContext context) {
    final double aspect = _imageAspect ?? (3 / 4);
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Center(
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final double maxW = constraints.maxWidth;
            final double maxH = constraints.maxHeight;
            double width = maxW;
            double height = width / aspect;
            if (height > maxH && maxH > 0) {
              height = maxH;
              width = height * aspect;
            }
            final Size frame = Size(width, height);
            return SizedBox(
              width: width,
              height: height,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: InteractiveViewer(
                  transformationController: widget.zoomController,
                  minScale: 1.0,
                  maxScale: 4.0,
                  panEnabled: true,
                  scaleEnabled: true,
                  onInteractionUpdate: widget.onZoomInteraction,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapUp: (TapUpDetails details) {
                      widget.onTapAt(details.localPosition, frame);
                    },
                    child: Stack(
                      fit: StackFit.expand,
                      children: <Widget>[
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: AppDesignTokens.appWhite,
                            border: Border.all(
                              color: AppDesignTokens.borderGray,
                            ),
                          ),
                          child: widget.page.imageUrl.isNotEmpty
                              ? Image.network(
                                  widget.page.imageUrl,
                                  // Canvas matches image aspect → fill maps OCR 1:1.
                                  fit: BoxFit.fill,
                                  gaplessPlayback: true,
                                )
                              : Center(
                                  child: Text(
                                    '无页面图',
                                    style: TextStyle(
                                      color: AppDesignTokens.textSecondary,
                                    ),
                                  ),
                                ),
                        ),
                        if (widget.hotspotMode && widget.page.words.isNotEmpty)
                          Positioned.fill(
                            child: CustomPaint(
                              painter: _AllHotspotOutlinePainter(
                                words: widget.page.words,
                                color: AppDesignTokens.navAccent.withValues(
                                  alpha: 0.35,
                                ),
                              ),
                            ),
                          ),
                        if (widget.activeWord != null)
                          Positioned.fill(
                            child: CustomPaint(
                              painter: _WordHighlightPainter(
                                word: widget.activeWord!,
                                color: AppDesignTokens.brandGreen.withValues(
                                  alpha: 0.45,
                                ),
                              ),
                            ),
                          ),
                        Positioned(
                          right: 10,
                          top: 10,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: AppDesignTokens.appWhite.withValues(
                                alpha: 0.92,
                              ),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: AppDesignTokens.borderGray,
                              ),
                            ),
                            child: Text(
                              widget.hotspotMode ? '点词·可缩放' : '点击播放·可缩放',
                              style: TextStyle(
                                color: AppDesignTokens.navAccent,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _WordHighlightPainter extends CustomPainter {
  _WordHighlightPainter({required this.word, required this.color});

  final TapPictureWord word;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // Exact OCR glyph bounds — do not expand to touch target.
    final RectLike rect = TapHotspotGeometry.highlightRect(
      box: word.box,
      frameWidth: size.width,
      frameHeight: size.height,
    );
    if (rect.width <= 0 || rect.height <= 0) return;
    final RRect rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(rect.left, rect.top, rect.width, rect.height),
      const Radius.circular(4),
    );
    canvas.drawRRect(rrect, Paint()..color = color);
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = AppDesignTokens.brandGreen
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(covariant _WordHighlightPainter oldDelegate) =>
      oldDelegate.word.text != word.text ||
      oldDelegate.word.box.x != word.box.x ||
      oldDelegate.word.box.y != word.box.y ||
      oldDelegate.color != color;
}

class _AllHotspotOutlinePainter extends CustomPainter {
  _AllHotspotOutlinePainter({required this.words, required this.color});

  final List<TapPictureWord> words;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    for (final TapPictureWord word in words) {
      final RectLike rect = TapHotspotGeometry.highlightRect(
        box: word.box,
        frameWidth: size.width,
        frameHeight: size.height,
      );
      if (rect.width <= 0 || rect.height <= 0) continue;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(rect.left, rect.top, rect.width, rect.height),
          const Radius.circular(3),
        ),
        stroke,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _AllHotspotOutlinePainter oldDelegate) =>
      oldDelegate.words.length != words.length || oldDelegate.color != color;
}

class _CaptionBar extends StatelessWidget {
  const _CaptionBar({
    required this.page,
    required this.karaokeIndex,
    required this.playing,
    required this.playAll,
    required this.hotspotMode,
    required this.position,
    required this.duration,
    required this.onTogglePlay,
    required this.onTogglePlayAll,
    required this.onSeek,
    required this.onTapWord,
    required this.onToggleHotspot,
    required this.onResetZoom,
  });

  final TapPicturePage page;
  final int karaokeIndex;
  final bool playing;
  final bool playAll;
  final bool hotspotMode;
  final Duration position;
  final Duration duration;
  final VoidCallback onTogglePlay;
  final VoidCallback onTogglePlayAll;
  final ValueChanged<double> onSeek;
  final ValueChanged<int> onTapWord;
  final VoidCallback onToggleHotspot;
  final VoidCallback onResetZoom;

  String _fmt(Duration d) {
    final int total = d.inSeconds.clamp(0, 35999);
    final int m = total ~/ 60;
    final int s = total % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final List<String> tokens = TapKaraokeClock.captionTokens(page);
    final String zh = page.zhText;
    final bool hasAudio = TapBookPlayAll.pageHasSentenceAudio(page);
    final double progress = duration.inMilliseconds <= 0
        ? 0
        : (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        border: Border(top: BorderSide(color: AppDesignTokens.borderGray)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              IconButton(
                tooltip: playing ? '暂停' : '播放本页',
                onPressed: hasAudio || playAll ? onTogglePlay : null,
                icon: Icon(
                  playing ? Icons.pause_circle_filled : Icons.play_circle_filled,
                  color: hasAudio || playAll
                      ? AppDesignTokens.navAccent
                      : AppDesignTokens.textSecondary,
                  size: 34,
                ),
              ),
              Expanded(
                child: Column(
                  children: <Widget>[
                    SliderTheme(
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
                        value: progress,
                        onChanged: hasAudio && duration.inMilliseconds > 0
                            ? onSeek
                            : null,
                        activeColor: AppDesignTokens.navAccent,
                        inactiveColor: AppDesignTokens.borderGray,
                      ),
                    ),
                    Row(
                      children: <Widget>[
                        Text(
                          _fmt(position),
                          style: TextStyle(
                            color: AppDesignTokens.textSecondary,
                            fontSize: 11,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          _fmt(duration),
                          style: TextStyle(
                            color: AppDesignTokens.textSecondary,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: onTogglePlayAll,
                style: TextButton.styleFrom(
                  foregroundColor: playAll
                      ? AppDesignTokens.onAccent
                      : AppDesignTokens.navAccent,
                  backgroundColor: playAll
                      ? AppDesignTokens.navAccent
                      : AppDesignTokens.appWhite,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999),
                    side: BorderSide(
                      color: playAll
                          ? AppDesignTokens.navAccent
                          : AppDesignTokens.borderGray,
                    ),
                  ),
                ),
                child: Text(
                  playAll ? '停止整本' : '整本播放',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              IconButton(
                tooltip: hotspotMode ? '隐藏点词框' : '显示点词框',
                onPressed: onToggleHotspot,
                icon: Icon(
                  hotspotMode ? Icons.touch_app : Icons.touch_app_outlined,
                  color: hotspotMode
                      ? AppDesignTokens.navAccent
                      : AppDesignTokens.textSecondary,
                ),
              ),
              IconButton(
                tooltip: '重置缩放',
                onPressed: onResetZoom,
                icon: Icon(
                  Icons.zoom_out_map_rounded,
                  color: AppDesignTokens.textSecondary,
                ),
              ),
            ],
          ),
          if (tokens.isNotEmpty)
            Wrap(
              spacing: 2,
              runSpacing: 4,
              children: <Widget>[
                for (int i = 0; i < tokens.length; i++)
                  _KaraokeWordChip(
                    text: tokens[i],
                    highlighted: karaokeIndex == i,
                    onTap: () => onTapWord(i),
                  ),
              ],
            )
          else if (page.enText.isNotEmpty)
            Text(
              page.enText,
              style: TextStyle(
                color: AppDesignTokens.textPrimary,
                fontSize: 15,
                height: 1.35,
              ),
            ),
          if (zh.isNotEmpty) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              zh,
              style: TextStyle(
                color: AppDesignTokens.textSecondary,
                fontSize: 14,
                height: 1.35,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _KaraokeWordChip extends StatelessWidget {
  const _KaraokeWordChip({
    required this.text,
    required this.highlighted,
    required this.onTap,
  });

  final String text;
  final bool highlighted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color wordColor = SubtitleWordHighlightStyle.textColor(
      '绿色填充',
      highlighted: highlighted,
      fallback: AppDesignTokens.textPrimary,
    );
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
        child: Text(
          text,
          style: TextStyle(
            color: wordColor,
            fontSize: 16,
            height: 1.3,
            fontWeight: highlighted ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}
