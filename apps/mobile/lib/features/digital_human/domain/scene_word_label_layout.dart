import 'dart:math' as math;
import 'dart:ui' show Offset, Rect, Size;

import 'scene_word_label.dart';

/// One floating chip after collision-aware placement.
class PlacedSceneWordLabel {
  const PlacedSceneWordLabel({
    required this.label,
    required this.anchor,
    required this.rect,
  });

  final SceneWordLabel label;

  /// Object point in canvas pixels (from normalized anchor).
  final Offset anchor;

  /// Chip bounds in canvas pixels (top-left origin).
  final Rect rect;

  /// True when the chip center drifted far enough to need a leader line.
  bool get needsLeader {
    final Offset center = rect.center;
    final double dx = center.dx - anchor.dx;
    final double dy = center.dy - anchor.dy;
    return dx * dx + dy * dy > 28 * 28;
  }
}

/// Minimal padding stand-in so this domain helper stays Flutter-widget free.
class EdgeInsetsLike {
  const EdgeInsetsLike(this.left, this.top, this.right, this.bottom);

  final double left;
  final double top;
  final double right;
  final double bottom;
}

/// Lays out scene-word chips so their rectangles do not overlap.
///
/// 1. Seed each chip near its object anchor (prefer above).
/// 2. Try alternate side / spiral slots until free.
/// 3. Force-directed pairwise separation with soft pull toward the anchor.
/// 4. Final vertical stack fallback for any residual collisions.
List<PlacedSceneWordLabel> layoutSceneWordLabels({
  required List<SceneWordLabel> labels,
  required Size canvasSize,
  required Size Function(SceneWordLabel label) measure,
  double gap = 6,
  EdgeInsetsLike padding = const EdgeInsetsLike(8, 8, 8, 56),
}) {
  if (labels.isEmpty || canvasSize.width <= 0 || canvasSize.height <= 0) {
    return const <PlacedSceneWordLabel>[];
  }

  final double minX = padding.left;
  final double minY = padding.top;
  final double maxX = math.max(minX, canvasSize.width - padding.right);
  final double maxY = math.max(minY, canvasSize.height - padding.bottom);
  final double usableW = math.max(24, maxX - minX);
  final double usableH = math.max(18, maxY - minY);

  final List<_Pending> pending = <_Pending>[
    for (final SceneWordLabel label in labels)
      _Pending(
        label: label,
        size: Size(
          math.min(measure(label).width, usableW),
          math.min(measure(label).height, usableH),
        ),
        anchor: Offset(
          label.anchorX.clamp(0.0, 1.0) * canvasSize.width,
          label.anchorY.clamp(0.0, 1.0) * canvasSize.height,
        ),
      ),
  ]..sort((_Pending a, _Pending b) {
      final int byY = a.anchor.dy.compareTo(b.anchor.dy);
      if (byY != 0) return byY;
      return a.anchor.dx.compareTo(b.anchor.dx);
    });

  final List<Rect> rects = <Rect>[];
  for (final _Pending item in pending) {
    Rect? chosen;
    for (final Offset tip in _candidateTips(item.anchor, item.size)) {
      final Rect rect = _clampRect(
        Rect.fromLTWH(
          tip.dx - item.size.width / 2,
          tip.dy - item.size.height / 2,
          item.size.width,
          item.size.height,
        ),
        minX,
        minY,
        maxX,
        maxY,
      );
      if (!_collides(rect, rects, gap)) {
        chosen = rect;
        break;
      }
    }
    chosen ??= _clampRect(
      Rect.fromLTWH(
        item.anchor.dx - item.size.width / 2,
        item.anchor.dy - item.size.height - 10,
        item.size.width,
        item.size.height,
      ),
      minX,
      minY,
      maxX,
      maxY,
    );
    rects.add(chosen);
  }

  _forceSeparate(
    rects: rects,
    anchors: <Offset>[for (final _Pending p in pending) p.anchor],
    gap: gap,
    minX: minX,
    minY: minY,
    maxX: maxX,
    maxY: maxY,
  );
  _stackResiduals(
    rects: rects,
    gap: gap,
    minX: minX,
    minY: minY,
    maxX: maxX,
    maxY: maxY,
  );

  return <PlacedSceneWordLabel>[
    for (int i = 0; i < pending.length; i++)
      PlacedSceneWordLabel(
        label: pending[i].label,
        anchor: pending[i].anchor,
        rect: rects[i],
      ),
  ];
}

