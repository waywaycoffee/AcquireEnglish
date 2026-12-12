import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../onboarding/presentation/feature_tour_keys.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import 'navigation_destination.dart';

/// Fixed six-door bar. It does not change the page width.
class ShellTabBar extends StatelessWidget {
  const ShellTabBar({
    required this.current,
    super.key,
    this.attachTourKeys = false,
  });

  final AppNavDestination current;
  final bool attachTourKeys;

  @override
  Widget build(BuildContext context) {
    final AppNavDestination selected = current.shellTab;
    final double bottom = MediaQuery.paddingOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 12 + bottom),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppDesignTokens.appWhite,
          borderRadius: BorderRadius.circular(32),
          border: Border.all(color: AppDesignTokens.borderGray),
        ),
        child: SizedBox(
          height: 64,
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Row(
              children: <Widget>[
                for (final AppNavDestination destination
                    in AppNavDestination.shellDestinations)
                  Expanded(
                    child: _ShellTab(
                      key: attachTourKeys ? _tourKey(destination) : null,
                      destination: destination,
                      selected: destination == selected,
                      onTap: () => context.go(destination.shellRoute),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Key? _tourKey(AppNavDestination destination) {
    return switch (destination) {
      AppNavDestination.library => FeatureTourKeys.navLibrary,
      AppNavDestination.reading => FeatureTourKeys.navReading,
      AppNavDestination.oralCoach => FeatureTourKeys.navOral,
      _ => null,
    };
  }
}

class _ShellTab extends StatelessWidget {
  const _ShellTab({
    required this.destination,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final AppNavDestination destination;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color accent = AppDesignTokens.navAccent;
    final Color muted = AppDesignTokens.textSecondary;
    return Material(
      color: selected ? AppDesignTokens.navAccentSoft : AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(
              destination.shellIcon,
              size: 18,
              color: selected ? accent : muted,
            ),
            const SizedBox(height: 2),
            Text(
              destination.shellLabel,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: selected ? accent : muted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
