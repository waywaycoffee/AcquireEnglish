import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../sync/data/acquire_api_client.dart';
import '../domain/tap_picture_book.dart';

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
  TapPictureWord? _activeWord;
  late final PageController _pageController;
  late final Player _player;

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
    _player = Player();
    unawaited(_load());
  }

  @override
  void dispose() {
    unawaited(_player.dispose());
    _pageController.dispose();
    super.dispose();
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
      setState(() {
        _book = TapPictureBookMedia.fromJson(raw);
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$error';
      });
    }
  }

  Future<void> _playUrl(String url, {TapPictureWord? word}) async {
    if (url.isEmpty) return;
    setState(() => _activeWord = word);
    await _player.open(Media(url), play: true);
  }

  Future<void> _playSentenceKaraoke(TapPicturePage page) async {
    final String en = page.englishAudioUrl.trim();
    if (en.isNotEmpty) {
      await _playUrl(en);
      return;
    }
    final String zh = page.chineseAudioUrl.trim();
    if (zh.isNotEmpty) {
      await _playUrl(zh);
    }
  }

  Future<void> _playWord(TapPictureWord word) async {
    final String url = word.audioUrl;
    if (url.isEmpty) return;
    await _playUrl(url, word: word);
  }

  void _onPageTap(TapPicturePage page, Offset local, Size frameSize) {
    final bool hasSentence =
        page.englishAudioUrl.isNotEmpty || page.chineseAudioUrl.isNotEmpty;
    if (hasSentence) {
      unawaited(_playSentenceKaraoke(page));
      return;
    }
    final TapPictureWord? hit = TapHotspotGeometry.wordAtPoint(
      words: page.words,
      point: OffsetLike(local.dx, local.dy),
      frameWidth: frameSize.width,
      frameHeight: frameSize.height,
    );
    if (hit != null) {
      unawaited(_playWord(hit));
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: AppDesignTokens.softWhite,
      appBar: AppBar(
        backgroundColor: AppDesignTokens.appWhite,
        foregroundColor: AppDesignTokens.textPrimary,
        title: Text(
          _book?.title.isNotEmpty == true ? _book!.title : '互动点读',
          style: TextStyle(color: AppDesignTokens.textPrimary),
        ),
      ),
      body: _buildBody(scheme),
    );
  }

  Widget _buildBody(ColorScheme scheme) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            _error!,
            textAlign: TextAlign.center,
            style: TextStyle(color: AppDesignTokens.textSecondary),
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
  final TapPicturePage current = book.pages[_pageIndex.clamp(0, book.pages.length - 1)];
    return Column(
      children: <Widget>[
        Expanded(
          child: PageView.builder(
            controller: _pageController,
            itemCount: book.pages.length,
            onPageChanged: (int i) {
              setState(() {
                _pageIndex = i;
                _activeWord = null;
              });
              final TapPicturePage page = book.pages[i];
              if (page.englishAudioUrl.isNotEmpty ||
                  page.chineseAudioUrl.isNotEmpty) {
                unawaited(_playSentenceKaraoke(page));
              }
            },
            itemBuilder: (BuildContext context, int index) {
              final TapPicturePage page = book.pages[index];
              return _PageCanvas(
                page: page,
                activeWord: index == _pageIndex ? _activeWord : null,
                onTapAt: (Offset local, Size size) => _onPageTap(page, local, size),
              );
            },
          ),
        ),
        _CaptionBar(
          page: current,
          activeWord: _activeWord,
          onPlaySentence: () => unawaited(_playSentenceKaraoke(current)),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Text(
                  '第 ${current.index} / ${book.pages.length} 页',
                  style: TextStyle(
                    color: AppDesignTokens.textSecondary,
                    fontSize: 13,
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

class _PageCanvas extends StatelessWidget {
  const _PageCanvas({
    required this.page,
    required this.activeWord,
    required this.onTapAt,
  });

  final TapPicturePage page;
  final TapPictureWord? activeWord;
  final void Function(Offset local, Size frameSize) onTapAt;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Center(
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            return AspectRatio(
              aspectRatio: 3 / 4,
              child: GestureDetector(
                onTapUp: (TapUpDetails details) {
                  final RenderBox? box = context.findRenderObject() as RenderBox?;
                  if (box == null) return;
                  onTapAt(details.localPosition, box.size);
                },
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: AppDesignTokens.appWhite,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppDesignTokens.borderGray),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(11),
                        child: page.imageUrl.isNotEmpty
                            ? Image.network(
                                page.imageUrl,
                                fit: BoxFit.contain,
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
                    ),
                    if (activeWord != null)
                      Positioned.fill(
                        child: CustomPaint(
                          painter: _WordHighlightPainter(
                            word: activeWord!,
                            color: AppDesignTokens.primaryBlue
                                .withValues(alpha: 0.35),
                          ),
                        ),
                      ),
                  ],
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
    final RectLike rect = TapHotspotGeometry.targetRect(
      box: word.box,
      frameWidth: size.width,
      frameHeight: size.height,
    );
    final Paint paint = Paint()..color = color;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(rect.left, rect.top, rect.width, rect.height),
        const Radius.circular(6),
      ),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _WordHighlightPainter oldDelegate) =>
      oldDelegate.word != word;
}

class _CaptionBar extends StatelessWidget {
  const _CaptionBar({
    required this.page,
    required this.activeWord,
    required this.onPlaySentence,
  });

  final TapPicturePage page;
  final TapPictureWord? activeWord;
  final VoidCallback onPlaySentence;

  @override
  Widget build(BuildContext context) {
    final String zh = activeWord?.meaningZh.isNotEmpty == true
        ? activeWord!.meaningZh
        : page.zhText;
    final String en = activeWord?.text.isNotEmpty == true
        ? activeWord!.text
        : page.enText;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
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
              Text(
                '整句朗读',
                style: TextStyle(
                  color: AppDesignTokens.textSecondary,
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                ),
              ),
              const Spacer(),
              IconButton(
                tooltip: '朗读本页',
                onPressed: onPlaySentence,
                icon: Icon(
                  Icons.record_voice_over_outlined,
                  color: AppDesignTokens.navAccent,
                ),
              ),
            ],
          ),
          if (en.isNotEmpty)
            Text(
              en,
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