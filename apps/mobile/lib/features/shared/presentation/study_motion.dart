import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Key by photo and lemma. Reordering the same result must not replay it.
class LabelReveal extends StatelessWidget {
  const LabelReveal({super.key, required this.index, required this.child});
  final int index;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final int delay = index.clamp(0, 3) * 38;
    final int total = 240 + delay;
    return TweenAnimationBuilder<double>(
      duration: Duration(milliseconds: total),
      tween: Tween<double>(begin: 0, end: 1),
      child: child,
      builder: (BuildContext context, double t, Widget? child) {
        final double u = ((t * total - delay) / 240).clamp(0.0, 1.0);
        final double scale = Curves.easeOutBack.transform(u);
        return Transform.translate(
          offset: Offset(0, 8 * (1 - scale)),
          child: Transform.scale(
            scale: .84 + .16 * scale,
            child: Opacity(
              opacity: .24 + .76 * Curves.easeOut.transform(u),
              child: child,
            ),
          ),
        );
      },
    );
  }
}

/// Keep a single page controller and cloze editor alive during chapter changes.
class NovelShot extends StatefulWidget {
  const NovelShot({super.key, required this.chapter, required this.child});
  final int chapter;
  final Widget child;
  @override
  State<NovelShot> createState() => _NovelShotState();
}

class _NovelShotState extends State<NovelShot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _clock = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 340),
    value: 1,
  );
  double direction = 1;
  bool quiet = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    quiet = MediaQuery.disableAnimationsOf(context);
    if (quiet) _clock.value = 1;
  }

  @override
  void didUpdateWidget(NovelShot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.chapter == widget.chapter || quiet) return;
    direction = widget.chapter > oldWidget.chapter ? 1 : -1;
    _clock.forward(from: 0);
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ClipRect(
    child: AnimatedBuilder(
      animation: _clock,
      child: widget.child,
      builder: (BuildContext context, Widget? child) {
        final double left = 1 - Curves.easeOutCubic.transform(_clock.value);
        return Transform.translate(
          offset: Offset(36 * direction * left, 0),
          child: Transform.scale(
            scale: 1 + .035 * left,
            alignment: Alignment.topCenter,
            child: Opacity(opacity: 1 - .72 * left, child: child),
          ),
        );
      },
    ),
  );
}

/// A drag is a preview, not a grade. It commits once on release, or springs back.
class StudySwipe extends StatefulWidget {
  const StudySwipe({
    super.key,
    required this.child,
    required this.onSwipe,
    this.enabled = true,
  });
  final Widget child;
  final ValueChanged<int> onSwipe;
  final bool enabled;
  @override
  State<StudySwipe> createState() => _StudySwipeState();
}

class _StudySwipeState extends State<StudySwipe>
    with SingleTickerProviderStateMixin {
  late final AnimationController _return = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 170),
    value: 1,
  );
  double dx = 0;
  void _reset() {
    if (dx == 0) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      dx = 0;
      _return.value = 1;
    } else {
      _return.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _return.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool quiet = MediaQuery.disableAnimationsOf(context);
    if (!widget.enabled) return widget.child;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragStart: (_) {
        _return.stop();
        dx = 0;
        _return.value = 0;
      },
      onHorizontalDragUpdate: (DragUpdateDetails details) {
        dx += details.delta.dx;
        if (!quiet) setState(() {});
      },
      onHorizontalDragCancel: _reset,
      onHorizontalDragEnd: (DragEndDetails details) {
        final double width = context.size?.width ?? 320;
        final double velocity = details.primaryVelocity ?? 0;
        final bool flick =
            velocity.abs() > 650 && velocity * dx > 0 && dx.abs() > 12;
        final bool commit = dx.abs() >= math.min(width * .22, 76) || flick;
        final int step = dx < 0 ? 1 : -1;
        _reset();
        if (commit) widget.onSwipe(step);
      },
      child: quiet
          ? widget.child
          : AnimatedBuilder(
              animation: _return,
              child: widget.child,
              builder: (BuildContext context, Widget? child) {
                final double shift =
                    dx.clamp(-115.0, 115.0) *
                    .34 *
                    (1 - Curves.easeOutCubic.transform(_return.value));
                return Transform.translate(
                  offset: Offset(shift, 0),
                  child: Transform.rotate(angle: shift * .0012, child: child),
                );
              },
            ),
    );
  }
}

