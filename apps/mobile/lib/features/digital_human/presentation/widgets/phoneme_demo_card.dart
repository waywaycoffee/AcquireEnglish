import 'dart:async';

import 'package:flutter/material.dart';

/// 音素示范卡：口部特写 + 预渲染的唇形关键帧。
///
/// 为什么要单独做这一层：网格表情只有"开口度"三档，表达不了 /iː/ 的展唇、
/// /uː/ 和 /w/ 的圆唇前突、/θ/ `/ð/ 的舌尖抵齿。这些是靠档位切换永远做不出来
/// 的形状，必须预渲染真实唇形帧。
///
/// 播放节奏（900ms 一次，可重播）：
/// 0–150ms 中性 → 150–240ms 淡入目标唇形 → 240–700ms 保持 → 700–820ms 淡回中性。
/// 保持段占 51%，学生看得清；进出各 90–120ms，短到不会读成"换了一张脸"。
class PhonemeDemoCard extends StatefulWidget {
  const PhonemeDemoCard({
    super.key,
    required this.phoneme,
    this.char = 'mia',
    this.size = 120,
    this.showLabel = true,
    this.autoPlay = true,
    this.borderRadius = 16,
  });

  /// `/iː/`、`i`、`θ` 这类写法都能识别，见 [phonemeAssetKey]。
  final String phoneme;

  /// 目前只有 mia 产了音素帧（试点）。
  final String char;

  final double size;
  final bool showLabel;
  final bool autoPlay;
  final double borderRadius;

  @override
  State<PhonemeDemoCard> createState() => PhonemeDemoCardState();
}

class PhonemeDemoCardState extends State<PhonemeDemoCard>
    with SingleTickerProviderStateMixin {
  static const Duration _cycle = Duration(milliseconds: 900);

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: _cycle,
  );

  Timer? _delayTimer;

  String get _key => phonemeAssetKey(widget.phoneme);

  @override
  void initState() {
    super.initState();
    if (widget.autoPlay) {
      _delayTimer = Timer(const Duration(milliseconds: 260), play);
    }
  }

  @override
  void didUpdateWidget(covariant PhonemeDemoCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.phoneme != widget.phoneme && widget.autoPlay) {
      play();
    }
  }

  /// 手动重播（例如学生点一下卡片）。
  void play() {
    if (!mounted) {
      return;
    }
    _delayTimer?.cancel();
    _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  /// 目标唇形的不透明度：只在 150–240ms 淡入、700–820ms 淡回。
  double _shapeAlpha(double t) {
    if (t <= 0.166) {
      return 0;
    }
    if (t < 0.266) {
      return Curves.easeOut.transform((t - 0.166) / 0.1);
    }
    if (t <= 0.777) {
      return 1;
    }
    if (t < 0.91) {
      return 1 - Curves.easeIn.transform((t - 0.777) / 0.133);
    }
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    final String dir = 'assets/img/digital_human/${widget.char}/phoneme';
    final double radius = widget.borderRadius;
    final Widget card = GestureDetector(
      onTap: play,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              Image.asset(
                '$dir/neutral_closeup.webp',
                fit: BoxFit.cover,
                filterQuality: FilterQuality.high,
                gaplessPlayback: true,
              ),
              AnimatedBuilder(
                animation: _controller,
                builder: (BuildContext context, Widget? child) => Opacity(
                  opacity: _shapeAlpha(_controller.value),
                  child: child,
                ),
                child: Image.asset(
                  '$dir/${_key}_closeup.webp',
                  fit: BoxFit.cover,
                  filterQuality: FilterQuality.high,
                  gaplessPlayback: true,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (!widget.showLabel) {
      return card;
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        card,
        const SizedBox(height: 6),
        Text(
          widget.phoneme,
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: Color(0xFF3C3A37),
          ),
        ),
      ],
    );
  }
}

/// 把 `/iː/`、`i`、`θ`、`th`、`ð`、`dh` 这些写法归一到资产 key。
///
/// 试点只产了 i / u / th / dh / w / r 六个；不在表内返回 `i`（占位不动画）。
String phonemeAssetKey(String phoneme) {
  final String p = phoneme
      .replaceAll('/', '')
      .replaceAll('ː', '')
      .replaceAll(':', '')
      .trim()
      .toLowerCase();
  switch (p) {
    case 'i':
    case 'ee':
      return 'i';
    case 'u':
    case 'oo':
      return 'u';
    case 'θ':
    case 'th':
      return 'th';
    case 'ð':
    case 'dh':
      return 'dh';
    case 'w':
      return 'w';
    case 'r':
      return 'r';
    default:
      return 'i';
  }
}

/// 试点音素清单，供 UI 列出一排示范卡。
const List<String> kPilotPhonemes = <String>['/iː/', '/uː/', '/θ/', '/ð/', '/w/', '/r/'];
