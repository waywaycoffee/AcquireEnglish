import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../../data/face_grid_manifest.dart';
import '../../domain/coach_animation_timeline.dart';
import '../../domain/face_grid_expression.dart';
import '../../domain/mia_gestures.dart';

/// 网格法数字人：按 `(表情, 口型档)` 切换整脸静帧，并叠加三层动态：
///
/// 1. **口型层**：60ms 交叉淡入，最短停留 100ms，避免档位抖动；
/// 2. **表情层**：220ms 缓出淡入（比口型慢得多），让"情绪生成"有过程而不是硬切；
/// 3. **微动作层**：呼吸缩放、头部轻摆、表情切换/倾听时的小点头、随机眨眼
///    （14% 概率连眨两次）。整张帧只做平移动画，底色与帧内底色同色，不会露边。
///
/// 眨眼走静帧而不是 GIF：GIF 会锁死节奏，静帧可以由端上随机调度，
/// 且与当前表情、当前口型自动对齐。
///
/// 资产缺失时回落到 [fallbackAsset]（通常是 `{id}-live.webp` 图集或头像）。
class FaceGridAvatar extends StatefulWidget {
  const FaceGridAvatar({
    super.key,
    required this.char,
    required this.motion,
    required this.viseme,
    this.expressionOverride,
    this.fallbackAsset,
    this.fit = BoxFit.cover,
    this.filterQuality = FilterQuality.low,
    this.motionEnabled = true,
    this.motionScale = 1,
    this.blinkEnabled = true,
    this.frameCrossfade = true,
    this.useMidFrames = true,
    this.neutralOnSpeakingPauses = true,
    this.blinkDuration = const Duration(milliseconds: 120),
    this.blinkIntervalMin = const Duration(milliseconds: 3500),
    this.blinkIntervalMax = const Duration(milliseconds: 6500),
    this.random,
  });

  /// 角色 id，对应资产目录名（如 `emma`）。
  final String char;
  final CoachMotion motion;
  final CoachViseme viseme;

  /// 直接指定表情，优先于 [motion] 推出的状态表情。
  ///
  /// 状态机需要表达 `correct` / `aha` 这类"对错反馈"，它们不由 motion 派生；
  /// 说话中的停顿换气仍然优先（避免讲课时一直挂着反馈表情）。
  final FaceExpression? expressionOverride;

  /// 网格资产缺失时的回退图（图集或单张头像）。
  final String? fallbackAsset;

  final BoxFit fit;
  final FilterQuality filterQuality;

  /// 关掉后不做呼吸/摆动/点头（截图、测试、弱性能机）。
  final bool motionEnabled;

  /// 微动作幅度倍数（0 = 静止，1 = 正常）。系统"移除动画"时用 0.35 降幅，
  /// 而不是整块关掉 —— 全关会让脸看起来像一张静态照片。
  final double motionScale;

  /// 关掉后完全不起眨眼定时器（录屏、截图、测试用）。
  final bool blinkEnabled;

  /// 口型/表情交叉淡入。小圆头像关掉可避免叠帧闪烁，但仍保留表情硬切。
  final bool frameCrossfade;

  /// 表情切换时插一张光流中间帧。80ms 以下的小圆头像关掉：
  /// mid 帧 + 淡入在 76px 上会读成整脸闪一下。
  final bool useMidFrames;