/// Presentation only. Call after the backing store confirms a new favorite.
void showFavoriteFlight(BuildContext source, String word) {
  if (!source.mounted || MediaQuery.disableAnimationsOf(source)) return;
  final OverlayState? overlay = Overlay.maybeOf(source, rootOverlay: true);
  final RenderObject? origin = source.findRenderObject();
  final RenderObject? host = overlay?.context.findRenderObject();
  if (overlay == null ||
      origin is! RenderBox ||
      host is! RenderBox ||
      !origin.hasSize ||
      !host.hasSize ||
      !origin.attached ||
      !host.attached) {
    return;
  }
  final Offset start = host.globalToLocal(
    origin.localToGlobal(origin.size.center(Offset.zero)),
  );
  if (!start.isFinite) return;
  final double top = MediaQuery.paddingOf(source).top + 36;
  final Offset end = Offset(host.size.width - 40, top);
  final Offset mid = Offset(
    (start.dx + end.dx) * .5 - 26,
    math.max(top, (start.dy + end.dy) * .5 - 110),
  );
  final ColorScheme colors = Theme.of(source).colorScheme;
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (BuildContext context) => Positioned.fill(
      child: IgnorePointer(
        child: ExcludeSemantics(
          child: TweenAnimationBuilder<double>(
            duration: const Duration(milliseconds: 620),
            tween: Tween<double>(begin: 0, end: 1),
            onEnd: () {
              entry
                ..remove()
                ..dispose();
            },
            builder: (BuildContext context, double t, _) {
              final double u = Curves.easeInOutCubic.transform(
                (t / .74).clamp(0.0, 1.0),
              );
              final Offset at = Offset.lerp(
                Offset.lerp(start, mid, u),
                Offset.lerp(mid, end, u),
                u,
              )!;
              final double bump = math.sin(
                math.pi * ((t - .62) / .38).clamp(0.0, 1.0),
              );
              return Stack(
                children: <Widget>[
                  Positioned(
                    left: end.dx - 22,
                    top: end.dy - 22,
                    child: Opacity(
                      opacity: ((1 - t) * 6).clamp(0.0, 1.0),
                      child: Transform.scale(
                        scale: 1 + .2 * bump,
                        child: CircleAvatar(
                          radius: 22,
                          backgroundColor: colors.primary,
                          foregroundColor: colors.onPrimary,
                          child: Icon(
                            u < 1
                                ? Icons.bookmark_border_rounded
                                : Icons.bookmark_added_rounded,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (u < 1)
                    Positioned(
                      left: (at.dx - 58).clamp(
                        0.0,
                        math.max(0, host.size.width - 116),
                      ),
                      top: at.dy - 18,
                      width: 116,
                      child: Transform.scale(
                        scale: 1 - .8 * u,
                        child: Material(
                          color: colors.primaryContainer,
                          elevation: 3,
                          borderRadius: BorderRadius.circular(18),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 7,
                            ),
                            child: Text(
                              word,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: colors.onPrimaryContainer,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );
  overlay.insert(entry);
}

/// Adjacent pages share the scroll clock. No extra reader or gesture detector.
class NovelPage extends StatelessWidget {
  const NovelPage({
    super.key,
    required this.controller,
    required this.index,
    required this.child,
  });
  final PageController controller;
  final int index;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return AnimatedBuilder(
      animation: controller,
      child: RepaintBoundary(child: child),
      builder: (BuildContext context, Widget? content) {
        // Keep the exact same subtree while the page leaves and settles.
        // A conditional wrapper would reset the inner list's scroll offset.
        final double delta =
            controller.positions.length == 1 &&
                controller.position.haveDimensions
            ? ((controller.page ?? index.toDouble()) - index).clamp(-1.0, 1.0)
            : 0;
        // Keep paragraphs at native scale. A full-page alpha layer and
        // resampled glyphs are expensive on the first swipe after idle.
        final double pixels = MediaQuery.devicePixelRatioOf(context);
        final double shift = (delta * 36 * pixels).round() / pixels;
        return ClipRect(
          child: Transform.translate(offset: Offset(shift, 0), child: content),
        );
      },
    );
  }
}
