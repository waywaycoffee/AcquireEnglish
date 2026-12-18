import 'medal_art.dart';
import '../../shared/presentation/reward_presentations.dart';
import '../../authentication/presentation/account_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../router/app_router.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../domain/growth_badge_catalog.dart';
import 'badge_unlock_celebration.dart';
import 'growth_badge_controller.dart';

/// App-wide host: unlock celebration + near-complete progress toast.
class GrowthBadgeHost extends ConsumerStatefulWidget {
  const GrowthBadgeHost({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<GrowthBadgeHost> createState() => _GrowthBadgeHostState();
}

class _GrowthBadgeHostState extends ConsumerState<GrowthBadgeHost> {
  bool _celebrationBusy = false;
  String? _toastShownFor;

  @override
  Widget build(BuildContext context) {
    ref.listen<GrowthBadgeUiState>(growthBadgeControllerProvider, (
      GrowthBadgeUiState? previous,
      GrowthBadgeUiState next,
    ) {
      final GrowthBadgeView? active = next.activeCelebration;
      if (active != null && !_celebrationBusy) {
        final String account = ref.read(studyAccountProvider);
        _celebrationBusy = true;
        WidgetsBinding.instance.addPostFrameCallback((_) async {
          if (!mounted) return;
          final GoRouter router = ref.read(goRouterProvider);
          final BuildContext? dialogContext =
              router.routerDelegate.navigatorKey.currentState?.overlay?.context;
          try {
            if (dialogContext == null || !dialogContext.mounted) return;
            final String? action = await ref
                .read(rewardPresentationsProvider)
                .present<String>(() async {
                  if (!mounted ||
                      !dialogContext.mounted ||
                      ref.read(studyAccountProvider) != account ||
                      ref
                              .read(growthBadgeControllerProvider)
                              .activeCelebration
                              ?.id !=
                          active.id)
                    return null;
                  return showBadgeUnlockCelebration(
                    dialogContext,
                    badge: active,
                  );
                }, badge: true);
            if (!mounted ||
                action == null ||
                ref.read(studyAccountProvider) != account)
              return;
            await ref
                .read(growthBadgeControllerProvider.notifier)
                .markCelebrated(active.id);
            if (mounted && action == 'wall') {
              router.go('/growth/badges');
            }
          } finally {
            _celebrationBusy = false;
          }
          if (!mounted) return;
          final GrowthBadgeView? nextBadge = ref
              .read(growthBadgeControllerProvider)
              .activeCelebration;
          if (nextBadge != null) {
            // Re-enter listen path for the next queued badge.
            ref
                .read(growthBadgeControllerProvider.notifier)
                .unawaitedReconcile();
          }
        });
      }

      final GrowthBadgeView? hint = next.progressHint;
      if (hint != null &&
          !_celebrationBusy &&
          next.activeCelebration == null &&
          _toastShownFor != hint.id) {
        _toastShownFor = hint.id;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _showProgressToast(hint);
        });
      }
    });

    // Keep controller alive.
    ref.watch(growthBadgeControllerProvider);

    return widget.child;
  }

  void _showProgressToast(GrowthBadgeView badge) {
    final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(
      context,
    );
    if (messenger == null) {
      unawaitedAck(badge);
      return;
    }
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: AppDesignTokens.appWhite,
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: AppDesignTokens.borderGray),
          ),
          duration: const Duration(seconds: 4),
          content: Row(
            children: <Widget>[
              MedalArt(badge, size: 42),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      '勋章进度 · ${badge.title}',
                      style: TextStyle(
                        color: AppDesignTokens.textPrimary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${badge.progress}/${badge.target} · 再 ${badge.remaining} 步即可点亮',
                      style: TextStyle(
                        color: AppDesignTokens.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        value: badge.progress / badge.target,
                        minHeight: 6,
                        backgroundColor: AppDesignTokens.softGray,
                        color: AppDesignTokens.brandGreen,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    unawaitedAck(badge);
  }

  void unawaitedAck(GrowthBadgeView badge) {
    // ignore: discarded_futures
    ref
        .read(growthBadgeControllerProvider.notifier)
        .acknowledgeProgressHint(badge);
  }
}
