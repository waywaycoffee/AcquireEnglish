import '../../shared/presentation/learning_motion.dart';
import '../../phrases/domain/chunk_course.dart';
import '../../phrases/data/chunk_library.dart';
import '../../digital_human/presentation/coach_explain_style_provider.dart';
import '../../digital_human/presentation/coach_explain_style_switch.dart';
import '../../phrases/presentation/chunk_studio.dart';
import '../../ai_tutor/presentation/page_companion.dart';
import '../../ai_tutor/presentation/timed_tutor_room.dart';
import '../../ai_tutor/presentation/tutor_duration.dart';
import 'dart:async';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';
import '../domain/companion_dialogue.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'reading_companion_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';

import '../data/tap_page_image_cache.dart';
import 'widgets/tap_page_image.dart';
import '../../ai_tutor/presentation/companion_ball_controller.dart';
import '../../authentication/presentation/auth_session.dart';
import '../../ai_tutor/presentation/immersive_tutor_launch.dart';
import '../../digital_human/presentation/guided_lesson_layer.dart';
import '../../home/presentation/learning_dashboard_provider.dart';
import '../../player/domain/pronunciation_assessment.dart';
import '../../player/presentation/widgets/pronunciation_assessment_dialog.dart';
import '../../player/presentation/widgets/subtitle_word_highlight_style.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/book_page_flip.dart';
import '../../sync/data/acquire_api_client.dart';
import '../../words/domain/vocab_card_kind.dart';
import '../../words/presentation/vocab_preview_sheet.dart';
import '../../words/presentation/word_book_provider.dart';
import '../data/tapbook_progress_store.dart';
import '../domain/tap_picture_book.dart';
import 'reading_recent_provider.dart';
import 'tap_picture_book_export_sheet.dart';

TapPictureBookMedia _parseTapbookIsolate(Map<String, dynamic> raw) =>
    TapPictureBookMedia.fromJson(raw);

enum _TapAudioKind { idle, englishPage, chinesePage, word }

/// Karaoke-first TapBook reader with 单页 / 整本 / 手工点读 modes,
/// SOE shadowing, vocab collect → FSRS, and 数字人精讲伴读课.
class TapPictureBookReaderScreen extends ConsumerStatefulWidget {
  const TapPictureBookReaderScreen({required this.bookId, this.startPage, this.coverTag, this.cover, super.key});

  final Object? coverTag;
  final Widget? cover;
  final String bookId;
  final int? startPage;

  @override
  ConsumerState<TapPictureBookReaderScreen> createState() =>
      _TapPictureBookReaderScreenState();
}

