import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 一帧在 atlas 里的位置。
class WordGuardFxFrame {
  const WordGuardFxFrame(this.page, this.src);

  final int page;
  final ui.Rect src;
}

/// 一条动画序列（帧 + 帧率 + 单帧逻辑尺寸）。
class WordGuardFxAnim {
  const WordGuardFxAnim({
    required this.name,
    required this.fps,
    required this.frames,
    required this.frameSize,
  });

  final String name;
  final double fps;
  final List<WordGuardFxFrame> frames;
  final ui.Size frameSize;

  Duration get duration =>
      Duration(microseconds: (frames.length / fps * 1000000).round());
}

/// 读 `assets/word_guard/atlas_fx.json` + 两页 atlas 图，一次性解出所有动画帧。
///
/// atlas 由 `design/game-replica/motu-out/anim/` 的 60 帧打包而成，
/// 分两页是为了单页高度不超过常见的 4096 纹理上限。
class WordGuardFxAtlas {
  WordGuardFxAtlas._(this.pages, this.anims);

  static const String manifestAsset = 'assets/word_guard/atlas_fx.json';

  final List<ui.Image> pages;
  final Map<String, WordGuardFxAnim> anims;

  static WordGuardFxAtlas? _cache;

  static Future<WordGuardFxAtlas> load() async {
    final WordGuardFxAtlas? cached = _cache;
    if (cached != null) return cached;

    final String raw = await rootBundle.loadString(manifestAsset);
    final Map<String, dynamic> json = jsonDecode(raw) as Map<String, dynamic>;

    final List<Map<String, dynamic>> pagesJson =
        (json['pages'] as List<dynamic>).cast<Map<String, dynamic>>();
    final List<ui.Image> pages = <ui.Image>[];
    for (final Map<String, dynamic> page in pagesJson) {
      final ByteData data = await rootBundle.load(page['image'] as String);
      final ui.Codec codec = await ui.instantiateImageCodec(
        data.buffer.asUint8List(),
      );
      try {
        pages.add((await codec.getNextFrame()).image);
      } finally {
        codec.dispose();
      }
    }

    final Map<String, dynamic> framesJson =
        json['frames'] as Map<String, dynamic>;
    final Map<String, dynamic> animsJson =
        json['anims'] as Map<String, dynamic>;
    final Map<String, WordGuardFxAnim> anims = <String, WordGuardFxAnim>{};
    for (final MapEntry<String, dynamic> entry in animsJson.entries) {
      // atlas 里的键带 `anim-` 前缀，调用方用的是短名（candy-burst 等）。
      final String rawKey = entry.key;
      final String name = rawKey.startsWith('anim-')
          ? rawKey.substring(5)
          : rawKey;
      final Map<String, dynamic> meta = entry.value as Map<String, dynamic>;
      final int count = meta['frames'] as int;
      final List<WordGuardFxFrame> frames = <WordGuardFxFrame>[];
      for (int i = 1; i <= count; i++) {
        final Map<String, dynamic> f =
            framesJson['$rawKey/f$i'] as Map<String, dynamic>;
        frames.add(
          WordGuardFxFrame(
            f['p'] as int,
            ui.Rect.fromLTWH(
              (f['x'] as num).toDouble(),
              (f['y'] as num).toDouble(),
              (f['w'] as num).toDouble(),
              (f['h'] as num).toDouble(),
            ),
          ),
        );
      }
      anims[name] = WordGuardFxAnim(
        name: name,
        fps: (meta['fps'] as num).toDouble(),
        frames: frames,
        frameSize: ui.Size(
          (meta['w'] as num).toDouble(),
          (meta['h'] as num).toDouble(),
        ),
      );
    }

    final WordGuardFxAtlas atlas = WordGuardFxAtlas._(pages, anims);
    _cache = atlas;
    return atlas;
  }

  WordGuardFxAnim? operator [](String name) => anims[name];

  /// 按 atlas 里的逻辑帧尺寸给出等比显示尺寸。
  static Size displaySize(WordGuardFxAnim anim, {required double height}) {
    final double ratio = anim.frameSize.width / anim.frameSize.height;
    return Size(height * ratio, height);
  }
}

/// 播一条 atlas 动画；`playing=false` 时停在第一帧。
class WordGuardFxSprite extends StatefulWidget {
  const WordGuardFxSprite({
    super.key,
    required this.anim,
    this.height = 120,
    this.playing = true,
    this.repeat = true,
  });

  final WordGuardFxAnim anim;
  final double height;
  final bool playing;
  final bool repeat;

  @override
  State<WordGuardFxSprite> createState() => _WordGuardFxSpriteState();
}

class _WordGuardFxSpriteState extends State<WordGuardFxSprite>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.anim.duration,
  );

  @override
  void initState() {
    super.initState();
    if (widget.playing) _start();
  }

  @override
  void didUpdateWidget(WordGuardFxSprite oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.anim != oldWidget.anim || widget.repeat != oldWidget.repeat) {
      _controller.stop();
      _controller.duration = widget.anim.duration;
      _controller.reset();
      if (widget.playing) _start();
      return;
    }
    if (widget.playing == oldWidget.playing) return;
    if (widget.playing) {
      _start();
    } else {
      _controller.stop();
    }
  }

  void _start() {
    if (widget.repeat) {
      _controller.repeat();
    } else {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Size size = WordGuardFxAtlas.displaySize(
      widget.anim,
      height: widget.height,
    );
    return SizedBox(
      width: size.width,
      height: size.height,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (BuildContext context, Widget? child) {
          final int total = widget.anim.frames.length;
          if (total == 0 || (!widget.repeat && _controller.isCompleted)) {
            return const SizedBox.shrink();
          }
          final double position = _controller.value * total;
          final int index = position.floor().clamp(0, total - 1);
          final double mix = Curves.easeInOut.transform(
            (position - index).clamp(0.0, 1.0),
          );
          return Stack(
            alignment: Alignment.center,
            fit: StackFit.expand,
            children: <Widget>[
              Opacity(
                opacity: 1 - mix,
                child: WordGuardFxFrameView(frame: widget.anim.frames[index]),
              ),
              if (index + 1 < total || widget.repeat)
                Opacity(
                  opacity: mix,
                  child: WordGuardFxFrameView(
                    frame: widget.anim.frames[(index + 1) % total],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// 直接画某一帧；不给 `pages` 时从 [WordGuardFxAtlas] 缓存里取。
class WordGuardFxFrameView extends StatelessWidget {
  const WordGuardFxFrameView({super.key, required this.frame, this.pages});

  final WordGuardFxFrame frame;
  final List<ui.Image>? pages;

  @override
  Widget build(BuildContext context) {
    final List<ui.Image>? images = pages ?? WordGuardFxAtlas._cache?.pages;
    if (images == null || frame.page >= images.length) {
      return const SizedBox.shrink();
    }
    return CustomPaint(
      painter: _FxPainter(images[frame.page], frame.src),
      size: Size.infinite,
    );
  }
}

class _FxPainter extends CustomPainter {
  _FxPainter(this.image, this.src);

  final ui.Image image;
  final ui.Rect src;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect dst = Offset.zero & size;
    canvas.drawImageRect(
      image,
      src,
      dst,
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  @override
  bool shouldRepaint(_FxPainter oldDelegate) =>
      oldDelegate.image != image || oldDelegate.src != src;
}
