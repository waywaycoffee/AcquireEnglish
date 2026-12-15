import 'package:flutter/widgets.dart';

// A new route can enter while the previous one is still animating out.
final ValueNotifier<int> _visibleCoaches = ValueNotifier<int>(0);

/// Keeps shell shortcuts away from the lesson, including embedded video sheets.
class CoachSurface extends StatefulWidget {
  const CoachSurface({super.key, required this.child});

  final Widget child;

  @override
  State<CoachSurface> createState() => _CoachSurfaceState();
}

class _CoachSurfaceState extends State<CoachSurface> {
  bool _visible = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Offstage navigator branches remain mounted with tickers disabled.
    _setVisible(TickerMode.valuesOf(context).enabled);
  }

  void _setVisible(bool visible) {
    if (_visible == visible) return;
    _visible = visible;
    // The shell is above the navigator. Update it outside build/dispose.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _visibleCoaches.value += visible ? 1 : -1;
    });
  }

  @override
  void dispose() {
    _setVisible(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Preserve the pet and companion state and stop their animations while hidden.
class CoachOverlayGate extends StatelessWidget {
  const CoachOverlayGate({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: _visibleCoaches,
    child: child,
    builder: (BuildContext context, int count, Widget? child) => Offstage(
      offstage: count > 0,
      child: TickerMode(enabled: count == 0, child: child!),
    ),
  );
}
