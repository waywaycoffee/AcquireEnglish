import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/ear_grind_controller.dart';
import 'cd_ball_widget.dart';

/// App-shell floating CD: visible whenever 磨耳朵 has an active session.
class EarGrindFloatingCd extends ConsumerWidget {
  const EarGrindFloatingCd({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final EarGrindState grind = ref.watch(earGrindProvider);
    final EarGrindSession? session = grind.session;
    if (session == null) {
      return const SizedBox.shrink();
    }

    final String loc = GoRouterState.of(context).uri.path;
    // Full player / hub already host their own CD ball.
    if (loc.startsWith('/ear-grind')) {
      return const SizedBox.shrink();
    }

    final double progress = grind.duration.inMilliseconds <= 0
        ? 0
        : (grind.position.inMilliseconds / grind.duration.inMilliseconds)
            .clamp(0.0, 1.0);
    final CdBallPlaybackState ballState = grind.playing
        ? CdBallPlaybackState.playing
        : CdBallPlaybackState.paused;

    final double bottomInset = MediaQuery.paddingOf(context).bottom;
    return Positioned(
      right: 16,
      bottom: 24 + bottomInset,
      child: Material(
        elevation: 10,
        shadowColor: Colors.black54,
        shape: const CircleBorder(),
        child: GestureDetector(
          onLongPress: () => context.push('/ear-grind/play'),
          child: CdBallWidget(
            state: ballState,
            progress: progress,
            // Tap = play/pause in place; long-press opens the full player.
            onTap: () => ref.read(earGrindProvider.notifier).togglePlay(),
          ),
        ),
      ),
    );
  }
}
