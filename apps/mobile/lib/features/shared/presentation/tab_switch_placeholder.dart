import 'package:flutter/material.dart';

import '../../navigation/presentation/navigation_destination.dart';
import 'pad/app_design_tokens.dart';
import 'pad/pad_scaffold.dart';

/// First frame of a rail tab: chrome only, so the tap is not blocked on
/// catalog decode, cover decode, or a long list build.
class TabSwitchPlaceholder extends StatelessWidget {
  const TabSwitchPlaceholder({
    required this.destination,
    required this.title,
    super.key,
  });

  final AppNavDestination destination;
  final String title;

  @override
  Widget build(BuildContext context) {
    return PadScaffold(
      currentDestination: destination,
      showContinueLearning: false,
      body: ColoredBox(
        color: AppDesignTokens.softWhite,
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Align(
              alignment: Alignment.topLeft,
              child: Text(
                title,
                style: TextStyle(
                  color: AppDesignTokens.textPrimary,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
