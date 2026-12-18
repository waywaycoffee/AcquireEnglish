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
    this.arcade = false,
  });

  final AppNavDestination current;
  final bool attachTourKeys;
  final bool arcade;

  @override
  Widget build(BuildContext context) {
    final AppNavDestination selected = current.shellTab;
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    final double bottom = MediaQuery.paddingOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 12 + bottom),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: arcade
              ? (dark ? const Color(0xff22252e) : Colors.white)
              : AppDesignTokens.appWhite,
          borderRadius: BorderRadius.circular(32),
          border: Border.all(
            color: arcade
                ? (dark ? const Color(0xff343845) : const Color(0xffd5d8e0))
                : AppDesignTokens.borderGray,
          ),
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
                      arcade: arcade,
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
    required this.arcade,
    required this.onTap,
    super.key,
  });

  final AppNavDestination destination;
  final bool selected;
  final bool arcade;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    final Color accent = arcade
        ? (dark ? const Color(0xffffa390) : const Color(0xff007c73))
        : AppDesignTokens.navAccent;
    final Color muted = arcade
        ? (dark ? const Color(0xffbcb9cf) : const Color(0xff506075))
        : AppDesignTokens.textSecondary;
    return Material(
      color: arcade
          ? (selected
                ? (dark ? const Color(0xff382b31) : const Color(0xffe0f2ef))
                : Colors.transparent)
          : selected
          ? AppDesignTokens.navAccentSoft
          : AppDesignTokens.appWhite,
      shape: const StadiumBorder(),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(
              destination.shellIcon,
              size: arcade ? 20 : 18,
              color: selected ? accent : muted,
            ),
            const SizedBox(height: 2),
            Text(
              destination.shellLabel,
              textScaler: MediaQuery.textScalerOf(
                context,
              ).clamp(maxScaleFactor: 1.4),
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