class _Pending {
  const _Pending({
    required this.label,
    required this.size,
    required this.anchor,
  });

  final SceneWordLabel label;
  final Size size;
  final Offset anchor;
}

List<Offset> _candidateTips(Offset anchor, Size size) {
  final double h = size.height;
  final double w = size.width;
  return <Offset>[
    Offset(anchor.dx, anchor.dy - h / 2 - 12),
    Offset(anchor.dx + w * 0.55, anchor.dy - h / 2 - 4),
    Offset(anchor.dx - w * 0.55, anchor.dy - h / 2 - 4),
    Offset(anchor.dx + w * 0.65, anchor.dy),
    Offset(anchor.dx - w * 0.65, anchor.dy),
    Offset(anchor.dx, anchor.dy + h / 2 + 12),
    Offset(anchor.dx + w * 0.45, anchor.dy + h / 2 + 8),
    Offset(anchor.dx - w * 0.45, anchor.dy + h / 2 + 8),
    Offset(anchor.dx + w * 0.85, anchor.dy - h - 10),
    Offset(anchor.dx - w * 0.85, anchor.dy - h - 10),
    Offset(anchor.dx + w * 0.85, anchor.dy + h + 10),
    Offset(anchor.dx - w * 0.85, anchor.dy + h + 10),
    for (int ring = 1; ring <= 6; ring++)
      for (int i = 0; i < 12; i++)
        Offset(
          anchor.dx + math.cos(i * math.pi / 6) * (16.0 + ring * 20),
          anchor.dy + math.sin(i * math.pi / 6) * (14.0 + ring * 16) - 6,
        ),
  ];
}

bool _collides(Rect candidate, List<Rect> placed, double gap) {
  final Rect inflated = candidate.inflate(gap / 2);
  for (final Rect other in placed) {
    if (inflated.overlaps(other.inflate(gap / 2))) return true;
  }
  return false;
}

Rect _clampRect(
  Rect rect,
  double minX,
  double minY,
  double maxX,
  double maxY,
) {
  double left = rect.left;
  double top = rect.top;
  if (left < minX) left = minX;
  if (top < minY) top = minY;
  if (left + rect.width > maxX) left = maxX - rect.width;
  if (top + rect.height > maxY) top = maxY - rect.height;
  if (left < minX) left = minX;
  if (top < minY) top = minY;
  return Rect.fromLTWH(left, top, rect.width, rect.height);
}

