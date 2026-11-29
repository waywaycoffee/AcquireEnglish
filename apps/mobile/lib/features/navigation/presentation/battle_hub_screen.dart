import 'package:flutter/material.dart';

import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../word_guard/presentation/word_guard_play_screen.dart';
import 'navigation_destination.dart';

/// Battle tab — opens Word Guard Forest directly (no mode hub).
class BattleHubScreen extends StatelessWidget {
  const BattleHubScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return PadScaffold(
      currentDestination: AppNavDestination.battle,
      showContinueLearning: false,
      body: Navigator(
        initialRoute: '/',
        onGenerateRoute: (RouteSettings settings) {
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => const WordGuardPlayScreen(),
          );
        },
      ),
    );
  }
}