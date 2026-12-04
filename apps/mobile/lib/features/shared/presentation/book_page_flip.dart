import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 书页翻页效果，阅读场景共用。
///
/// - [BookFlipPage]：放进 `PageView.builder` 的 itemBuilder，页面跟着手势实时折起来，
///   适合绘本、分页后的段落阅读。
/// - [BookFlipSwipe]：内容是单页（内部还能纵向滚动），横向拖动时整页翻转，翻完换内容。
///   适合正文按章节纵向排版的阅读器。
abstract final class BookFlip {
  /// 折页最大角度，占 90° 的比例。0.92 留一点余量，避免完全看不见。
  static const double maxAngle = 0.92;

  /// 松手后翻页/回弹的时长。
  static const Duration turnDuration = Duration(milliseconds: 220);

  /// 位移超过页宽这个比例就翻页。
  static const double commitRatio = 0.22;

  /// 速度超过这个值（px/s）也翻页，快速轻扫也能翻。
  static const double commitVelocity = 700;
}

/// 跟着 [PageController] 折页的单页包装。
class BookFlipPage extends StatelessWidget {
  const BookFlipPage({
    super.key,
    required this.controller,
    required this.index,
    required this.child,
    this.pageInk,
  });

  final PageController controller;
  final int index;
  final Widget child;

  /// 纸张底色，用来画折边的阴影过渡；不传就用当前主题背景色。
  final Color? pageInk;