void _forceSeparate({
  required List<Rect> rects,
  required List<Offset> anchors,
  required double gap,
  required double minX,
  required double minY,
  required double maxX,
  required double maxY,
}) {
  for (int pass = 0; pass < 48; pass++) {
    bool moved = false;
    for (int i = 0; i < rects.length; i++) {
      for (int j = i + 1; j < rects.length; j++) {
        final Rect a = rects[i].inflate(gap / 2);
        final Rect b = rects[j].inflate(gap / 2);
        if (!a.overlaps(b)) continue;

        final double overlapX =
            math.min(a.right, b.right) - math.max(a.left, b.left);
        final double overlapY =
            math.min(a.bottom, b.bottom) - math.max(a.top, b.top);
        if (overlapX <= 0 || overlapY <= 0) continue;

        Offset delta;
        if (overlapX < overlapY) {
          final double dir =
              rects[i].center.dx <= rects[j].center.dx ? -1.0 : 1.0;
          delta = Offset((overlapX / 2 + 1) * dir, 0);
        } else {
          final double dir =
              rects[i].center.dy <= rects[j].center.dy ? -1.0 : 1.0;
          delta = Offset(0, (overlapY / 2 + 1) * dir);
        }

        // Prefer moving the chip farther from its own anchor.
        final double distI = (rects[i].center - anchors[i]).distance;
        final double distJ = (rects[j].center - anchors[j]).distance;
        if (distI <= distJ) {
          rects[j] = _clampRect(
            rects[j].shift(Offset(-delta.dx, -delta.dy)),
            minX,
            minY,
            maxX,
            maxY,
          );
        } else {
          rects[i] = _clampRect(
            rects[i].shift(delta),
            minX,
            minY,
            maxX,
            maxY,
          );
        }
        moved = true;
      }
    }

    // Soft spring toward preferred tip above the object.
    for (int i = 0; i < rects.length; i++) {
      final Offset preferred = Offset(
        anchors[i].dx,
        anchors[i].dy - rects[i].height / 2 - 12,
      );
      final Offset center = rects[i].center;
      final Offset pull = (preferred - center) * 0.04;
      if (pull.distance < 0.15) continue;
      final Rect next = _clampRect(
        rects[i].shift(pull),
        minX,
        minY,
        maxX,
        maxY,
      );
      if (next != rects[i] && !_collides(next, _without(rects, i), gap)) {
        rects[i] = next;
        moved = true;
      }
    }
    if (!moved) break;
  }
}

List<Rect> _without(List<Rect> rects, int skip) {
  return <Rect>[
    for (int i = 0; i < rects.length; i++)
      if (i != skip) rects[i],
  ];
}

void _stackResiduals({
  required List<Rect> rects,
  required double gap,
  required double minX,
  required double minY,
  required double maxX,
  required double maxY,
}) {
  final List<int> order = List<int>.generate(rects.length, (int i) => i)
    ..sort((int a, int b) {
      final int byY = rects[a].top.compareTo(rects[b].top);
      if (byY != 0) return byY;
      return rects[a].left.compareTo(rects[b].left);
    });

  for (int pass = 0; pass < rects.length * 3; pass++) {
    bool moved = false;
    for (int oi = 0; oi < order.length; oi++) {
      for (int oj = oi + 1; oj < order.length; oj++) {
        final int i = order[oi];
        final int j = order[oj];
        final Rect a = rects[i].inflate(gap / 2);
        final Rect b = rects[j].inflate(gap / 2);
        if (!a.overlaps(b)) continue;

        final double targetTop = rects[i].bottom + gap;
        if (targetTop + rects[j].height <= maxY) {
          rects[j] = _clampRect(
            Rect.fromLTWH(
              rects[j].left,
              targetTop,
              rects[j].width,
              rects[j].height,
            ),
            minX,
            minY,
            maxX,
            maxY,
          );
          moved = true;
          continue;
        }

        final double targetLeft = rects[i].right + gap;
        if (targetLeft + rects[j].width <= maxX) {
          rects[j] = _clampRect(
            Rect.fromLTWH(
              targetLeft,
              rects[j].top,
              rects[j].width,
              rects[j].height,
            ),
            minX,
            minY,
            maxX,
            maxY,
          );
          moved = true;
          continue;
        }

        // Last resort: park against the left/right gutter in a column.
        final double gutterLeft = minX;
        double stackTop = minY;
        for (int k = 0; k < j; k++) {
          if ((rects[k].left - gutterLeft).abs() < 2) {
            stackTop = math.max(stackTop, rects[k].bottom + gap);
          }
        }
        if (stackTop + rects[j].height <= maxY) {
          rects[j] = _clampRect(
            Rect.fromLTWH(
              gutterLeft,
              stackTop,
              rects[j].width,
              rects[j].height,
            ),
            minX,
            minY,
            maxX,
            maxY,
          );
          moved = true;
        }
      }
    }
    if (!moved) break;
  }
}
