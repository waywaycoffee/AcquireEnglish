import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../domain/word_guard_assets.dart';
import '../../domain/word_guard_collectibles.dart';
import '../fx/mochu_media.dart';
import 'wg_pet_rig.dart';
import 'wg_skin.dart';

export 'wg_pet_rig.dart' show WgPetAction;

/// 会动的宠物。
///
/// 立绘被切成部件（耳、尾、手、脚、眼、头顶火焰……），每个部件绕自己的关节
/// 做旋转 / 位移 / 形变，再用时间轴 + 缓动曲线串成连续动作；不是把整张图
/// 平移缩放。眨眼是按随机间隔压下的眼睑。
class WgPetActor extends StatefulWidget {
  const WgPetActor({
    required this.petId,
    this.size = 64,
    this.halo = false,
    this.action = WgPetAction.idle,
    this.actionSeq = 0,
    this.autoMood = false,
    this.combat = false,
    this.animateIdle = true,
    this.showDisc = false,
    super.key,
  });

  final WordGuardPetId petId;
  final double size;
  final bool halo;

  /// 外部触发的动作；配合 [actionSeq] 变化重放。
  final WgPetAction action;
  final int actionSeq;

  /// 大厅 / 宠物房用：自动在呼吸、玩耍、休息之间轮换。
  final bool autoMood;
  final bool combat;

  /// Learning hints only need a short reaction when the answer changes.
  final bool animateIdle;

  /// 是否画底板圆盘（列表小图标可以关掉）。
  final bool showDisc;

  @override
  State<WgPetActor> createState() => _WgPetActorState();
}

