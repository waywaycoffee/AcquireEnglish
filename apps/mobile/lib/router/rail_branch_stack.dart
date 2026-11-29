import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Keeps visited rail branches mounted, but does not lay out the hidden ones.
///
/// [IndexedStack] / [Offstage] still lay out inactive children, so switching
/// back onto a heavy tab would pay that layout again. This slot skips layout
/// and paint until the branch is the current one.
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
          _SkipLayoutSlot(
            active: i == index,
            child: TickerMode(
              enabled: i == index,
              child: ExcludeSemantics(
                excluding: i != index,
                child: children[i],
              ),
            ),
          ),
      ],
    );
  }
}

class _SkipLayoutSlot extends SingleChildRenderObjectWidget {
  const _SkipLayoutSlot({required this.active, required super.child});

  final bool active;

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _RenderSkipLayoutSlot(active: active);
  }

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSkipLayoutSlot renderObject,
  ) {
    renderObject.active = active;
  }
}

class _RenderSkipLayoutSlot extends RenderProxyBox {
  _RenderSkipLayoutSlot({required bool active, RenderBox? child})
    : _active = active,
      super(child);

  bool _active;

  bool get active => _active;

  set active(bool value) {
    if (value == _active) return;
    _active = value;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    final RenderBox? child = this.child;
    if (!_active || child == null) {
      size = constraints.biggest;
      return;
    }
    child.layout(constraints, parentUsesSize: true);
    size = constraints.biggest;
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    return _active && super.hitTest(result, position: position);
  }

  @override
  bool paintsChild(RenderBox child) {
    assert(child.parent == this);
    return _active;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!_active) return;
    super.paint(context, offset);
  }
}