  double _delta() {
    if (!controller.hasClients || !controller.position.haveDimensions) {
      return 0;
    }
    return (controller.page ?? controller.initialPage.toDouble()) - index;
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (BuildContext context, Widget? _) {
        final double delta = _delta().clamp(-1.0, 1.0);
        if (delta.abs() < 0.0015) return child;

        // 向左翻（下一页）绕左缘转，向右翻（上一页）绕右缘转。
        final double angle = -delta * math.pi / 2 * BookFlip.maxAngle;
        final Alignment pivot = delta > 0
            ? Alignment.centerLeft
            : Alignment.centerRight;
        final double shade = (delta.abs() * 0.6).clamp(0.0, 0.6);

        return Transform(
          alignment: pivot,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.0012)
            ..rotateY(angle),
          child: Stack(
            fit: StackFit.passthrough,
            children: <Widget>[
              child,
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: delta > 0
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        end: delta > 0
                            ? Alignment.centerLeft
                            : Alignment.centerRight,
                        colors: <Color>[
                          Colors.black.withValues(alpha: shade),
                          Colors.black.withValues(alpha: 0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 单页内容的横向翻页：拖动时整页 3D 折起，翻过去后回调换内容再翻开。
class BookFlipSwipe extends StatefulWidget {
  const BookFlipSwipe({
    super.key,
    required this.child,
    this.onNext,
    this.onPrev,
    this.pageIndex,
    this.enabled = true,
    this.ink,
    this.haptic = true,
  });

  final Widget child;
  final VoidCallback? onNext;
  final VoidCallback? onPrev;

  /// 页码变化时重置动画状态（用于外部按钮翻页时同步）。
  final int? pageIndex;
  final bool enabled;
  final Color? ink;
  final bool haptic;

  @override
  State<BookFlipSwipe> createState() => _BookFlipSwipeState();
}

class _BookFlipSwipeState extends State<BookFlipSwipe>
    with SingleTickerProviderStateMixin {
  late final AnimationController _turn = AnimationController(
    vsync: this,
    duration: BookFlip.turnDuration,
  );

  /// 1 = 下一页（向左翻），-1 = 上一页。
  int _direction = 1;

  /// true 表示正在从折起的位置翻开新的一页。
  bool _unfolding = false;

  bool get _active => _turn.value > 0.001;

  @override
  void didUpdateWidget(covariant BookFlipSwipe old) {
    super.didUpdateWidget(old);
    if (old.pageIndex != widget.pageIndex && _active) {
      // 外部（按钮/进度条）已经换页，直接收掉动画。
      _turn.value = 0;
      _unfolding = false;
    }
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  void _onDragStart(DragStartDetails _) {
    if (!widget.enabled) return;
    _turn.stop();
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (!widget.enabled) return;
    final double width = context.size?.width ?? 1;
    final double delta = details.primaryDelta ?? 0;
    if (delta == 0) return;
    if (_turn.value == 0) {
      _unfolding = false;
      _direction = delta < 0 ? 1 : -1;
    }
    _turn.value = (_turn.value + (-delta / width) * _direction).clamp(0.0, 1.0);
  }

  void _onDragEnd(DragEndDetails details) {
    if (!widget.enabled) return;
    final double velocity = details.primaryVelocity ?? 0;
    final bool fastEnough =
        velocity.abs() > BookFlip.commitVelocity &&
        velocity.sign == -_direction.toDouble();
    final bool farEnough = _turn.value > BookFlip.commitRatio;
    if (farEnough || fastEnough) {
      _commit();
    } else {
      _turn.reverse().whenComplete(() => _unfolding = false);
    }
  }

  Future<void> _commit() async {
    final int direction = _direction;
    await _turn.animateTo(1, curve: Curves.easeOutCubic);
    if (!mounted) return;
    if (widget.haptic) {
      unawaitedHaptic();
    }
    if (direction > 0) {
      widget.onNext?.call();
    } else {
      widget.onPrev?.call();
    }
    _unfolding = true;
    await _turn.animateBack(0, curve: Curves.easeOutCubic);
    if (mounted) setState(() => _unfolding = false);
  }

  void unawaitedHaptic() {
    HapticFeedback.selectionClick().catchError((Object _) {});
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: _onDragStart,
      onHorizontalDragUpdate: _onDragUpdate,
      onHorizontalDragEnd: _onDragEnd,
      onHorizontalDragCancel: () => _turn.reverse(),
      child: AnimatedBuilder(
        animation: _turn,
        builder: (BuildContext context, Widget? child) {
          final double t = _turn.value;
          if (t <= 0.001) return child!;
          // 折起阶段：贴着拖拽方向转；翻开阶段：新页从对面落下来。
          final double signed = _unfolding ? -t : t * _direction;
          final double angle = -signed * math.pi / 2 * BookFlip.maxAngle;
          final Alignment pivot = signed > 0
              ? Alignment.centerLeft
              : Alignment.centerRight;
          final double shade = (t * 0.5).clamp(0.0, 0.5);
          return Transform(
            alignment: pivot,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.0012)
              ..rotateY(angle),
            child: Stack(
              fit: StackFit.passthrough,
              children: <Widget>[
                child!,
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: signed > 0
                              ? Alignment.centerRight
                              : Alignment.centerLeft,
                          end: signed > 0
                              ? Alignment.centerLeft
                              : Alignment.centerRight,
                          colors: <Color>[
                            Colors.black.withValues(alpha: shade),
                            Colors.black.withValues(alpha: 0),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
        child: widget.child,
      ),
    );
  }
}

/// 翻页提示条：左右小箭头 + 页码，三个阅读器共用同一套视觉。
class BookPageHint extends StatelessWidget {
  const BookPageHint({
    super.key,
    required this.index,
    required this.total,
    this.onPrev,
    this.onNext,
    this.label,
    this.color,
  });

  final int index;
  final int total;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;
  final String? label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final Color ink = color ?? Theme.of(context).colorScheme.onSurface;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        IconButton(
          tooltip: '上一页',
          visualDensity: VisualDensity.compact,
          onPressed: index > 0 ? onPrev : null,
          icon: Icon(Icons.chevron_left_rounded, color: ink),
        ),
        Text(
          label ?? '${index + 1} / $total',
          style: TextStyle(
            color: ink.withValues(alpha: 0.66),
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
        IconButton(
          tooltip: '下一页',
          visualDensity: VisualDensity.compact,
          onPressed: index < total - 1 ? onNext : null,
          icon: Icon(Icons.chevron_right_rounded, color: ink),
        ),
      ],
    );
  }
}
