// ignore_for_file: strict_raw_type, always_specify_types

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../features/shared/presentation/learning_motion.dart';

class FadeTransitionPage extends CustomTransitionPage {
  FadeTransitionPage({required LocalKey super.key, required super.child})
    : super(
        transitionDuration: LearningMotion.routeIn.duration,
        reverseTransitionDuration: LearningMotion.routeOut.duration,
        transitionsBuilder:
            (
              BuildContext context,
              Animation<double> animation,
              Animation<double> secondaryAnimation,
              Widget child,
            ) {
              if (MediaQuery.disableAnimationsOf(context)) return child;
              final Animation<double> progress = animation.drive(
                CurveTween(curve: Curves.easeOutCubic),
              );
              return FadeTransition(
                opacity: progress,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 0.018),
                    end: Offset.zero,
                  ).animate(progress),
                  child: child,
                ),
              );
            },
      );
}

/// Extension for GoRouter to add fade transition
extension GoRouteExtension on GoRoute {
  /// Add fade transition to the route page
  GoRoute fade() {
    return GoRoute(
      path: path,
      name: name,
      pageBuilder: (BuildContext context, GoRouterState state) {
        return FadeTransitionPage(
          key: state.pageKey,
          child: builder!(context, state),
        );
      },
    );
  }
}
