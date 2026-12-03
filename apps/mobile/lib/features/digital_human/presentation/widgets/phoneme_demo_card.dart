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

/// 把 `/iː/`、`i`、`θ`、`th`、`ð`、`dh`、`/ʃ/`、`sh` 这些写法归一到资产 key。
///
/// 16 个角色各产了 12 个音：i / u / th / dh / w / r / l / sh / ch / f / v / ae。
/// 不在表内返回 `i`（占位不动画）。
String phonemeAssetKey(String phoneme) {
  final String p = phoneme
      .replaceAll('/', '')
      .replaceAll('ː', '')
      .replaceAll(':', '')
      .replaceAll('tʃ', 'ch') // 必须先于 ʃ，否则 tʃ 会被拆成 tsh
      .replaceAll('ʃ', 'sh')
      .replaceAll('æ', 'ae')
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
    case 'l':
      return 'l';
    case 'sh':
      return 'sh';
    case 'ch':
    case 'tch':
    case 'tsh':
      return 'ch';
    case 'f':
      return 'f';
    case 'v':
      return 'v';
    case 'ae':
    case 'ash':
      return 'ae';
    default:
      return 'i';
  }
}

/// 发音部位提示。音素卡的静态唇形帧只能表达唇与齿，舌位和送气要靠文字补齐。
///
/// `/l/` 从正面几乎看不到舌尖，帧与中性帧差别很小，必须配上这里的提示才有效；
/// 不返回空字符串时 UI 建议在卡片下方显示。
String phonemeHint(String phoneme) {
  switch (phonemeAssetKey(phoneme)) {
    case 'i':
      return '嘴角平拉、唇形扁平，舌前部抬高';
    case 'u':
      return '双唇收圆并向前突出';
    case 'th':
      return '舌尖轻放在上下门牙之间，不咬紧';
    case 'dh':
      return '舌尖轻触上门牙，声带振动';
    case 'w':
      return '双唇收圆前突，快速滑向后面的元音';
    case 'r':
      return '双唇略圆前突，舌尖上卷不碰上腭';
    case 'l':
      return '舌尖顶住上门牙背面的牙龈';
    case 'sh':
      return '双唇略圆前突，气流从舌面中部缝隙挤出';
    case 'ch':
      return '先像 /t/ 顶住，再松成 /ʃ/ 送出';
    case 'f':
      return '下唇贴上门牙，气流从细缝挤出，不振动';
    case 'v':
      return '下唇轻触上门牙，声带振动';
    case 'ae':
      return '下巴放低、嘴张大，嘴角略向两侧拉开';
    default:
      return '';
  }
}

/// 例词（纯 ASCII）。部分设备字体缺 IPA 字形，卡片同时显示例词便于识别。
String phonemeKeyword(String phoneme) {
  switch (phonemeAssetKey(phoneme)) {
    case 'i':
      return 'see';
    case 'u':
      return 'food';
    case 'th':
      return 'think';
    case 'dh':
      return 'this';
    case 'w':
      return 'we';
    case 'r':
      return 'red';
    case 'l':
      return 'look';
    case 'sh':
      return 'she';
    case 'ch':
      return 'chair';
    case 'f':
      return 'fish';
    case 'v':
      return 'very';
    case 'ae':
      return 'cat';
    default:
      return '';
  }
}

/// 第一批 6 个难音：展唇、圆唇、舌尖抵齿。
const List<String> kPilotPhonemesBatch1 = <String>[
  '/iː/',
  '/uː/',
  '/θ/',
  '/ð/',
  '/w/',
  '/r/',
];

/// 第二批新增的 6 个音，单独列出便于分批上线。
const List<String> kPilotPhonemesBatch2 = <String>[
  '/l/',
  '/ʃ/',
  '/tʃ/',
  '/f/',
  '/v/',
  '/æ/',
];

/// 全部示范音素：第一批 + 第二批，供 UI 列出一排示范卡。
const List<String> kPilotPhonemes = <String>[
  ...kPilotPhonemesBatch1,
  ...kPilotPhonemesBatch2,
];
