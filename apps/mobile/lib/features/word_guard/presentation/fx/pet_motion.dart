import 'package:flutter/material.dart';

/// 宠物动作控制器：把待机 / 攻击 / 受击 / 拖起四种状态交给程序合成，
/// 不依赖帧动画素材（见 design/game-replica/presentation-spec.md 第三节）。
class PetMotionController extends ChangeNotifier {
  bool _lifted = false;
  int _attackTick = 0;
  int _hitTick = 0;

  bool get lifted => _lifted;
  int get attackTick => _attackTick;
  int get hitTick => _hitTick;

  void setLifted(bool value) {
    if (_lifted == value) return;
    _lifted = value;
    notifyListeners();
  }

  /// 攻击：一次性前冲，260ms。
  void attack() {
    _attackTick++;
    notifyListeners();
  }

  /// 受击：180ms 闪白 + 挤压。
  void hit() {
    _hitTick++;
    notifyListeners();
  }
}

/// 宠物动作表现：待机呼吸 + 攻击前冲 + 受击挤压 + 拖起抬升。
class PetMotion extends StatefulWidget {
  const PetMotion({
    required this.child,
    this.controller,
    this.size = 72,
    this.attackDirection = const Offset(0, -0.25),
    super.key,
  });

  final Widget child;
  final PetMotionController? controller;
  final double size;

  /// 攻击位移方向，按战场朝向传（默认朝上）。
  final Offset attackDirection;

  @override
  State<PetMotion> createState() => _PetMotionState();
}

class _PetMotionState extends State<PetMotion> with TickerProviderStateMixin {
  late final AnimationController _idle = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  )..repeat(reverse: true);
  late final AnimationController _attack = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  );
  late final AnimationController _hit = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
  );
  late final AnimationController _lift = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 160),
  );

  int _lastAttack = 0;
  int _lastHit = 0;
  bool _lastLifted = false;

  @override
  void initState() {
    super.initState();
    widget.controller?.addListener(_onController);
    _lastAttack = widget.controller?.attackTick ?? 0;
    _lastHit = widget.controller?.hitTick ?? 0;
  }

  @override
  void didUpdateWidget(PetMotion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?.removeListener(_onController);
      widget.controller?.addListener(_onController);
    }
  }

  @override
  void dispose() {
    widget.controller?.removeListener(_onController);
    _idle.dispose();
    _attack.dispose();
    _hit.dispose();
    _lift.dispose();
    super.dispose();
  }

  void _onController() {
    final PetMotionController? c = widget.controller;
    if (c == null) return;
    if (c.attackTick != _lastAttack) {
      _lastAttack = c.attackTick;
      _attack.forward(from: 0);
    }
    if (c.hitTick != _lastHit) {
      _lastHit = c.hitTick;
      _hit.forward(from: 0);
    }
    if (c.lifted != _lastLifted) {
      _lastLifted = c.lifted;
      if (c.lifted) {
        _lift.forward();
      } else {
        _lift.reverse();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool reduceMotion = MediaQuery.of(context).disableAnimations;
    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[_idle, _attack, _hit, _lift]),
      builder: (BuildContext context, Widget? child) {
        final double breathe = reduceMotion ? 0 : _idle.value;
        final double attackT = _attack.value;
        final double hitT = _hit.value;

        // 待机：1.00 → 1.025 竖向呼吸，配合 1.5px 上下浮动。
        final double idleScaleY = 1 + 0.025 * breathe;
        final double idleScaleX = 1 - 0.012 * breathe;
        final double bob = -1.5 * breathe;

        // 攻击：前 35% 冲出，后 65% 回位，带 8% 过冲。
        double lunge = 0;
        if (attackT > 0 && attackT < 1) {
          lunge = attackT < 0.35
              ? Curves.easeOutCubic.transform(attackT / 0.35)
              : 1 - Curves.easeOutBack.transform((attackT - 0.35) / 0.65);
        }

        // 受击：压扁 12% 后回弹，并闪白。
        final double squash = hitT == 0 ? 1 : 1 - 0.12 * (1 - hitT);

        final double liftT = _lift.value;
        final double liftScale = 1 + 0.10 * liftT;

        return Transform.translate(
          offset: Offset(
            widget.attackDirection.dx * lunge * 10,
            widget.attackDirection.dy * lunge * 10 + bob - 4 * liftT,
          ),
          child: Transform.scale(
            scaleX: idleScaleX * liftScale * squash,
            scaleY: idleScaleY * liftScale * (2 - squash),
            child: Stack(
              alignment: Alignment.center,
              children: <Widget>[
                child ?? const SizedBox.shrink(),
                if (hitT > 0 && hitT < 1)
                  IgnorePointer(
                    child: Opacity(
                      opacity: 0.55 * (1 - hitT),
                      child: Container(
                        width: widget.size,
                        height: widget.size,
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
      child: widget.child,
    );
  }
}