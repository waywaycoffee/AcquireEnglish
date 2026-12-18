import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Serializes only the visual confirmation. Persistence and scoring happen
/// upstream. A badge wins a tie with a ticket, never interrupts a live dialog.
class RewardPresentations {
  final ValueNotifier<bool> busy = ValueNotifier<bool>(false);
  final List<({bool badge, Future<void> Function() show})> _queue =
      <({bool badge, Future<void> Function() show})>[];

  Future<T?> present<T>(Future<T?> Function() show, {bool badge = false}) {
    final Completer<T?> result = Completer<T?>();
    _queue.add((
      badge: badge,
      show: () async {
        try {
          result.complete(await show());
        } catch (error, stack) {
          result.completeError(error, stack);
        }
      },
    ));
    if (!busy.value) {
      busy.value = true;
      unawaited(_drain());
    }
    return result.future;
  }

  Future<void> _drain() async {
    // Collect messages from this frame before deciding which to present.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    try {
      while (_queue.isNotEmpty) {
        final int priority = _queue.indexWhere(
          (({bool badge, Future<void> Function() show}) item) => item.badge,
        );
        await _queue.removeAt(priority < 0 ? 0 : priority).show();
        // Leave room for the reverse transition of the route just dismissed.
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
    } finally {
      busy.value = false;
    }
  }
}

final Provider<RewardPresentations> rewardPresentationsProvider =
    Provider<RewardPresentations>((Ref ref) => RewardPresentations());