  /// 说话中途的呼吸停顿时回中性表情。
  ///
  /// 长段讲解如果一直挂 `demo`，整段只有一张脸；标点后的停顿（≥170ms）
  /// 切回 `neutral` 再回到 `demo`，读起来像真人换气。词尾 100ms 的短闭口
  /// 不会触发，避免每两个词脸就跳一次。
  final bool neutralOnSpeakingPauses;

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
    with TickerProviderStateMixin, WidgetsBindingObserver {
  /// 表情切换淡入：情绪需要"形成"，太短会像翻页。
  static const Duration _expressionFade = Duration(milliseconds: 220);

  /// 过渡帧（光流中割）停留：先快切到半路形变态，再走长淡入收尾。
  static const Duration _midHold = Duration(milliseconds: 70);

  /// 过渡帧之后的收尾淡入，比纯两帧淡入短，因为中间态已经把位移走完了。
  static const Duration _expressionTail = Duration(milliseconds: 150);

  /// 口型/眨眼一律硬切。
  ///
  /// AnimatedSwitcher 交叉淡入时新旧两帧同时半透明，会透出下层底色，读成
  /// "整张脸忽明忽暗"。帧内曝光已经在资产侧对齐（每角色 31 帧颊部亮度
  /// 差 < 1.5），硬切不会看到跳变，只剩嘴在动。
  static const Duration _instant = Duration.zero;

  /// 档位最短停留，低于它有概率连续两帧互相覆盖，读成抖动。
  /// 略低于一拍音节，避免短 wide cue 被吞掉后整句只停在半开。
  static const Duration _mouthMinHold = Duration(milliseconds: 70);

  Random _random = Random();
  Timer? _nextBlinkTimer;
  Timer? _closeTimer;
  Timer? _nodTimer;
  Timer? _pendingMouthTimer;
  Timer? _midTimer;
  Timer? _pauseNeutralTimer;

  bool _blinking = false;
  /// 说话中的长停顿里，暂时回中性表情（换气）。
  bool _neutralBreath = false;
  FaceGridManifest? _manifest;
  /// 正在显示的过渡帧；非空时优先于正常表情帧。
  String? _midPath;
  FaceExpression _expression = FaceExpression.neutral;
  int _mouthLevel = 0;
  bool _precached = false;

  DateTime _lastMouthChange = DateTime.fromMillisecondsSinceEpoch(0);
  int? _pendingMouthLevel;
  Duration _switchDuration = _instant;

  late final AnimationController _breathe;
  final _miaGestures = MiaGestures();
  late final AnimationController _sway;
  late final AnimationController _nod;

  @override
  void initState() {
    super.initState();
    _random = widget.random ?? Random();
    _breathe = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 4600),
    );
    _sway = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 9400),
    );
    _nod = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
    WidgetsBinding.instance.addObserver(this);
    _loadManifest();
    _scheduleNextBlink();
    _scheduleNod();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // TickerMode / inheriteds are only safe after dependencies attach.
    _syncMicroMotion();
    _precacheFrames();
  }

  @override
  void didUpdateWidget(FaceGridAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.char != widget.char) {
      _midTimer?.cancel();
      setState(() {
        _manifest = null;
        _blinking = false;
        _midPath = null;
        _expression = FaceExpression.neutral;
        _mouthLevel = 0;
        _precached = false;
      });
      _loadManifest();
    }
    if (oldWidget.motionEnabled != widget.motionEnabled ||
        oldWidget.motion != widget.motion ||
        oldWidget.motionScale != widget.motionScale) {
      _syncMicroMotion();
    }
    if (oldWidget.blinkEnabled != widget.blinkEnabled) {
      _cancelBlinkTimers();
      if (widget.blinkEnabled) {
        _scheduleNextBlink();
      }
    }
    if (oldWidget.motion != widget.motion ||
        oldWidget.viseme != widget.viseme ||
        oldWidget.expressionOverride != widget.expressionOverride) {
      _applyMotionState(
        force: oldWidget.expressionOverride != widget.expressionOverride,
      );
      if (oldWidget.char == widget.char &&
          (oldWidget.motion != widget.motion ||
              oldWidget.expressionOverride != widget.expressionOverride)) {
        _precacheHotFrames();
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 退到后台就别空转定时器与动画；回前台重新排一次。
    if (state == AppLifecycleState.resumed) {
      _syncMicroMotion();
      _scheduleNextBlink();
      _scheduleNod();
    } else {
      _cancelBlinkTimers();
      _cancelNod();
      _breathe.stop();
      _sway.stop();
      _nod.stop();
    }
  }

  /// Idle faces stay still — breathe/sway only while speaking / listening /
  /// thinking / reacting. Forever `.repeat()` was rebuilding ~60fps even when
  /// the coach was just sitting on a tab.
  bool get _wantMicroMotion {
    if (!widget.motionEnabled || widget.motionScale <= 0.01) {
      return false;
    }
    if (!TickerMode.of(context)) {
      return false;
    }
    switch (widget.motion) {
      case CoachMotion.idle:
        return false;
      case CoachMotion.speaking:
      case CoachMotion.listening:
      case CoachMotion.thinking:
      case CoachMotion.encouraging:
      case CoachMotion.celebrating:
        return true;
    }
  }

  void _syncMicroMotion() {
    if (!mounted) {
      return;
    }
    if (_wantMicroMotion) {
      if (!_breathe.isAnimating) {
        _breathe.repeat(reverse: true);
      }
      if (!_sway.isAnimating) {
        _sway.repeat();
      }
    } else {
      _breathe.stop();
      _sway.stop();
      _breathe.value = 0;
      _sway.value = 0;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancelBlinkTimers(notify: false);
    _cancelNod();
    _pendingMouthTimer?.cancel();
    _midTimer?.cancel();
    _pauseNeutralTimer?.cancel();
    _breathe.dispose();
    _sway.dispose();
    _nod.dispose();
    super.dispose();
  }

  Future<void> _loadManifest() async {
    final FaceGridManifest manifest = await FaceGridManifest.of(widget.char);
    if (!mounted || manifest.char != widget.char) {
      return;
    }
    setState(() {
      _manifest = manifest;
      _precached = false;
    });
    _precacheFrames();
    _applyMotionState(force: true);
  }

  /// 高分辨率帧首解要 10–30ms，第一次出现会白闪一帧。
  /// 只预热当前表情 ± 口型 + 眨眼，避免一进舞台就解码 24+ 张整脸。
  void _precacheFrames() {
    if (_precached || _manifest == null) {
      return;
    }
    _precached = true;
    _precacheHotFrames();
  }

  void _precacheHotFrames() {
    if (_manifest == null) {
      return;
    }
    final FaceExpression expr =
        widget.expressionOverride ?? faceExpressionFor(widget.motion);
    for (int level = 0; level <= expr.maxMouthLevel; level++) {
      _precache(faceGridAssetPath(
        char: widget.char,
        expression: expr,
        mouthLevel: level,
      ));
      final String? mid = _manifest!.midFrame(expr, level);
      if (mid != null) {
        _precache(mid);
      }
    }
    if (_manifest!.hasBlink(expr)) {
      _precache(faceBlinkAssetPath(char: widget.char, expression: expr));
    }
    // Neutral + demo are the most common switches during teaching talk.
    for (final FaceExpression extra in <FaceExpression>[
      FaceExpression.neutral,
      FaceExpression.demo,
    ]) {
      if (extra == expr) {
        continue;
      }
      _precache(faceGridAssetPath(
        char: widget.char,
        expression: extra,
        mouthLevel: 0,
      ));
      _precache(faceGridAssetPath(
        char: widget.char,
        expression: extra,
        mouthLevel: extra.maxMouthLevel,
      ));
    }
  }

  void _precache(String path) {
    // 与 build 里的 cacheWidth 保持一致，命中同一份缓存（720 → 480，内存降约 55%）。
    final ImageProvider provider = ResizeImage(AssetImage(path), width: 480);
    precacheImage(provider, context, onError: (_, __) {});
  }

  /// 说话中的停顿 ≥[_pauseNeutralDelay] 才回中性；词尾 100ms 的短闭口不触发。
  ///
  /// 170ms 太敏感：TTS 在逗号处常有 200–300ms 的停顿，表情会在 `demo` 与
  /// `neutral` 之间来回切，整张脸一闪一闪。抬到 420ms，只让"真的停下来
  /// 换气"才回中性。
  static const Duration _pauseNeutralDelay = Duration(milliseconds: 420);

  void _applyMotionState({bool force = false}) {
    final FaceExpression nextExpr =
        widget.expressionOverride ?? faceExpressionFor(widget.motion);
    final int nextLevel = faceMouthLevel(widget.viseme).clamp(
      0,
      nextExpr.maxMouthLevel,
    );
    _syncPauseBreath(nextLevel);

    if (force || nextExpr != _expression) {
      _pendingMouthLevel = null;
      _pendingMouthTimer?.cancel();
      _lastMouthChange = DateTime.now();
      if (!mounted) {
        _expression = nextExpr;
        _mouthLevel = nextLevel;
        _switchDuration = _expressionFade;
        return;
      }
      // 正片首次就位（force）不需要"从上一个表情过渡过来"。
      // 关掉交叉淡入时也不插 mid：76px 圆环上 mid+淡入会读成整脸闪烁。
      final String? mid = (force || !widget.useMidFrames)
          ? null
          : _manifest?.midFrame(nextExpr, nextLevel);
      _midTimer?.cancel();
      setState(() {
        _expression = nextExpr;
        // 表情一变，档位按新表情的上限收一次。
        _mouthLevel = nextLevel;
        _midPath = mid;
        _switchDuration = mid == null ? _expressionFade : _midHold;
      });
      if (mid != null) {
        _midTimer = Timer(_midHold, () {
          if (!mounted || _midPath == null) {
            return;
          }
          setState(() {
            _midPath = null;
            _switchDuration = _expressionTail;
          });
        });
      }
      if (widget.motionEnabled) {
        _nodFrom(0);
      }
      return;
    }

    if (nextLevel == _mouthLevel) {
      _pendingMouthLevel = null;
      _pendingMouthTimer?.cancel();
      return;
    }
    // 相邻档位在 100ms 内来回跳是抖动，不是说话；压到最短停留之后再生效。
    final Duration since = DateTime.now().difference(_lastMouthChange);
    if (force || since >= _mouthMinHold) {
      _commitMouth(nextLevel);
    } else {
      _pendingMouthLevel = nextLevel;
      _pendingMouthTimer?.cancel();
      _pendingMouthTimer = Timer(_mouthMinHold - since, () {
        final int? pending = _pendingMouthLevel;
        if (!mounted || pending == null) {
          return;
        }
        final FaceExpression hold =
            widget.expressionOverride ?? faceExpressionFor(widget.motion);
        final int now = faceMouthLevel(widget.viseme).clamp(
          0,
          hold.maxMouthLevel,
        );
        _commitMouth(now);
      });
    }
  }

  void _commitMouth(int level) {
    if (level == _mouthLevel) {
      return;
    }
    _pendingMouthLevel = null;
    _pendingMouthTimer?.cancel();
    _pendingMouthTimer = null;
    _mouthLevel = level;
    _lastMouthChange = DateTime.now();
    _syncPauseBreath(level);
    setState(() => _switchDuration = _instant);
  }

  /// 讲解中的长停顿：闭口持续一段时间后把表情切回 neutral，像真人换气。
  ///
  /// 只在 `speaking` 时生效；一开口（非 0 档）立刻回到原表情，所以不会拖慢
  /// 情绪反应。`frameCrossfade` 关闭时同样生效，靠 60ms 口型淡入完成过渡。
  void _syncPauseBreath(int level) {
    final bool shouldArm = widget.neutralOnSpeakingPauses &&
        widget.motion == CoachMotion.speaking &&
        level == 0;
    if (!shouldArm) {
      _pauseNeutralTimer?.cancel();
      _pauseNeutralTimer = null;
      if (_neutralBreath) {
        if (mounted) {
          setState(() => _neutralBreath = false);
        } else {
          _neutralBreath = false;
        }
      }
      return;
    }
    if (_neutralBreath || _pauseNeutralTimer != null) {
      return;
    }
    _pauseNeutralTimer = Timer(_pauseNeutralDelay, () {
      _pauseNeutralTimer = null;
      if (!mounted || _mouthLevel != 0) {
        return;
      }
      setState(() {
        _neutralBreath = true;
        _switchDuration = _instant;
      });
    });
  }

  void _nodFrom(double value) {
    if (!mounted) {
      return;
    }
    _nod.value = value;
    _nod.forward(from: 0).whenComplete(() {
      if (mounted) {
        _nod.value = 0;
      }
    });
  }

  /// 倾听时的小点头：不急、不点头如捣蒜，4–7 秒一次。
  void _scheduleNod() {
    _nodTimer?.cancel();
    if (!widget.motionEnabled || !mounted) {
      return;
    }
    final int delay =
        4000 + (widget.random ?? _random).nextInt(3000);
    _nodTimer = Timer(Duration(milliseconds: delay), () {
      if (!mounted) {
        return;
      }
      if (widget.motion == CoachMotion.listening) {
        _nodFrom(0);
      }
      _scheduleNod();
    });
  }

  void _cancelNod() {
    _nodTimer?.cancel();
    _nodTimer = null;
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
    final FaceGridManifest? manifest = _manifest;
    if (!mounted || manifest == null || !manifest.hasBlink(_expression)) {
      // 该表情没有闭眼帧：这一拍跳过。整角色都没有闭眼帧就不再排定时器。
      if (manifest != null && manifest.blinkExpressions.isEmpty) {
        return;
      }
      _scheduleNextBlink();
      return;
    }
    setState(() {
      _blinking = true;
      _switchDuration = _instant;
    });
    _closeTimer = Timer(widget.blinkDuration, () {
      if (!mounted) {
        return;
      }
      setState(() {
        _blinking = false;
        _switchDuration = _instant;
      });
      // 14% 概率连眨两次（真人紧张/被打断时常见，单眨机械感更强）。
      if (_random.nextDouble() < 0.14) {
        _nextBlinkTimer = Timer(
          const Duration(milliseconds: 220),
          _startBlink,
        );
      } else {
        _scheduleNextBlink();
      }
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
    // 说话中的长停顿临时回中性（换气）；其余时刻仍用当前状态表情。
    final FaceExpression expression = _neutralBreath
        ? FaceExpression.neutral
        : (widget.expressionOverride ?? _expression);
    final int mouthLevel = _mouthLevel.clamp(0, expression.maxMouthLevel);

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
    // 眨眼 120ms 内不插过渡帧，否则会读到三张脸。
    final String? midPath = showingBlink ? null : _midPath;
    final String path = showingBlink ? blinkPath : (midPath ?? facePath);

    // Compact stages: keep breathe/blink, but skip AnimatedSwitcher crossfade
    // (stacked frames on a 76px circle read as whole-face flicker).
    // Stable Image key lets gaplessPlayback hold the prior frame while the
    // next mouth/expression webp decodes.
    final Widget face = widget.frameCrossfade
        ? AnimatedSwitcher(
            duration: _switchDuration,
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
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
          )
        // No AnimatedSwitcher (avoids stacked-frame flicker on 76px), but the
        // Image key MUST include [path] so expression/mouth swaps replace the
        // frame. A char-only stable key left gaplessPlayback stuck on neutral.
        : _assetImage(
            path: path,
            key: path,
            onMissing: () => _assetImage(
              path: facePath,
              key: 'fallback-face-$facePath',
              onMissing: _fallbackImage,
            ),
          );

    final Color bg = _manifest?.background ?? const Color(0xFFEDE9E4);
    // 底部固定一层往影棚底色渐隐的遮罩：部分角色的源图人像下方留了一条
    // 没抠净的灰底（#ACACAC 一带），圆形舞台下缘会露边；用 9% 的渐隐盖住，
    // 顺带统一 16 个角色的肩线收口。遮罩不参与形变，避免呼吸时接缝移动。
    final Widget tinted = Stack(
      fit: StackFit.expand,
      children: <Widget>[
        ColoredBox(color: bg, child: face),
        IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: const Alignment(0, 0.82),
                end: Alignment.bottomCenter,
                colors: <Color>[bg.withValues(alpha: 0), bg],
              ),
            ),
          ),
        ),
      ],
    );

    if (!widget.motionEnabled || !_wantMicroMotion) {
      return RepaintBoundary(child: tinted);
    }

    return RepaintBoundary(
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          // 位移类幅度按显示宽度换算：76px 头像上 5px 点头等于 6.6% 的位移，
          // 看上去是整张脸在晃。以 280px 为基准等比缩放，小尺寸自然收敛。
          final double span = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : 280.0;
          final double px = (span / 280.0).clamp(0.25, 1.6);
          return AnimatedBuilder(
            animation: Listenable.merge(<Listenable>[_breathe, _sway, _nod]),
            builder: (BuildContext context, Widget? child) {
              final double ms = widget.motionScale.clamp(0.0, 1.2);
              if (widget.char == 'mia') {
                final elapsed = _sway.lastElapsedDuration ?? Duration.zero;
                final gesture = _miaGestures.sample(
                  elapsed.inMicroseconds / 1e6,
                  widget.expressionOverride ?? faceExpressionFor(widget.motion),
                );
                return Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.identity()
                    ..translateByDouble(span * .037 * gesture.turn * ms,
                        span * .048 * gesture.nod * ms, 0, 1)
                    ..rotateZ(gesture.tilt * ms)
                    ..scaleByDouble(1 + (.11 + .053 * gesture.lean) * ms,
                        1 + (.11 + .053 * gesture.lean) * ms, 1, 1),
                  child: child,
                );
              }
              final double breath = Curves.easeInOut.transform(_breathe.value);
              final double sway = sin(_sway.value * 2 * pi);
              // 点头：0→1 的一次正弦包络，前倾 3.2°，落回原位。
              final double nodEnvelope = sin(_nod.value * pi);
              return Transform(
                alignment: Alignment.center,
                transform: Matrix4.identity()
                  ..setEntry(3, 2, 0.0015)
                  // 幅度按 motionScale 缩放：系统"移除动画"时用 0.35，保留"活着"的手感。
                  ..translate(
                    sway * 3.2 * ms * px,
                    nodEnvelope * 5.0 * ms * px,
                  )
                  ..rotateZ(sway * 0.019 * ms)
                  ..rotateX(nodEnvelope * 0.055 * ms)
                  // 基线略放大，摆动时四周不露底（底色与帧内底色一致，露了也同色）。
                  ..scale(1 + (0.018 + 0.012 * breath) * ms),
                child: child,
              );
            },
            child: tinted,
          );
        },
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
      // 展示尺寸一般 < 480，按 480 解码省内存（720 → 480 内存降约 55%）。
      cacheWidth: 480,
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
      cacheWidth: 480,
      errorBuilder: (BuildContext context, Object error, StackTrace? stack) =>
          const ColoredBox(color: Color(0xFF2A2038)),
    );
  }
}
