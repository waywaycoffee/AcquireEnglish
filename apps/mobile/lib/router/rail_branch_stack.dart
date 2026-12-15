import 'package:flutter/material.dart';

/// Keeps visited rail branches in the tree.
///
/// Hidden branches stay laid out behind repaint boundaries, so a
/// return visit composites the existing layer instead of laying the catalog
/// out again. [RailBranchActive] lets a heavy page return its last child
/// while it is offstage, so a provider tick on a hidden tab does not rebuild
/// that tab on the frame the user is looking at.
class RailBranchStack extends StatelessWidget {
  const RailBranchStack({
    required this.index,
    required this.children,
    super.key,
  });

  final int index;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        for (int i = 0; i < children.length; i++)
          _RailBranchSlot(
            active: i == index,
            child: children[i],
          ),
      ],
    );
  }
}

class RailBranchActive extends InheritedWidget {
  const RailBranchActive({
    required this.active,
    required super.child,
    super.key,
  });

  final bool active;

  static bool of(BuildContext context) {
    final RailBranchActive? scope = context
        .dependOnInheritedWidgetOfExactType<RailBranchActive>();
    return scope?.active ?? true;
  }

  @override
  bool updateShouldNotify(RailBranchActive oldWidget) =>
      active != oldWidget.active;
}

class _RailBranchSlot extends StatefulWidget {
  const _RailBranchSlot({required this.active, required this.child});

  final bool active;
  final Widget child;

  @override
  State<_RailBranchSlot> createState() => _RailBranchSlotState();
}

class _RailBranchSlotState extends State<_RailBranchSlot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
    value: 1,
  );
  late final Animation<Offset> _position = Tween<Offset>(
    begin: const Offset(0, 0.012),
    end: Offset.zero,
  ).chain(CurveTween(curve: Curves.easeOutCubic)).animate(_controller);

  @override
  void didUpdateWidget(_RailBranchSlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active == oldWidget.active) return;
    if (widget.active && !MediaQuery.disableAnimationsOf(context)) {
      _controller.forward(from: 0);
    } else {
      _controller.value = 1;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) _controller.value = 1;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool active = widget.active;
    return IgnorePointer(
      ignoring: !active,
      child: TickerMode(
        enabled: active,
        child: ExcludeSemantics(
          excluding: !active,
          child: RailBranchActive(
            active: active,
            // Offstage skips painting hidden rails (Opacity(0) still composited
            // and was a steady GPU tax after visiting several tabs).
            child: Offstage(
              offstage: !active,
              child: SlideTransition(
                position: _position,
                child: RepaintBoundary(child: widget.child),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