class _TapPictureBookReaderScreenState
    extends ConsumerState<TapPictureBookReaderScreen> implements CompanionSource {
  @override
  Future<CompanionPassage> prepareCompanion() async {
    final book = _book;
    final page = _currentPage;
    if (book == null || page == null) return const CompanionPassage('绘本', '');
    await _pauseForStudy();
    if (!mounted || page != _currentPage) throw StateError('Page changed');
    final en = await _lessonText(page);
    if (!mounted || page != _currentPage) throw StateError('Page changed');
    return CompanionPassage(book.title, _passage(page, en),
      type: 'tapbook', id: widget.bookId, book: _companionBook(book), level: book.level,
      page: CompanionPage(title: book.title, number: page.index,
          total: book.pages.length, imageUrl: page.imageUrl));
  }

  TapPictureBookMedia? _book;
  String? _error;
  bool _loading = true;
  int _pageIndex = 0;
  int _karaokeIndex = -1;
  /// Caption bar follows one sentence at a time — see [TapCaptionSegment].
  int _segmentIndex = 0;
  TapPictureWord? _activeHotspotWord;
  /// Caption/canvas selection for the word action strip (跟读/收藏/问).
  String _actionWord = '';
  String _actionMeaning = '';
  int? _actionTokenIndex;
  TapPlaybackMode _mode = TapPlaybackMode.page;
  bool _playing = false;
  bool _pageSwipeEnabled = true;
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

  bool get _playAll => _mode == TapPlaybackMode.playAll;
  bool get _pointRead => _mode == TapPlaybackMode.pointRead;
  bool get _hotspotOutlines => true;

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
    unawaited(_bootstrapMode());
    unawaited(_load());
  }

  Future<void> _bootstrapMode() async {
    final TapPlaybackMode saved = await TapbookProgressStore.readPlaybackMode();
    if (!mounted) return;
    // Don't auto-start play-all on open — land on page mode if saved was playAll.
    setState(() {
      _mode = saved == TapPlaybackMode.playAll
          ? TapPlaybackMode.page
          : saved;
    });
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
        // 字幕栏跟着当前朗读位置走，只显示当前这一句
        _segmentIndex = TapKaraokeClock.segmentIndexForToken(
          TapKaraokeClock.captionSegments(page),
          next,
        );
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
        if (book.pages.isNotEmpty) {
          _syncCompanionFocus(
            book.pages[_pageIndex.clamp(0, book.pages.length - 1)],
          );
        }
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
    final int saved = widget.startPage ?? await TapbookProgressStore.pageFor(widget.bookId);
    if (!mounted) return;
    unawaited(
      ref.read(readingRecentProvider.notifier).record(
        ReadingRecentItem(
          kind: ReadingRecentKind.pictureBook,
          bookId: widget.bookId,
          title: book.title.trim().isEmpty ? '绘本' : book.title,
          openedAtMs: DateTime.now().millisecondsSinceEpoch,
          coverUrl: book.coverUrl.isEmpty ? book.pages.first.imageUrl : book.coverUrl,
        ),
      ),
    );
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
      // 落盘而不是只进内存缓存：同一本书再打开时首屏直接读盘。
      TapPageImageCache.warm(first.imageUrl);
    }
    if (book.pages.length > 1 && book.pages[1].imageUrl.isNotEmpty) {
      TapPageImageCache.warm(book.pages[1].imageUrl);
    }
    if (book.pages.length > 2 && book.pages[2].imageUrl.isNotEmpty) {
      TapPageImageCache.warm(book.pages[2].imageUrl);
    }
    final String en = first.englishAudioUrl.trim();
    if (en.isNotEmpty) {
      // Warm decoder without autoplay; first user/page play reuses buffer.
      // A failed warm-up must not surface as an unhandled async error.
      unawaited(() async {
        try {
          await _player.open(Media(en), play: false);
        } catch (_) {}
      }());
    }
  }

  void _prefetchPage(TapPicturePage page) {
    if (page.imageUrl.isNotEmpty) {
      TapPageImageCache.warm(page.imageUrl);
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
    try {
      await _player.open(Media(url), play: true);
    } catch (_) {
      // Media host/CDN failed (e.g. 403 on the asset host). Say so instead of
      // leaving the page silently "playing nothing".
      if (!mounted) return;
      setState(() {
        _audioKind = _TapAudioKind.idle;
        _playing = false;
        _position = Duration.zero;
        _duration = Duration.zero;
      });
      _toast('音频加载失败，请检查网络后重试');
    }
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

  void _selectActionWord(
    String text, {
    String meaning = '',
    int? tokenIndex,
    TapPictureWord? hotspot,
  }) {
    final String next = text.trim();
    if (next.isEmpty) return;
    setState(() {
      _actionWord = next;
      _actionMeaning = meaning.trim();
      _actionTokenIndex = tokenIndex;
      if (hotspot != null) {
        _activeHotspotWord = hotspot;
      }
    });
  }

  Future<void> _pauseForStudy() async {
    if (_playing) {
      await _player.pause();
    }
  }

  bool _isWordFavorited(String raw) {
    final String word = normalizeLexeme(raw);
    if (word.isEmpty) return false;
    return ref.read(wordBookProvider).any(
          (WordEntry e) =>
              e.favorite &&
              e.word == word &&
              e.kind != VocabCardKind.pattern,
        );
  }

  bool _isSentenceFavorited(String english) {
    final TapPicturePage? page = _currentPage;
    if (page == null) return false;
    return ref.read(wordBookProvider.notifier).containsFavoriteSentence(
          english: english,
          lineKey: 'tapbook:${widget.bookId}:p${page.index}:sentence',
          episodeId: 'tapbook:${widget.bookId}',
        );
  }

  Future<void> _playWord(TapPictureWord word) async {
    _selectActionWord(
      word.text,
      meaning: word.meaningZh,
      hotspot: word,
    );
    final String url = word.audioUrl;
    if (url.isEmpty) return;
    // Word tap is an explicit interrupt of whole-book mode.
    if (_playAll) {
      setState(() {
        _mode = TapPlaybackMode.page;
        _playAllAdvancing = false;
      });
      unawaited(TapbookProgressStore.savePlaybackMode(TapPlaybackMode.page));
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
      if (_mode == TapPlaybackMode.playAll) {
        _mode = TapPlaybackMode.page;
      }
      _playAllAdvancing = false;
    });
    unawaited(TapbookProgressStore.savePlaybackMode(_mode));
    if (stopPlayer) {
      unawaited(_player.stop());
    }
  }

  Future<void> _setMode(TapPlaybackMode next) async {
    if (next == _mode && next != TapPlaybackMode.playAll) return;
    if (next != TapPlaybackMode.playAll) {
      final bool wasPlayAll = _playAll;
      setState(() {
        _mode = next;
        _playAllAdvancing = false;
        if (wasPlayAll) {
          _karaokeIndex = -1;
          _audioKind = _TapAudioKind.idle;
          _playing = false;
          _position = Duration.zero;
          _duration = Duration.zero;
        }
      });
      unawaited(TapbookProgressStore.savePlaybackMode(next));
      if (wasPlayAll) {
        unawaited(_player.stop());
      }
      return;
    }
    unawaited(TapbookProgressStore.savePlaybackMode(TapPlaybackMode.playAll));
    await _startPlayAll();
  }

  /// Start sequential page narration from the current page.
  Future<void> _startPlayAll() async {
    final TapPictureBookMedia? book = _book;
    if (book == null || book.pages.isEmpty) return;
    final int? start = TapBookPlayAll.nextPlayablePageIndex(
      book.pages,
      fromIndex: _pageIndex,
    );
    if (start == null) {
      if (!mounted) return;
      setState(() => _mode = TapPlaybackMode.page);
      unawaited(TapbookProgressStore.savePlaybackMode(TapPlaybackMode.page));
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
    setState(() => _mode = TapPlaybackMode.playAll);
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
        _mode = TapPlaybackMode.page;
        _playAllAdvancing = false;
        _karaokeIndex = -1;
        _activeHotspotWord = null;
        _audioKind = _TapAudioKind.idle;
        _playing = false;
        _position = Duration.zero;
        _duration = Duration.zero;
      });
      unawaited(TapbookProgressStore.savePlaybackMode(TapPlaybackMode.page));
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
    final List<String> tokens = TapKaraokeClock.captionTokens(page);
    if (tokenIndex >= tokens.length) return;
    String meaning = '';
    TapPictureWord? hotspot;
    if (tokenIndex < page.words.length) {
      hotspot = page.words[tokenIndex];
      meaning = hotspot.meaningZh;
    }
    _selectActionWord(
      tokens[tokenIndex],
      meaning: meaning,
      tokenIndex: tokenIndex,
      hotspot: hotspot,
    );
    if (_playAll) {
      _stopPlayAll();
    }
    // Prefer matching OCR word audio when available.
    if (hotspot != null && hotspot.audioUrl.isNotEmpty) {
      await _playUrl(hotspot.audioUrl, kind: _TapAudioKind.word, word: hotspot);
      return;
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
            : hotspot;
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
    // Always try OCR word hit first.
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
    // 手工点读: blank canvas does not start page audio.
    if (_pointRead) return;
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
    if (!hasSentence && !_playAll) {
      // Some OCR packs have pages without narration; do not fail silently.
      _toast('这一页还没有配音');
      return;
    }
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

  /// 放大后禁用横向翻页，否则拖动画布会被 PageView 抢走。
  void _applyZoomScale(double scale) {
    final bool allowSwipe = scale <= 1.05;
    if (allowSwipe != _pageSwipeEnabled) {
      setState(() => _pageSwipeEnabled = allowSwipe);
    }
  }

  void _onZoomInteraction(ScaleUpdateDetails _) {
    _applyZoomScale(_zoomController.value.getMaxScaleOnAxis());
  }

  ImmersiveTutorLaunchContext _companionLaunchForPage(TapPicturePage page) {
    final List<String> tokens = TapKaraokeClock.captionTokens(page);
    final String en = _pageText(page);
    String excerpt = '';
    if (_karaokeIndex >= 0 && _karaokeIndex < tokens.length) {
      excerpt = tokens[_karaokeIndex].trim();
    }
    if (excerpt.isEmpty && _activeHotspotWord != null) {
      excerpt = _activeHotspotWord!.text.trim();
    }
    if (excerpt.isEmpty || !en.contains(excerpt)) excerpt = en;
    final String zh = en.isEmpty ? '' : page.zhText.trim();
    final String passage = _passage(page, en);
    return ImmersiveTutorLaunchContext.fromTapBook(
      bookId: widget.bookId,
      excerpt: excerpt.isNotEmpty ? excerpt : '绘本第 ${page.index} 页',
      passage: passage.isNotEmpty ? passage : excerpt,
      chinese: zh,
      pageIndex: page.index,
    );
  }

  TapPicturePage? get _currentPage {
    final TapPictureBookMedia? book = _book;
    if (book == null || book.pages.isEmpty) return null;
    return book.pages[_pageIndex.clamp(0, book.pages.length - 1)];
  }

  /// 当前页的字幕分段（一句一段，长句再切短）。
  List<TapCaptionSegment> get _segments {
    final TapPicturePage? page = _currentPage;
    if (page == null) return const <TapCaptionSegment>[];
    return TapKaraokeClock.captionSegments(page);
  }

  /// 上/下一句：只切字幕，播放中顺带把音频挪到这一句的开头。
  Future<void> _seekSegment(int delta) async {
    final TapPicturePage? page = _currentPage;
    if (page == null) return;
    final List<TapCaptionSegment> segments = _segments;
    if (segments.isEmpty) return;
    final int next = (_segmentIndex + delta).clamp(0, segments.length - 1);
    if (next == _segmentIndex) return;
    final TapCaptionSegment segment = segments[next];
    setState(() => _segmentIndex = next);
    if (_duration.inMilliseconds <= 0) return;
    double seconds;
    if (page.wordTimings.isNotEmpty &&
        segment.startToken < page.wordTimings.length) {
      seconds = page.wordTimings[segment.startToken].start;
    } else {
      final int total = TapKaraokeClock.captionTokens(page).length;
      seconds = total <= 0
          ? 0
          : _duration.inMilliseconds / 1000.0 * segment.startToken / total;
    }
    await _player.seek(Duration(milliseconds: (seconds * 1000).round()));
  }

  /// 整页原文（默认收在字幕栏里，按需展开）。
  Future<void> _openFullText() async {
    final TapPicturePage? page = _currentPage;
    if (page == null) return;
    await _player.pause();
    if (!mounted) return;
    final List<String> tokens = TapKaraokeClock.captionTokens(page);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppDesignTokens.appWhite,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (BuildContext sheetContext) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.45,
          minChildSize: 0.25,
          maxChildSize: 0.9,
          builder:
              (BuildContext context, ScrollController scrollController) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: AppDesignTokens.borderGray,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '本页原文',
                    style: TextStyle(
                      color: AppDesignTokens.textPrimary,
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: SingleChildScrollView(
                      controller: scrollController,
                      child: Wrap(
                        spacing: 3,
                        runSpacing: 6,
                        children: <Widget>[
                          for (int i = 0; i < tokens.length; i++)
                            _KaraokeWordChip(
                              text: tokens[i],
                              highlighted: _karaokeIndex == i,
                              selected: _actionTokenIndex == i,
                              favorited: _isWordFavorited(tokens[i]),
                              onTap: () {
                                Navigator.of(sheetContext).pop();
                                unawaited(_playCaptionWord(page, i));
                              },
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (page.zhText.trim().isNotEmpty) ...<Widget>[
                    const SizedBox(height: 10),
                    Text(
                      page.zhText.trim(),
                      style: TextStyle(
                        color: AppDesignTokens.textSecondary,
                        fontSize: 14,
                        height: 1.5,
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        );
      },
    );
  }

  final _captions = <String, String>{};
  final _recognizing = <String, Future<String>>{};
  final _creditImages = <String>{};

  String? _preparedText(TapPicturePage page) {
    final book = _book;
    if (book == null || book.coursePages.isEmpty) return null;
    final i = book.pages.indexOf(page);
    return i < 0 ? null : book.coursePages[i];
  }

  bool _isCreditsPage(TapPicturePage page) {
    final prepared = _preparedText(page);
    if (prepared != null && prepared.isNotEmpty) return false;
    return page.isCreditsPage || _creditImages.contains(page.imageUrl);
  }

  String _passage(TapPicturePage page, String en) {
    if (en.isEmpty || _isCreditsPage(page)) return '';
    return companionPageText([en, page.zhText].join('\n'), title: _book?.title ?? '');
  }

  String _pageText(TapPicturePage page) {
    if (_isCreditsPage(page)) return '';
    final String? prepared = _preparedText(page);
    if (prepared != null && prepared.isNotEmpty) return prepared;
    final String en = _captions[page.imageUrl] ?? page.enText.trim();
    if (en.isNotEmpty) return en;
    return companionBookText(
      TapKaraokeClock.captionTokens(page).join(' '),
      title: _book?.title ?? '',
    );
  }

  String get _pageEnText {
    final page = _currentPage;
    return page == null ? '' : _pageText(page);
  }

  Future<String> _recognizePage(String url) async {
    try {
      final file = await TapPageImageCache.fileFor(url);
      if (!mounted || file == null) return '';
      final reader = TextRecognizer(script: TextRecognitionScript.latin);
      try {
        final result = await reader.processImage(InputImage.fromFilePath(file.path));
        final lines = result.blocks.expand((block) => block.lines.map((line) => line.text));
        final String title = _book?.title ?? '';
        final String caption = bookCaption(lines, title: title);
        if (mounted && caption.isNotEmpty) {
          setState(() => _captions[url] = caption);
        } else if (mounted && companionIsCreditsPage(lines.join('\n'), title: title)) {
          setState(() => _creditImages.add(url));
        }
        return caption;
      } finally {
        await reader.close();
      }
    } catch (_) {
      return '';
    } finally {
      _recognizing.remove(url);
    }
  }

  Future<String> _lessonText(TapPicturePage page, {bool quiet = false}) async {
    if (_isCreditsPage(page)) return '';
    final String text = _pageText(page);
    if (usablePageText(text)) return text;
    final messenger = quiet ? null : ScaffoldMessenger.maybeOf(context);
    final notice = messenger?.showSnackBar(const SnackBar(
      content: Text('正在识别本页英文…'),
      duration: Duration(seconds: 2),
    ));
    final url = page.imageUrl;
    final result = url.isEmpty
        ? ''
        : await _recognizing.putIfAbsent(url, () => _recognizePage(url));
    if (mounted && messenger != null) {
      notice?.close();
      if (result.isEmpty && !_isCreditsPage(page) && identical(page, _currentPage)) {
        messenger.showSnackBar(
          const SnackBar(content: Text('没能读出本页英文，请换一页或重试。')),
        );
      }
    }
    return result;
  }

  CompanionBook _companionBook(TapPictureBookMedia book) => CompanionBook(
    index: _pageIndex,
    length: book.pages.length,
    isCreditsPage: (index) => _isCreditsPage(book.pages[index]),
    pageAt: (index) {
      final page = book.pages[index];
      return CompanionPage(
        title: book.title,
        number: page.index,
        total: book.pages.length,
        words: page.isCreditsPage ? const [] : page.words,
        imageUrl: page.imageUrl,
      );
    },
    textAt: (index) async {
      final page = book.pages[index];
      final english = await _lessonText(page, quiet: true);
      return _passage(page, english);
    },
    onPageChanged: (index) {
      if (!mounted || !identical(book, _book) || _pageIndex == index) return;
      // Reuse the reader's page handler to sync progress, audio and captions.
      if (_pageController.hasClients) _pageController.jumpToPage(index);
    },
  );

  void _syncCompanionFocus(TapPicturePage page) {
    if (!ref.read(companionBallEnabledProvider)) return;
    final ImmersiveTutorLaunchContext launch = _companionLaunchForPage(page);
    ref.read(companionBallProvider.notifier).rememberFocus(
          materialType: 'tapbook',
          materialId: widget.bookId,
          title: _book?.title ?? '',
          excerpt: launch.contextExcerpt,
        );
  }

  Future<void> _openCompanionAsk() async {
    final TapPicturePage? page = _currentPage;
    final TapPictureBookMedia? book = _book;
    if (page == null || book == null) return;
    await _player.pause();
    if (!mounted) return;
    if (!ref.read(authSessionProvider).isLoggedIn) {
      await openImmersiveTutorOrGrammar(
        context,
        ref,
        launch: _companionLaunchForPage(page),
        episodeId: 'tapbook:${widget.bookId}',
        asSheet: true,
      );
      return;
    }
    final String en = await _lessonText(page, quiet: page.imageUrl.isNotEmpty);
    if (!mounted || !identical(page, _currentPage)) return;
    if (en.isEmpty && page.imageUrl.isEmpty && !_isCreditsPage(page)) return;
    await _openPagePractice(book, page, _passage(page, en), conversation: true);
  }

  Future<void> _openGuidedLesson() async {
    final TapPictureBookMedia? book = _book;
    final TapPicturePage? page = _currentPage;
    if (book == null || page == null) return;
    await _player.pause();
    if (!mounted) return;
    final course = book.preparedCourse;
    final choice = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: TutorDurationPicker(),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Row(children: [
                Expanded(child: Text('讲解方式')),
                Flexible(flex: 3, child: FittedBox(
                  fit: BoxFit.scaleDown, child: CoachExplainStyleSwitch(),
                )),
              ]),
            ),
            if (course != null)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                decoration: BoxDecoration(
                  color: Theme.of(sheet).colorScheme.primaryContainer.withValues(alpha: .42),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Icon(Icons.fact_check_outlined, size: 18,
                      color: Theme.of(sheet).colorScheme.primary),
                    const SizedBox(width: 7),
                    Text(switch (course.genre) {
                      'sequence' => '整本教案 · 按顺序说步骤',
                      'biography' => '整本教案 · 人物与经历',
                      'story' => '整本教案 · 故事精读',
                      _ => '整本教案 · 找线索讲事实',
                    }, style: Theme.of(sheet).textTheme.titleSmall),
                  ]),
                  const SizedBox(height: 7),
                  Text(course.goals(chineseTeacher: true).first,
                    style: const TextStyle(height: 1.45)),
                  const SizedBox(height: 6),
                  Text(course.keywords.take(4).join('   ·   '),
                    maxLines: 2, overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600,
                      color: Theme.of(sheet).colorScheme.primary)),
                ]),
              ),
            ListTile(
              leading: CircleAvatar(
                backgroundColor: Theme.of(sheet).colorScheme.primaryContainer,
                child: const Icon(Icons.auto_stories_rounded),
              ),
              title: const Text('整本伴读', style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(course == null
                  ? '读故事、练词句、随堂小测，自动续课'
                  : '按时长选题，读原句、练表达、做小测，自动续课'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.pop(sheet, 'book'),
            ),
            ListTile(
              leading: const Icon(Icons.forum_outlined),
              title: const Text('和老师一起读'),
              subtitle: const Text('随时提问、说想法，老师接着聊，不打分'),
              onTap: () => Navigator.pop(sheet, 'chat'),
            ),
            ListTile(
              leading: const Icon(Icons.record_voice_over_outlined),
              title: const Text('数字人精讲'),
              subtitle: const Text('听讲解、跟读、做练习'),
              onTap: () => Navigator.pop(sheet, 'guide'),
            ),
          ]),
        ),
      ),
    );
    if (!mounted || choice == null || !identical(page, _currentPage)) return;
    final bool chineseTeacher = ref.read(coachExplainStyleProvider).speaksChinese;
    if (choice == 'book') {
      final pages = course != null ? book.coursePages : [
        for (final p in book.pages)
          companionBookText(_pageText(p), title: book.title),
      ];
      final minutes = ref.read(tutorMinutesProvider);
      final source = _companionBook(book);
      await Navigator.of(context).push<void>(MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/companion/book-lesson'),
        builder: (_) => TimedTutorRoom(child: BookLessonRoom(
          id: widget.bookId, level: book.level, title: book.title,
          pages: pages, book: source, chineseTeacher: chineseTeacher,
          preparedCourse: course, minutes: minutes,
        )),
      ));
      return;
    }
    final bool pictureChat = choice == 'chat' && page.imageUrl.isNotEmpty;
    final String en = await _lessonText(page, quiet: pictureChat);
    if (!mounted || !identical(page, _currentPage)) return;
    if (_isCreditsPage(page)) {
      await _openPagePractice(book, page, '', conversation: choice == 'chat');
      return;
    }
    if (en.isEmpty && !pictureChat) return;
    final String excerpt = _passage(page, en);
    final String clipped = excerpt.length > 1200
        ? '${excerpt.substring(0, 1200)}…'
        : excerpt;
    if (choice == 'chat' || !canTeachBookText(en)) {
      if (choice != 'chat') {
        _toast('本页可靠文字太少，先和老师看图聊一聊。');
      }
      await _openPagePractice(book, page, usablePageText(en) ? excerpt : '', conversation: true);
      return;
    }
    await showGuidedLessonLayer(
      context,
      materialType: 'tapbook',
      materialId: widget.bookId,
      extraContext:
          '${chineseTeacher ? "用中文讲解和提问，只有跟读示范和口语专项对练用英语。" : "用简短的英语讲解和提问。"}'
          '绘本精讲《${book.title}》第 ${page.index} 页。\n'
          '只把以下本页英文当作事实。跟读原句必须逐字摘自本页。不要从标题猜图，不拼凑残缺词，不把举例称为原文。'
          '每次只教一个要点，短句示范，等孩子回答。不要罗列语法术语。只问一个能从原文找到线索的问题，最后用生活例子收尾。\n'
          '$clipped',
      words: en.split(RegExp(r'[^A-Za-z]+'))
          .where((String t) => RegExp(r'[A-Za-z]').hasMatch(t))
          .take(12)
          .toList(growable: false),
    );
  }

  Future<void> _openPagePractice(
    TapPictureBookMedia book,
    TapPicturePage page,
    String text, {
    bool conversation = false,
  }) => openCompanionPractice(
    context,
    widget.bookId,
    '${book.title} · 第 ${page.index} 页',
    text,
    type: 'tapbook',
    chineseTeacher: ref.read(coachExplainStyleProvider).speaksChinese,
    conversation: conversation,
    level: book.level,
    book: _companionBook(book),
    page: CompanionPage(
      title: book.title,
      number: page.index,
      total: book.pages.length,
      imageUrl: page.imageUrl,
    ),
  );

  Future<void> _shadowPageOrWord({String? word}) async {
    final String text = (word ?? _pageEnText).trim();
    if (text.isEmpty || !mounted) return;
    await _pauseForStudy();
    if (!mounted) return;
    await showPronunciationAssessmentDialog(
      context,
      target: PronunciationAssessmentTarget.wordOnly(text),
      readingPractice: true,
      episodeId: 'tapbook:${widget.bookId}',
    );
  }

  void _toast(
    String message, {
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    if (!mounted) return;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: TextStyle(color: AppDesignTokens.textPrimary),
        ),
        backgroundColor: AppDesignTokens.appWhite,
        action: actionLabel == null || onAction == null
            ? null
            : SnackBarAction(
                label: actionLabel,
                textColor: AppDesignTokens.navAccent,
                onPressed: onAction,
              ),
      ),
    );
  }

  Future<void> _collectWord(String rawWord, {String? meaningZh}) async {
    final TapPicturePage? page = _currentPage;
    final TapPictureBookMedia? book = _book;
    final String word = rawWord.trim();
    if (page == null || book == null || word.isEmpty) return;
    await _pauseForStudy();
    if (_isWordFavorited(word)) {
      _toast(
        '已在词书：$word',
        actionLabel: '查看',
        onAction: () {
          unawaited(showVocabPreviewSheet(context, word: word));
        },
      );
      return;
    }
    final String sentence = _pageEnText;
    final bool ok = ref.read(wordBookProvider.notifier).addFavoriteWord(
          rawWord: word,
          episodeId: 'tapbook:${widget.bookId}',
          course: '绘本 · ${book.title}',
          episode: '第 ${page.index} 页',
          time: 'p${page.index}',
          lineKey: 'tapbook:${widget.bookId}:p${page.index}:$word',
          sentence: sentence,
          chinese: (meaningZh ?? page.zhText).trim(),
        );
    if (!ok) {
      _toast('无法收藏「$word」');
      return;
    }
    ref.read(wordBookProvider.notifier).enrollForReview(word);
    ref.read(learningActivityProvider.notifier).recordWordSaved();
    if (!mounted) return;
    setState(() {});
    _toast(
      '已收藏并进入复习：$word',
      actionLabel: '查看',
      onAction: () {
        unawaited(showVocabPreviewSheet(context, word: word));
      },
    );
  }

  Future<void> _collectSentence() async {
    final TapPicturePage? page = _currentPage;
    final TapPictureBookMedia? book = _book;
    final String sentence = _pageEnText;
    if (page == null || book == null || sentence.isEmpty) return;
    await _pauseForStudy();
    if (_isSentenceFavorited(sentence)) {
      _toast('本句已在词书');
      return;
    }
    final bool ok = ref.read(wordBookProvider.notifier).addFavoriteWord(
          rawWord: sentence,
          episodeId: 'tapbook:${widget.bookId}',
          course: '绘本 · ${book.title}',
          episode: '第 ${page.index} 页',
          time: 'p${page.index}',
          lineKey: 'tapbook:${widget.bookId}:p${page.index}:sentence',
          sentence: sentence,
          chinese: page.zhText.trim(),
          cardKind: VocabCardKind.pattern,
        );
    if (!ok) {
      _toast('无法收藏本页句子');
      return;
    }
    ref.read(wordBookProvider.notifier).enrollForReview(sentence);
    ref.read(learningActivityProvider.notifier).recordSentenceSaved();
    if (!mounted) return;
    setState(() {});
    _toast('已收藏句子并进入复习');
  }

  Future<void> _askAboutSelectedWord() async {
    final TapPicturePage? page = _currentPage;
    if (page == null || _actionWord.isEmpty) return;
    await _pauseForStudy();
    if (!mounted) return;
    final ImmersiveTutorLaunchContext launch =
        ImmersiveTutorLaunchContext.fromTapBook(
      bookId: widget.bookId,
      excerpt: _actionWord,
      passage: _pageEnText,
      chinese: _actionMeaning.isNotEmpty ? _actionMeaning : page.zhText,
      pageIndex: page.index,
    );
    await openImmersiveTutorOrGrammar(
      context,
      ref,
      launch: launch,
      episodeId: 'tapbook:${widget.bookId}',
      asSheet: true,
    );
  }

  Future<void> _openExportSheet() async {
    final TapPictureBookMedia? book = _book;
    if (book == null || book.pages.isEmpty) return;
    await _pauseForStudy();
    if (!mounted) return;
    await showTapPictureBookExportSheet(context: context, book: book);
  }

  Future<void> _openStudySheet() async {
    final TapPicturePage? page = _currentPage;
    if (page == null) return;
    final String activeWord = _activeHotspotWord?.text.trim() ?? '';
    final String? action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppDesignTokens.appWhite,
      showDragHandle: true,
      builder: (BuildContext ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  '本页学习',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppDesignTokens.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                ListTile(
                  leading: Icon(
                    Icons.auto_awesome,
                    color: AppDesignTokens.navAccent,
                  ),
                  title: Text(
                    '数字人精讲',
                    style: TextStyle(color: AppDesignTokens.textPrimary),
                  ),
                  subtitle: Text(
                    '伴读课 · 讲解→跟读→提问',
                    style: TextStyle(color: AppDesignTokens.textSecondary),
                  ),
                  onTap: () => Navigator.pop(ctx, 'guided'),
                ),
                ListTile(
                  leading: Icon(
                    Icons.psychology_alt_rounded,
                    color: AppDesignTokens.primaryBlue,
                  ),
                  title: Text(
                    '随时问伴读',
                    style: TextStyle(color: AppDesignTokens.textPrimary),
                  ),
                  onTap: () => Navigator.pop(ctx, 'tutor'),
                ),
                ListTile(
                  leading: Icon(
                    Icons.mic_rounded,
                    color: AppDesignTokens.brandGreen,
                  ),
                  title: Text(
                    '跟读打分（本页）',
                    style: TextStyle(color: AppDesignTokens.textPrimary),
                  ),
                  onTap: () => Navigator.pop(ctx, 'shadow_page'),
                ),
                if (activeWord.isNotEmpty)
                  ListTile(
                    leading: Icon(
                      Icons.record_voice_over_rounded,
                      color: AppDesignTokens.brandGreen,
                    ),
                    title: Text(
                      '跟读打分（$activeWord）',
                      style: TextStyle(color: AppDesignTokens.textPrimary),
                    ),
                    onTap: () => Navigator.pop(ctx, 'shadow_word'),
                  ),
                ListTile(
                  leading: Icon(
                    Icons.bookmark_add_outlined,
                    color: AppDesignTokens.orange,
                  ),
                  title: Text(
                    '收藏本页句子 → 复习',
                    style: TextStyle(color: AppDesignTokens.textPrimary),
                  ),
                  onTap: () => Navigator.pop(ctx, 'collect_sentence'),
                ),
                if (activeWord.isNotEmpty)
                  ListTile(
                    leading: Icon(
                      Icons.star_outline_rounded,
                      color: AppDesignTokens.orange,
                    ),
                    title: Text(
                      '收藏单词 $activeWord → 复习',
                      style: TextStyle(color: AppDesignTokens.textPrimary),
                    ),
                    onTap: () => Navigator.pop(ctx, 'collect_word'),
                  ),
              ],
            ),
          ),
        );
      },
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'guided':
        await _openGuidedLesson();
        break;
      case 'tutor':
        await _openCompanionAsk();
        break;
      case 'shadow_page':
        await _shadowPageOrWord();
        break;
      case 'shadow_word':
        await _shadowPageOrWord(word: activeWord);
        break;
      case 'collect_sentence':
        await _collectSentence();
        break;
      case 'collect_word':
        await _collectWord(
          activeWord,
          meaningZh: _activeHotspotWord?.meaningZh,
        );
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppDesignTokens.softWhite,
      appBar: AppBar(
        leading: secondaryBackLeading(context),
        backgroundColor: AppDesignTokens.appWhite,
        foregroundColor: AppDesignTokens.textPrimary,
        titleSpacing: 0,
        title: Row(
          children: <Widget>[
            if (widget.coverTag != null && widget.cover != null)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: SizedBox(
                  width: 28, height: 38,
                  child: LearningHero(
                    tag: widget.coverTag!,
                    child: FittedBox(
                      child: SizedBox(width: 100, height: 136, child: widget.cover),
                    ),
                  ),
                ),
              ),
            Expanded(child: Text(
              (_book?.title.isNotEmpty ?? false) ? _book!.title : '互动点读',
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: AppDesignTokens.textPrimary),
            )),
          ],
        ),
        actions: <Widget>[
          IconButton(tooltip: '本页语块', icon: const Icon(Icons.extension_outlined),
            onPressed: _currentPage == null ? null : () async {
              final page = _currentPage!;
              await _pauseForStudy();
              final text = await _lessonText(page);
              if (!mounted || text.isEmpty || !identical(page, _currentPage)) return;
              await openChunkStudio(context, sentence: text, fromPage: true);
            }),
          IconButton(tooltip: '本页外教课', icon: const Icon(Icons.school_outlined),
            onPressed: _currentPage == null ? null : () async {
              final page = _currentPage!;
              final text = await _lessonText(page);
              if (!mounted || !identical(page, _currentPage)) return;
              if (text.isEmpty && !_isCreditsPage(page)) return;
              final book = _book;
              if (book == null) return;
              await _pauseForStudy();
              if (mounted && identical(page, _currentPage)) {
                await _openPagePractice(book, page, _passage(page, text), conversation: true);
              }
            }),
          TextButton(
            onPressed: _book == null || _book!.pages.isEmpty
                ? null
                : () => unawaited(_openExportSheet()),
            child: Text(
              '导出',
              style: TextStyle(
                color: AppDesignTokens.navAccent,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          IconButton(
            tooltip: '数字人精讲',
            onPressed: _book == null || _book!.pages.isEmpty
                ? null
                : () => unawaited(_openGuidedLesson()),
            icon: Icon(
              Icons.auto_awesome,
              color: AppDesignTokens.navAccent,
            ),
          ),
          IconButton(
            tooltip: '随时问伴读',
            onPressed: _book == null || _book!.pages.isEmpty
                ? null
                : () => unawaited(_openCompanionAsk()),
            icon: Icon(
              Icons.psychology_alt_rounded,
              color: AppDesignTokens.primaryBlue,
            ),
          ),
          IconButton(
            tooltip: '本页学习',
            onPressed: _book == null || _book!.pages.isEmpty
                ? null
                : () => unawaited(_openStudySheet()),
            icon: Icon(
              Icons.more_horiz_rounded,
              color: AppDesignTokens.textSecondary,
            ),
          ),
        ],
      ),
      body: _buildBody(),
    );
  }

  TapPicturePage? _indexedPage;
  ChunkLibrary? _indexedLibrary;
  Map<int, ChunkHit> _marks = {};

  Future<void> _tapScene(TapPicturePage page, int index, String title) async {
    final hit = _marks[index];
    if (hit == null) return _playCaptionWord(page, index);
    final resume = _playing && _audioKind == _TapAudioKind.englishPage;
    final original = _pageIndex;
    await _pauseForStudy();
    if (!mounted || original != _pageIndex) return;
    final offset = _position;
    await openSceneCard(context, hit.senses,
        sentence: TapKaraokeClock.captionTokens(page).join(' '),
        origin: '$title · 第 ${original + 1} 页',
        book: widget.bookId, page: original);
    if (mounted && resume && original == _pageIndex &&
        (_position - offset).abs().inMilliseconds < 250 &&
        ModalRoute.of(context)?.isCurrent == true) {
      await _player.play();
    }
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
    final library = ref.watch(chunkLibraryProvider);
    if (!identical(_indexedPage, current) || !identical(_indexedLibrary, library)) {
      _indexedPage = current;
      _indexedLibrary = library;
      _marks = sceneMarks(TapKaraokeClock.captionTokens(current), library);
    }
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
                  _mode = TapPlaybackMode.page;
                  unawaited(
                    TapbookProgressStore.savePlaybackMode(TapPlaybackMode.page),
                  );
                }
                unawaited(_player.stop());
              }
              _resetZoom();
              setState(() {
                _pageIndex = i;
                _karaokeIndex = -1;
                _segmentIndex = 0;
                _activeHotspotWord = null;
                _actionWord = '';
                _actionMeaning = '';
                _actionTokenIndex = null;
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
              _syncCompanionFocus(page);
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
              return BookFlipPage(
                controller: _pageController,
                index: index,
                child: _PageCanvas(
                  page: page,
                  activeWord: index == _pageIndex ? _activeHotspotWord : null,
                  hotspotMode: _hotspotOutlines || _pointRead,
                  zoomController: _zoomController,
                  onZoomInteraction: _onZoomInteraction,
                  onZoomScale: _applyZoomScale,
                  onTapAt: (Offset local, Size size) =>
                      _onPageTap(page, local, size),
                ),
              );
            },
          ),
        ),
        _CaptionBar(
          recoveredText: book.missingCaption(_pageIndex) ?? _captions[current.imageUrl],
          page: current,
          karaokeIndex: _karaokeIndex,
          segmentIndex: _segmentIndex,
          segments: TapKaraokeClock.captionSegments(current),
          playing: _playing &&
              (_audioKind == _TapAudioKind.englishPage ||
                  _audioKind == _TapAudioKind.chinesePage),
          mode: _mode,
          position: _position,
          duration: _duration,
          actionWord: _actionWord,
          actionWordFavorited:
              _actionWord.isNotEmpty && _isWordFavorited(_actionWord),
          sentenceFavorited: _isSentenceFavorited(_pageEnText),
          favoritedTokens: <int>{
            for (int i = 0;
                i < TapKaraokeClock.captionTokens(current).length;
                i++)
              if (_isWordFavorited(TapKaraokeClock.captionTokens(current)[i]))
                i,
          },
          selectedTokenIndex: _actionTokenIndex,
          onTogglePlay: () => unawaited(_togglePagePlayback(current)),
          onSelectMode: (TapPlaybackMode m) => unawaited(_setMode(m)),
          onSeek: (double v) => unawaited(_seekPlayback(v)),
          marked: _marks.keys.toSet(),
          onLongWord: (i) => unawaited(_playCaptionWord(current, i)),
          onTapWord: (i) => unawaited(_tapScene(current, i, book.title)),
          onPrevSegment: () => unawaited(_seekSegment(-1)),
          onNextSegment: () => unawaited(_seekSegment(1)),
          onOpenFullText: () => unawaited(_openFullText()),
          onShadowPage: () => unawaited(_shadowPageOrWord()),
          onShadowWord: () => unawaited(
            _shadowPageOrWord(word: _actionWord),
          ),
          onCollectWord: () => unawaited(
            _collectWord(_actionWord, meaningZh: _actionMeaning),
          ),
          onAskWord: () => unawaited(_askAboutSelectedWord()),
          onCollectSentence: () => unawaited(_collectSentence()),
          onDismissAction: () => setState(() {
            _actionWord = '';
            _actionMeaning = '';
            _actionTokenIndex = null;
          }),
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
                      : (_pointRead
                          ? '手工点读 · 第 ${current.index} / ${book.pages.length} 页'
                          : '第 ${current.index} / ${book.pages.length} 页'),
                  style: TextStyle(
                    color: (_playAll || _pointRead)
                        ? AppDesignTokens.navAccent
                        : AppDesignTokens.textSecondary,
                    fontSize: 13,
                    fontWeight: (_playAll || _pointRead)
                        ? FontWeight.w600
                        : FontWeight.w400,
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
    required this.onZoomScale,
    required this.onTapAt,
  });

  final TapPicturePage page;
  final TapPictureWord? activeWord;
  final bool hotspotMode;
  final TransformationController zoomController;
  final GestureScaleUpdateCallback onZoomInteraction;
  final ValueChanged<double> onZoomScale;
  final void Function(Offset local, Size frameSize) onTapAt;

  @override
  State<_PageCanvas> createState() => _PageCanvasState();
}