class _WgPetActorState extends State<WgPetActor>
    with SingleTickerProviderStateMixin {
  final ValueNotifier<double> _clock = ValueNotifier<double>(0);
  late final Ticker _ticker;

  WgPetAction _mode = WgPetAction.idle;
  double _actStart = 0;
  Duration _actDur = const Duration(milliseconds: 900);
  Timer? _moodTimer;
  Timer? _restHoldTimer;

  double _seconds = 0;
  double _nextBlinkAt = 2.2;
  double _blinkStart = -1;
  bool _blinking = false;
  final math.Random _rng = math.Random();

  WordGuardPetId? _loadedFor;
  ui.Image? _image;

  final Map<String, ui.Image> _sheets = <String, ui.Image>{};
  final Set<String> _loading = <String>{};
  bool _quiet = true;
  final Map<String, DateTime> _retryAfter = <String, DateTime>{};

  String? _clip(WgPetAction action) => switch (action) {
    WgPetAction.attack => 'attack',
    WgPetAction.hurt => 'hurt',
    WgPetAction.rest => 'sleep',
    WgPetAction.eat => 'eat',
    WgPetAction.love => 'love',
    _ => null,
  };

  Future<void> _prepare(WgPetAction action) async {
    final String? clip = _clip(action);
    if (_quiet || clip == null) return;
    final String id = '${widget.petId.name}_$clip';
    if (_retryAfter[id]?.isAfter(DateTime.now()) ?? false) return;
    if (_sheets.containsKey(id) || !_loading.add(id)) return;
    final ui.Image? img = await ForestMedia.shared.sheet(id);
    _loading.remove(id);
    if (img == null) {
      _retryAfter[id] = DateTime.now().add(const Duration(seconds: 15));
      return;
    }
    if (!mounted || id != '${widget.petId.name}_$clip') {
      img.dispose();
      return;
    }
    setState(() => _sheets[id] = img);
  }

  void _clearSheets() {
    for (final ui.Image img in _sheets.values) {
      img.dispose();
    }
    _sheets.clear();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _quiet = MediaQuery.disableAnimationsOf(context);
    _warmUp();
  }

  void _warmUp() {
    unawaited(_prepare(_mode));
    if (widget.combat) {
      unawaited(_prepare(WgPetAction.attack));
      unawaited(_prepare(WgPetAction.hurt));
    }
  }

  WgPetRig get _rig => petRigFor(widget.petId);

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    if (widget.animateIdle || widget.autoMood) _ticker.start();
    _loadImage();
    if (widget.autoMood) {
      _mode = WgPetAction.idle;
      _scheduleMood();
    }
    if (widget.action != WgPetAction.idle) {
      _play(widget.action);
    }
  }

  @override
  void didUpdateWidget(WgPetActor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.petId != oldWidget.petId) {
      _clearSheets();
      _loadImage();
      _warmUp();
    }
    if (widget.animateIdle && !_ticker.isActive) _ticker.start();
    if ((widget.actionSeq != oldWidget.actionSeq ||
            widget.action != oldWidget.action) &&
        widget.action != WgPetAction.idle) {
      _play(widget.action);
    }
  }

  Future<void> _loadImage() async {
    final WordGuardPetId id = widget.petId;
    _loadedFor = id;
    final ui.Image? img = await WgPetImageCache.load(
      WordGuardAssets.petFull(id),
    );
    if (!mounted || _loadedFor != id) return;
    setState(() => _image = img);
  }

  void _onTick(Duration elapsed) {
    _seconds = elapsed.inMicroseconds / 1000000.0;
    if (_mode != WgPetAction.idle) {
      final double p = _actDur.inMicroseconds == 0
          ? 1
          : ((elapsed.inMicroseconds - _actStart * 1000000.0) /
                    _actDur.inMicroseconds)
                .clamp(0.0, 1.0);
      if (p >= 1.0 && _mode != WgPetAction.rest) {
        _finishAction();
      }
    }
    _updateBlink(_seconds);
    _clock.value = _seconds;
    if (!widget.animateIdle &&
        !widget.autoMood &&
        (_mode == WgPetAction.idle ||
            (_mode == WgPetAction.rest &&
                _seconds - _actStart >= _actDur.inMicroseconds / 1000000))) {
      _ticker.stop();
    }
  }

  void _updateBlink(double t) {
    if (_mode == WgPetAction.rest) return;
    if (t >= _nextBlinkAt && !_blinking) {
      _blinking = true;
      _blinkStart = t;
      _nextBlinkAt = t + 2.4 + _rng.nextDouble() * 3.2;
    }
    if (_blinking && t - _blinkStart > 0.17) {
      _blinking = false;
    }
  }

  double get _blinkValue {
    if (_mode == WgPetAction.rest) return 0.04;
    if (!_blinking) return 1;
    final double p = ((_seconds - _blinkStart) / 0.17).clamp(0.0, 1.0);
    return (1 - math.sin(p * math.pi)).clamp(0.0, 1.0);
  }

  void _scheduleMood() {
    _moodTimer?.cancel();
    _moodTimer = Timer(Duration(milliseconds: 2400 + _rng.nextInt(2600)), () {
      if (!mounted) return;
      final int roll = _rng.nextInt(10);
      if (roll < 2) {
        _play(WgPetAction.love);
      } else if (roll < 5) {
        _play(WgPetAction.play);
      } else if (roll < 8) {
        _play(
          WgPetAction.rest,
          hold: Duration(milliseconds: 1200 + _rng.nextInt(1800)),
        );
      } else {
        _play(
          WgPetAction.walk,
          hold: Duration(milliseconds: 900 + _rng.nextInt(900)),
        );
      }
    });
  }

  Duration _durationOf(WgPetAction a) => switch (a) {
    WgPetAction.write ||
    WgPetAction.think ||
    WgPetAction.trophy ||
    WgPetAction.read ||
    WgPetAction.listen ||
    WgPetAction.wave ||
    WgPetAction.collect ||
    WgPetAction.speak ||
    WgPetAction.highFive ||
    WgPetAction.cheer => const Duration(milliseconds: 1650),
    WgPetAction.love ||
    WgPetAction.eat ||
    WgPetAction.rest => const Duration(milliseconds: 2200),
    WgPetAction.play => const Duration(milliseconds: 1150),
    WgPetAction.attack => const Duration(milliseconds: 620),
    WgPetAction.hurt => const Duration(milliseconds: 520),
    WgPetAction.win => const Duration(milliseconds: 1300),
    WgPetAction.evolve => const Duration(milliseconds: 1600),
    WgPetAction.walk => const Duration(milliseconds: 1400),
    _ => const Duration(milliseconds: 900),
  };

  void _play(WgPetAction action, {Duration? hold}) {
    if (!mounted) return;
    _moodTimer?.cancel();
    _restHoldTimer?.cancel();
    if (!_ticker.isActive) {
      _seconds = 0;
      _ticker.start();
    }
    unawaited(_prepare(action));
    _actDur = _durationOf(action);
    _actStart = _seconds;
    setState(() => _mode = action);
    if (hold != null) {
      _restHoldTimer = Timer(hold, () {
        if (!mounted) return;
        if (widget.autoMood) {
          setState(() => _mode = WgPetAction.idle);
          _scheduleMood();
        } else {
          setState(() => _mode = WgPetAction.idle);
        }
      });
    }
  }

  void _finishAction() {
    if (widget.autoMood) {
      _mode = WgPetAction.idle;
      _scheduleMood();
    } else {
      _mode = WgPetAction.idle;
    }
  }

  @override
  void dispose() {
    _moodTimer?.cancel();
    _restHoldTimer?.cancel();
    _clearSheets();
    _ticker.dispose();
    _clock.dispose();
    super.dispose();
  }

  WgPetPose _pose() {
    final double actProgress = _actDur.inMicroseconds == 0
        ? 0
        : ((_seconds - _actStart) * 1000000.0 / _actDur.inMicroseconds).clamp(
            0.0,
            1.0,
          );
    final double phase = switch (_mode) {
      WgPetAction.idle => (_seconds / 2.4) % 1,
      WgPetAction.walk => (_seconds * 1.15) % 1,
      WgPetAction.play => actProgress,
      WgPetAction.attack => actProgress,
      WgPetAction.hurt => actProgress,
      WgPetAction.win => actProgress,
      WgPetAction.evolve => actProgress,
      _ => actProgress,
    };
    return solvePetPose(
      action: _mode,
      seconds: _seconds,
      phase: phase,
      blink: _blinkValue,
      rig: _rig,
    );
  }

  @override
  Widget build(BuildContext context) {
    final WordGuardPetDef def = petDef(widget.petId);
    final double s = widget.size;

    Widget core = SizedBox(
      width: s,
      height: s,
      child: ValueListenableBuilder<double>(
        valueListenable: _clock,
        builder: (BuildContext context, double _, Widget? __) {
          final String? clip = _clip(_mode);
          final ui.Image? sheet = _quiet || clip == null
              ? null
              : _sheets['${widget.petId.name}_$clip'];
          if (sheet != null) {
            final double t =
                (_seconds - _actStart) * 1000000 / _actDur.inMicroseconds;
            return RepaintBoundary(
              child: CustomPaint(
                painter: ForestActionFrame(
                  sheet,
                  ((_mode == WgPetAction.rest ? t % 1 : t.clamp(0.0, 1.0)) * 25)
                      .floor(),
                ),
              ),
            );
          }
          final ui.Image? img = _image;
          if (img == null) {
            // 立绘还在解码，先用静态图占位
            return Image.asset(
              WordGuardAssets.petFull(widget.petId),
              fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => Center(
                child: Text(def.emoji, style: TextStyle(fontSize: s * 0.5)),
              ),
            );
          }
          return RepaintBoundary(
            child: CustomPaint(
              size: Size.square(s),
              foregroundPainter: _MomentProps(
                _mode,
                ((_seconds - _actStart) * 1000000 / _actDur.inMicroseconds)
                    .clamp(0.0, 1.0),
              ),
              painter: WgPetPainter(
                image: img,
                rig: _rig,
                pose: _pose(),
                zoom: 1.08,
              ),
            ),
          );
        },
      ),
    );

    if (widget.showDisc) {
      core = Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: <Widget>[
          Container(
            width: s,
            height: s,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: WgPalette.cream,
              border: Border.all(
                color: widget.halo ? WgPalette.gold : WgPalette.border,
                width: widget.halo ? 2.4 : 1.4,
              ),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.16),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
          ),
          core,
        ],
      );
    }

    return SizedBox(
      width: s,
      height: s,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: <Widget>[
          core,
          if (_mode == WgPetAction.rest) ...<Widget>[
            Positioned(
              right: s * 0.06,
              top: s * 0.02,
              child: _Bubble(
                text: 'z',
                size: s * 0.20 * (0.72 + 0.28 * math.sin(_seconds * 2.2)),
              ),
            ),
            Positioned(
              right: s * 0.20,
              top: -s * 0.06,
              child: _Bubble(text: 'z', size: s * 0.14),
            ),
          ],
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.text, required this.size});

  final String text;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: 0.85,
      child: Text(
        text,
        style: TextStyle(
          fontSize: size,
          fontWeight: FontWeight.w900,
          color: WgPalette.leafDark,
        ),
      ),
    );
  }
}

