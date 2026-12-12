import 'package:flutter/material.dart';

/// One video the 看看 feed can swipe to. Episodes of a 合集 stay behind it.
class WatchSwipeStop {
  const WatchSwipeStop({
    required this.courseId,
    required this.episodeId,
    required this.title,
  });

  final String courseId;
  final String episodeId;
  final String title;
}

enum WatchSwipeMove { none, next, previous }

/// The queue opened from 看看. Side drags on the player stay volume and
/// brightness; a vertical move in the center band steps this queue.
class WatchSwipeSession {
  static List<WatchSwipeStop> stops = const <WatchSwipeStop>[];
  static int index = 0;

  static void arm(List<WatchSwipeStop> next, int start) {
    stops = next;
    index = next.isEmpty ? 0 : start.clamp(0, next.length - 1);
  }

  static bool handles(String episodeId) {
    if (index < 0 || index >= stops.length) return false;
    return stops[index].episodeId == episodeId;
  }

  static bool get hasNext => index + 1 < stops.length;

  static bool get hasPrevious => index > 0;

  static WatchSwipeStop? step(WatchSwipeMove move) {
    if (move == WatchSwipeMove.none || stops.isEmpty) return null;
    final int next = index + (move == WatchSwipeMove.next ? 1 : -1);
    if (next < 0 || next >= stops.length) return null;
    index = next;
    return stops[next];
  }
}

/// Center of the video, mostly vertical, and long enough to count as a page.
WatchSwipeMove watchSwipeMove({
  required Offset start,
  required Offset delta,
  required Size size,
}) {
  if (size.width <= 0 || size.height <= 0) return WatchSwipeMove.none;
  final double centerLeft = size.width * 0.32;
  final double centerRight = size.width * 0.68;
  if (start.dx < centerLeft || start.dx > centerRight) {
    return WatchSwipeMove.none;
  }
  if (delta.dy.abs() < 72) return WatchSwipeMove.none;
  if (delta.dy.abs() < delta.dx.abs() * 1.3) return WatchSwipeMove.none;
  return delta.dy < 0 ? WatchSwipeMove.next : WatchSwipeMove.previous;
}