class _PageCanvasState extends State<_PageCanvas> {
  /// width / height of the decoded page image; null until resolved.
  double? _imageAspect;

  @override
  void didUpdateWidget(covariant _PageCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.page.imageUrl != widget.page.imageUrl) _imageAspect = null;
  }

  void _updateImageAspect(double aspect) {
    if (_imageAspect != aspect) setState(() => _imageAspect = aspect);
  }

  /// 缩放按钮组：PDF 阅读器式的 − / 百分比 / ＋，不抢点词手势。
  Widget _zoomPad() {
    return ValueListenableBuilder<Matrix4>(
      valueListenable: widget.zoomController,
      builder: (BuildContext context, Matrix4 matrix, Widget? _) {
        final double scale = matrix.getMaxScaleOnAxis();
        final bool zoomed = scale > 1.05;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _zoomButton(
              icon: Icons.remove_rounded,
              onTap: scale > 0.95 ? () => _zoomStep(1 / 1.4) : null,
            ),
            Container(
              constraints: const BoxConstraints(minWidth: 44),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
              decoration: BoxDecoration(
                color: AppDesignTokens.appWhite.withValues(alpha: 0.92),
                border: Border.all(color: AppDesignTokens.borderGray),
              ),
              child: Text(
                '${(scale * 100).round()}%',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: zoomed
                      ? AppDesignTokens.navAccent
                      : AppDesignTokens.textSecondary,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            _zoomButton(
              icon: Icons.add_rounded,
              onTap: scale < 5.6 ? () => _zoomStep(1.4) : null,
            ),
          ],
        );
      },
    );
  }

  Widget _zoomButton({required IconData icon, required VoidCallback? onTap}) {
    final bool enabled = onTap != null;
    return Material(
      color: AppDesignTokens.appWhite.withValues(alpha: 0.92),
      child: InkWell(
        onTap: onTap,
        child: Container(
          width: 30,
          height: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            border: Border.all(color: AppDesignTokens.borderGray),
          ),
          child: Icon(
            icon,
            size: 16,
            color: enabled
                ? AppDesignTokens.textPrimary
                : AppDesignTokens.textSecondary,
          ),
        ),
      ),
    );
  }

  void _zoomStep(double factor) {
    final double current = widget.zoomController.value.getMaxScaleOnAxis();
    final double target = (current * factor).clamp(0.9, 6.0);
    if ((target - current).abs() < 0.005) return;
    widget.zoomController.value = Matrix4.identity()..scale(target);
    widget.onZoomScale(target);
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
                  minScale: 0.9,
                  maxScale: 6.0,
                  panEnabled: true,
                  scaleEnabled: true,
                  onInteractionUpdate: (ScaleUpdateDetails details) {
                    widget.onZoomInteraction(details);
                    widget.onZoomScale(
                      widget.zoomController.value.getMaxScaleOnAxis(),
                    );
                  },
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
                              ? TapPageImage(
                                  url: widget.page.imageUrl,
                                  onAspect: _updateImageAspect,
                                  // Canvas matches image aspect → fill maps OCR 1:1.
                                  fit: BoxFit.fill,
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
                          right: 8,
                          top: 8,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: <Widget>[
                              Container(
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
                              const SizedBox(height: 6),
                              _zoomPad(),
                            ],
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
  final String? recoveredText;
  const _CaptionBar({
    required this.recoveredText,
    required this.page,
    required this.karaokeIndex,
    required this.segmentIndex,
    required this.segments,
    required this.playing,
    required this.mode,
    required this.position,
    required this.duration,
    required this.actionWord,
    required this.actionWordFavorited,
    required this.sentenceFavorited,
    required this.favoritedTokens,
    required this.selectedTokenIndex,
    required this.onTogglePlay,
    required this.onSelectMode,
    required this.onSeek,
    required this.onTapWord,
    required this.marked,
    required this.onLongWord,
    required this.onPrevSegment,
    required this.onNextSegment,
    required this.onOpenFullText,
    required this.onShadowPage,
    required this.onShadowWord,
    required this.onCollectWord,
    required this.onAskWord,
    required this.onCollectSentence,
    required this.onDismissAction,
    required this.onResetZoom,
  });

  final TapPicturePage page;
  final int karaokeIndex;
  final int segmentIndex;
  final List<TapCaptionSegment> segments;
  final bool playing;
  final TapPlaybackMode mode;
  final Duration position;
  final Duration duration;
  final String actionWord;
  final bool actionWordFavorited;
  final bool sentenceFavorited;
  final Set<int> favoritedTokens;
  final int? selectedTokenIndex;
  final VoidCallback onTogglePlay;
  final ValueChanged<TapPlaybackMode> onSelectMode;
  final ValueChanged<double> onSeek;
  final ValueChanged<int> onTapWord, onLongWord;
  final Set<int> marked;
  final VoidCallback onPrevSegment;
  final VoidCallback onNextSegment;
  final VoidCallback onOpenFullText;
  final VoidCallback onShadowPage;
  final VoidCallback onShadowWord;
  final VoidCallback onCollectWord;
  final VoidCallback onAskWord;
  final VoidCallback onCollectSentence;
  final VoidCallback onDismissAction;
  final VoidCallback onResetZoom;

  String _fmt(Duration d) {
    final int total = d.inSeconds.clamp(0, 35999);
    final int m = total ~/ 60;
    final int s = total % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  Widget _modeChip(TapPlaybackMode value) {
    final bool selected = mode == value;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        label: Text(value.shortLabel),
        selected: selected,
        onSelected: (_) => onSelectMode(value),
        selectedColor: AppDesignTokens.navAccentSoft,
        labelStyle: TextStyle(
          color: selected
              ? AppDesignTokens.navAccent
              : AppDesignTokens.textSecondary,
          fontSize: 11,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
        ),
        side: BorderSide(
          color: selected
              ? AppDesignTokens.navAccent
              : AppDesignTokens.borderGray,
        ),
        backgroundColor: AppDesignTokens.appWhite,
        visualDensity: const VisualDensity(horizontal: -4, vertical: -4),
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    );
  }

  Widget _actionPill({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: AppDesignTokens.softGray,
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(icon, size: 16, color: color),
                const SizedBox(width: 4),
                Text(
                  label,
                  style: TextStyle(
                    color: AppDesignTokens.textPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 播放器式小按钮：图标 + 可选文字，高度压到 32。
  Widget _barButton({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback? onTap,
    bool filled = false,
  }) {
    final bool enabled = onTap != null;
    final Color tone = enabled ? color : AppDesignTokens.textSecondary;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Material(
        color: filled ? tone.withValues(alpha: 0.12) : Colors.transparent,
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(icon, size: 17, color: tone),
                if (label.isNotEmpty) ...<Widget>[
                  const SizedBox(width: 3),
                  Text(
                    label,
                    style: TextStyle(
                      color: tone,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<String> tokens = TapKaraokeClock.captionTokens(page);
    final TapCaptionSegment? segment = segments.isEmpty
        ? null
        : segments[segmentIndex.clamp(0, segments.length - 1)];
    final int from = segment?.startToken ?? 0;
    final int to = segment?.endToken ?? tokens.length;
    final String zh = segment == null
        ? page.zhText.trim()
        : TapKaraokeClock.zhForSegment(
            page.zhText,
            segmentIndex,
            segments.length,
          );
    final bool hasAudio = TapBookPlayAll.pageHasSentenceAudio(page);
    final bool hasAction = actionWord.trim().isNotEmpty;
    final double progress = duration.inMilliseconds <= 0
        ? 0
        : (position.inMilliseconds / duration.inMilliseconds)
            .clamp(0.0, 1.0);
    final bool canPrev = segmentIndex > 0;
    final bool canNext = segments.isNotEmpty && segmentIndex < segments.length - 1;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        border: Border(top: BorderSide(color: AppDesignTokens.borderGray)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          // ① 进度条 —— 与视频播放一致：播放键在最左，时间在两端
          Row(
            children: <Widget>[
              IconButton(
                tooltip: playing ? '暂停' : '播放本页',
                onPressed: hasAudio || playing ? onTogglePlay : null,
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  playing
                      ? Icons.pause_circle_filled_rounded
                      : Icons.play_circle_fill_rounded,
                  color: hasAudio || playing
                      ? AppDesignTokens.navAccent
                      : AppDesignTokens.textSecondary,
                  size: 32,
                ),
              ),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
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
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Row(
                        children: <Widget>[
                          Text(
                            _fmt(position),
                            style: TextStyle(
                              color: AppDesignTokens.textSecondary,
                              fontSize: 10,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            _fmt(duration),
                            style: TextStyle(
                              color: AppDesignTokens.textSecondary,
                              fontSize: 10,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '重置缩放',
                onPressed: onResetZoom,
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  Icons.zoom_out_map_rounded,
                  size: 20,
                  color: AppDesignTokens.textSecondary,
                ),
              ),
            ],
          ),
          // ② 当前这一句 —— 只显示正在读的句子，不再把整页英文铺开
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(top: 2),
            padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
            decoration: BoxDecoration(
              color: AppDesignTokens.softGray,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 92),
                  child: SingleChildScrollView(
                    child: recoveredText!=null ? Text(recoveredText!,style:TextStyle(color:AppDesignTokens.textPrimary,fontSize:16)) : tokens.isNotEmpty
                        ? Wrap(
                            spacing: 2,
                            runSpacing: 3,
                            children: <Widget>[
                              for (int i = from;
                                  i < to && i < tokens.length;
                                  i++)
                                if (i >= 0)
                                  _KaraokeWordChip(
                                    text: tokens[i],
                                    highlighted: karaokeIndex == i,
                                    selected: selectedTokenIndex == i ||
                                        (hasAction &&
                                            normalizeLexeme(tokens[i]) ==
                                                normalizeLexeme(actionWord)),
                                    favorited: favoritedTokens.contains(i),
                                    onTap: () => onTapWord(i),
                                    onLongPress: marked.contains(i) ? () => onLongWord(i) : null,
                                  ),
                            ],
                          )
                        : Text(
                            page.enText.isNotEmpty ? page.enText : '本页暂无英文',
                            style: TextStyle(
                              color: AppDesignTokens.textPrimary,
                              fontSize: 15,
                              height: 1.35,
                            ),
                          ),
                  ),
                ),
                if (zh.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 4),
                  Text(
                    zh,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppDesignTokens.textSecondary,
                      fontSize: 12.5,
                      height: 1.35,
                    ),
                  ),
                ],
              ],
            ),
          ),
          // ③ 句导航 + 收藏 + 跟读 + 全文 + 模式
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: <Widget>[
                _barButton(
                  icon: Icons.chevron_left_rounded,
                  label: '',
                  color: AppDesignTokens.textPrimary,
                  onTap: canPrev ? onPrevSegment : null,
                ),
                if (segments.length > 1)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Text(
                      '${segmentIndex + 1}/${segments.length}',
                      style: TextStyle(
                        color: AppDesignTokens.textSecondary,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                _barButton(
                  icon: Icons.chevron_right_rounded,
                  label: '',
                  color: AppDesignTokens.textPrimary,
                  onTap: canNext ? onNextSegment : null,
                ),
                _barButton(
                  icon: sentenceFavorited
                      ? Icons.star_rounded
                      : Icons.star_outline_rounded,
                  label: sentenceFavorited ? '已收藏' : '收藏本句',
                  color: sentenceFavorited
                      ? AppDesignTokens.orange
                      : AppDesignTokens.textPrimary,
                  onTap: page.enText.trim().isEmpty && tokens.isEmpty
                      ? null
                      : onCollectSentence,
                  filled: sentenceFavorited,
                ),
                _barButton(
                  icon: Icons.record_voice_over_rounded,
                  label: '跟读',
                  color: AppDesignTokens.brandGreen,
                  onTap: onShadowPage,
                ),
                _barButton(
                  icon: Icons.notes_rounded,
                  label: '全文',
                  color: AppDesignTokens.textSecondary,
                  onTap: onOpenFullText,
                ),
                const SizedBox(width: 2),
                _modeChip(TapPlaybackMode.page),
                _modeChip(TapPlaybackMode.playAll),
                _modeChip(TapPlaybackMode.pointRead),
              ],
            ),
          ),
          // ④ 选中词的动作条
          if (hasAction) ...<Widget>[
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
              decoration: BoxDecoration(
                color: AppDesignTokens.navAccentSoft,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppDesignTokens.borderGray),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          actionWord,
                          style: TextStyle(
                            color: AppDesignTokens.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: '关闭',
                        onPressed: onDismissAction,
                        visualDensity: VisualDensity.compact,
                        icon: Icon(
                          Icons.close_rounded,
                          size: 18,
                          color: AppDesignTokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: <Widget>[
                        _actionPill(
                          icon: Icons.mic_rounded,
                          label: '跟读',
                          color: AppDesignTokens.brandGreen,
                          onTap: onShadowWord,
                        ),
                        _actionPill(
                          icon: actionWordFavorited
                              ? Icons.star_rounded
                              : Icons.star_outline_rounded,
                          label: actionWordFavorited ? '已在词书' : '收藏词',
                          color: AppDesignTokens.orange,
                          onTap: onCollectWord,
                        ),
                        _actionPill(
                          icon: Icons.psychology_alt_rounded,
                          label: '问伴读',
                          color: AppDesignTokens.primaryBlue,
                          onTap: onAskWord,
                        ),
                      ],
                    ),
                  ),
                ],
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
    required this.selected,
    required this.favorited,
    required this.onTap,
    this.onLongPress,
  });

  final String text;
  final bool highlighted;
  final bool selected;
  final bool favorited;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final Color wordColor = SubtitleWordHighlightStyle.textColor(
      '绿色填充',
      highlighted: highlighted,
      fallback: AppDesignTokens.textPrimary,
    );
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
        decoration: BoxDecoration(
          color: selected ? AppDesignTokens.navAccentSoft : null,
          borderRadius: BorderRadius.circular(6),
          border: selected
              ? Border.all(color: AppDesignTokens.navAccent)
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              text,
              style: TextStyle(
                color: wordColor,
                decoration: onLongPress == null ? null : TextDecoration.underline,
                decorationColor: AppDesignTokens.navAccent,
                decorationThickness: 2,
                fontSize: 16,
                height: 1.3,
                fontWeight: (highlighted || selected || favorited)
                    ? FontWeight.w700
                    : FontWeight.w500,
              ),
            ),
            if (favorited) ...<Widget>[
              const SizedBox(width: 2),
              Icon(
                Icons.star_rounded,
                size: 12,
                color: AppDesignTokens.orange,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