class _MomentProps extends CustomPainter {
  const _MomentProps(this.action, this.phase);
  final WgPetAction action;
  final double phase;
  @override
  void paint(Canvas canvas, Size size) {
    if (phase <= 0 || phase >= 1) return;
    final double k = math.sin(math.pi * phase).clamp(0.0, 1.0);
    final Paint pen = Paint()..strokeCap = StrokeCap.round;
    void tint(Color c) {
      pen.color = c.withValues(alpha: k);
    }

    canvas.save();
    canvas.scale(size.shortestSide / 100);
    switch (action) {
      case WgPetAction.write:
        tint(const Color(0xFFFFF7DE));
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(28, 72, 44, 23),
            const Radius.circular(3),
          ),
          pen,
        );
        tint(WgPalette.leafDark);
        pen.strokeWidth = 2;
        for (int i = 0; i < 3; i++) {
          final double y = 77 + i * 6;
          canvas.drawLine(
            Offset(33, y),
            Offset(33 + 31 * (phase * 3 - i).clamp(0, 1), y),
            pen,
          );
        }
        final Offset nib = Offset(
          33 + 31 * ((phase * 3) % 1),
          77 + 6 * (phase * 3).floorToDouble(),
        );
        tint(WgPalette.candy);
        canvas.drawLine(nib, nib.translate(13, -20), pen..strokeWidth = 5);
      case WgPetAction.think:
        tint(WgPalette.gold);
        for (int i = 0; i < 3; i++) {
          canvas.drawCircle(
            Offset(73 + i * 8.0, 20 - i * 5.0),
            2 + 2 * math.sin(math.pi * (phase * 3 - i).clamp(0, 1)),
            pen,
          );
        }
        if (phase > .5) {
          canvas.drawCircle(const Offset(89, 10), 7 * k, pen);
          canvas.drawLine(
            const Offset(87, 19),
            const Offset(91, 19),
            pen..strokeWidth = 2,
          );
        }
      case WgPetAction.trophy:
      case WgPetAction.win:
      case WgPetAction.evolve:
        canvas.translate(50, 58 - 46 * k);
        canvas.rotate(.16 * math.sin(phase * math.pi * 4));
        final Path star = Path();
        for (int i = 0; i < 10; i++) {
          final Offset v = Offset.fromDirection(
            -math.pi / 2 + i * math.pi / 5,
            (i.isEven ? 15 : 7) * k,
          );
          if (i == 0) {
            star.moveTo(v.dx, v.dy);
          } else {
            star.lineTo(v.dx, v.dy);
          }
        }
        star.close();
        tint(WgPalette.gold);
        canvas.drawPath(star, pen);
        tint(Colors.white);
        canvas.drawPath(
          star,
          pen
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.8,
        );
      case WgPetAction.read:
        canvas.translate(50, 92 - 11 * k);
        for (final double d in [-1.0, 1.0]) {
          final Path page = Path()
            ..moveTo(0, 1)
            ..lineTo(22 * d, -5)
            ..lineTo(22 * d, 11)
            ..lineTo(0, 17)
            ..close();
          tint(const Color(0xFFFFF5D9));
          canvas.drawPath(page, pen..style = PaintingStyle.fill);
          tint(WgPalette.leafDark);
          canvas.drawPath(
            page,
            pen
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2,
          );
          for (final double y in [5.0, 9.0]) {
            canvas.drawLine(
              Offset(4 * d, y),
              Offset(17 * d, y - 3),
              pen..strokeWidth = 1,
            );
          }
        }
        tint(WgPalette.candy);
        canvas.drawLine(
          const Offset(0, 1),
          Offset(math.cos(math.pi * phase) * 20, -12 * k),
          pen..strokeWidth = 2,
        );
      case WgPetAction.listen:
      case WgPetAction.speak:
        for (int j = 0; j < 3; j++) {
          tint(j == 1 ? Colors.white : WgPalette.gold);
          final double radius =
              8 + j * 5 + math.sin(phase * 4 * math.pi + j) * 2;
          canvas.drawArc(
            Rect.fromCircle(
              center: Offset(
                action == WgPetAction.listen ? 78 : 68,
                action == WgPetAction.listen ? 23 : 54,
              ),
              radius: radius,
            ),
            -.72,
            1.44,
            false,
            pen
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.8,
          );
        }
      case WgPetAction.collect:
        canvas.translate(
          58 + 14 * (1 - k),
          8 + 68 * Curves.easeOut.transform((phase * 1.7).clamp(0, 1)),
        );
        canvas.rotate(.28 * math.cos(phase * math.pi));
        final RRect card = RRect.fromRectAndRadius(
          const Rect.fromLTWH(-11, -13, 22, 26),
          const Radius.circular(4),
        );
        tint(Colors.white);
        canvas.drawRRect(card, pen);
        tint(WgPalette.leafDark);
        canvas.drawRRect(
          card,
          pen
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
        canvas.drawPath(
          Path()
            ..moveTo(-6, 0)
            ..lineTo(-1, 5)
            ..lineTo(7, -5),
          pen..strokeWidth = 3,
        );
      case WgPetAction.highFive:
      case WgPetAction.cheer:
        tint(action == WgPetAction.cheer ? WgPalette.candy : WgPalette.gold);
        for (int j = 0; j < 6; j++) {
          final angle = j * math.pi / 3;
          final center = Offset(80, 35 - 12 * phase);
          canvas.drawLine(
            center + Offset.fromDirection(angle, k * 6),
            center + Offset.fromDirection(angle, k * 14),
            pen..strokeWidth = 2.8,
          );
        }
      default:
        break;
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MomentProps old) =>
      old.phase != phase || old.action != action;
}
