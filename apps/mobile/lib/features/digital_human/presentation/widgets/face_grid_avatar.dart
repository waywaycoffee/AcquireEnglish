import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../../data/face_grid_manifest.dart';
import '../../domain/coach_animation_timeline.dart';
import '../../domain/face_grid_expression.dart';

/// 网格法数字人：按 `(表情, 口型档)` 切换整脸静帧，切换做 100ms 交叉淡入，
/// 并在这之上叠加一层随机眨眼（闭眼帧 120ms）。
///
/// 与 `CartoonCoachSprite` 的区别：不再从 3×3 图集裁格，而是直接加载
/// 720×720 单帧资产（`face_<expr>_mouth<0-2>.webp`），因此能表达 8 表情 × 3 档。
///
/// 眨眼走静帧而不是 GIF：GIF 会锁死节奏（3–5 秒一次、每角色一份），
/// 静帧可以由端上随机调度，且和当前表情、当前口型自动对齐。
///
/// 资产缺失时回落到 [fallbackAsset]（通常是 `{id}-live.webp` 图集或头像）。
class FaceGridAvatar extends StatefulWidget {
  const FaceGridAvatar({
    super.key,
    required this.char,
    required this.motion,
    required this.viseme,
    this.fallbackAsset,
    this.fit = BoxFit.cover,
    this.filterQuality = FilterQuality.medium,
    this.blinkEnabled = true,
    this.blinkDuration = const Duration(milliseconds: 120),
    this.blinkIntervalMin = const Duration(milliseconds: 3500),
    this.blinkIntervalMax = const Duration(milliseconds: 6500),
    this.random,
  });

  /// 角色 id，对应资产目录名（如 `emma`）。
  final String char;
  final CoachMotion motion;
  final CoachViseme viseme;

  /// 网格资产缺失时的回退图（图集或单张头像）。
  final String? fallbackAsset;

  final BoxFit fit;
  final FilterQuality filterQuality;

  /// 关掉后完全不起定时器（录屏、截图、测试用）。
  final bool blinkEnabled;

  /// 闭眼帧停留时长。低于 80ms 人眼看不见，高于 200ms 像在打瞌睡。
  final Duration blinkDuration;

  final Duration blinkIntervalMin;
  final Duration blinkIntervalMax;

  /// 注入随机源，便于测试固定节奏。
  final Random? random;

  @override
  State<FaceGridAvatar> createState() => _FaceGridAvatarState();
}

class _FaceGridAvatarState extends State<FaceGridAvatar>
    with WidgetsBindingObserver {
  Random _random = Random();
  Timer? _nextBlinkTimer;
  Timer? _closeTimer;

  bool _blinking = false;
  FaceGridManifest? _manifest;

  @override
  void initState() {
    super.initState();
    _random = widget.random ?? Random();
    WidgetsBinding.instance.addObserver(this);
    _loadManifest();
    _scheduleNextBlink();
  }

  @override
  void didUpdateWidget(FaceGridAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.char != widget.char) {
      setState(() {
        _manifest = null;
        _blinking = false;
      });
      _loadManifest();
    }
    if (oldWidget.blinkEnabled != widget.blinkEnabled) {
      _cancelBlinkTimers();
      if (widget.blinkEnabled) {
        _scheduleNextBlink();
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 退到后台就别空转定时器；回前台重新排一次。
    if (state == AppLifecycleState.resumed) {
      _scheduleNextBlink();
    } else {
      _cancelBlinkTimers();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancelBlinkTimers(notify: false);
    super.dispose();
  }

  Future<void> _loadManifest() async {
    final FaceGridManifest manifest = await FaceGridManifest.of(widget.char);
    if (!mounted || manifest.char != widget.char) {
      return;
    }
    setState(() => _manifest = manifest);
  }

  /// 先等一个随机间隔再眨眼，避免刚出现就眨。
  void _scheduleNextBlink() {
    _nextBlinkTimer?.cancel();
    if (!widget.blinkEnabled) {
      return;
    }
    final int minMs = widget.blinkIntervalMin.inMilliseconds;
    final int maxMs = widget.blinkIntervalMax.inMilliseconds;
    final int span = max(0, maxMs - minMs);
    final int delayMs = minMs + (span == 0 ? 0 : _random.nextInt(span));
    _nextBlinkTimer = Timer(Duration(milliseconds: delayMs), _startBlink);
  }

  void _startBlink() {
    final FaceExpression expression = faceExpressionFor(widget.motion);
    final FaceGridManifest? manifest = _manifest;
    if (!mounted || manifest == null || !manifest.hasBlink(expression)) {
      // 该表情没有闭眼帧：这一拍跳过。整角色都没有闭眼帧就不再排定时器。
      if (manifest != null && manifest.blinkExpressions.isEmpty) {
        return;
      }
      _scheduleNextBlink();
      return;
    }
    setState(() => _blinking = true);
    _closeTimer = Timer(widget.blinkDuration, () {
      if (!mounted) {
        return;
      }
      setState(() => _blinking = false);
      _scheduleNextBlink();
    });
  }

  void _cancelBlinkTimers({bool notify = true}) {
    _nextBlinkTimer?.cancel();
    _closeTimer?.cancel();
    _nextBlinkTimer = null;
    _closeTimer = null;
    if (_blinking && mounted && notify) {
      setState(() => _blinking = false);
    }
    _blinking = false;
  }

  @override
  Widget build(BuildContext context) {
    final FaceExpression expression = faceExpressionFor(widget.motion);
    final int mouthLevel = faceMouthLevel(widget.viseme);

    final String facePath = faceGridAssetPath(
      char: widget.char,
      expression: expression,
      mouthLevel: mouthLevel,
    );
    final String blinkPath = faceBlinkAssetPath(
      char: widget.char,
      expression: expression,
    );

    final bool showingBlink =
        _blinking && (_manifest?.hasBlink(expression) ?? false);
    final String path = showingBlink ? blinkPath : facePath;

    return ColoredBox(
      color: _manifest?.background ?? const Color(0xFFEDE9E4),
      child: AnimatedSwitcher(
        // 眨眼要快到像一次眼睑开合，不能用表情切换的 100ms。
        duration: Duration(milliseconds: showingBlink ? 40 : 100),
        switchInCurve: Curves.easeOut,
        switchOutCurve: Curves.easeIn,
        layoutBuilder: (Widget? current, List<Widget> previous) => Stack(
          fit: StackFit.expand,
          children: <Widget>[...previous, if (current != null) current],
        ),
        child: _assetImage(
          path: path,
          key: path,
          onMissing: () => _assetImage(
            path: facePath,
            key: 'fallback-face-$facePath',
            onMissing: _fallbackImage,
          ),
        ),
      ),
    );
  }

  Widget _assetImage({
    required String path,
    required String key,
    required Widget Function() onMissing,
  }) {
    return Image.asset(
      path,
      key: ValueKey<String>(key),
      fit: widget.fit,
      gaplessPlayback: true,
      filterQuality: widget.filterQuality,
      errorBuilder: (BuildContext context, Object error, StackTrace? stack) =>
          onMissing(),
    );
  }

  Widget _fallbackImage() {
    final String? fallback = widget.fallbackAsset;
    if (fallback == null) {
      return const ColoredBox(color: Color(0xFF2A2038));
    }
    return Image.asset(
      fallback,
      fit: widget.fit,
      gaplessPlayback: true,
      filterQuality: widget.filterQuality,
      errorBuilder: (BuildContext context, Object error, StackTrace? stack) =>
          const ColoredBox(color: Color(0xFF2A2038)),
    );
  }
}
