import 'package:flutter/material.dart';

/// Keeps visited rail branches in the tree.
///
/// Hidden branches stay laid out. Opacity 0/1 is Flutter's fast path, so a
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

class _RailBranchSlot extends StatelessWidget {
  const _RailBranchSlot({required this.active, required this.child});

  final bool active;
  final Widget child;

  @override
  Widget build(BuildContext context) {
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
              child: RepaintBoundary(child: child),
            ),
          ),
        ),
      ),
    );
  }
}
