import 'package:flutter/material.dart';

import '../../season/presentation/season_screen.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../word_guard/presentation/forest_guard_web_screen.dart';
import '../../word_guard/presentation/wg_hall_screen.dart';
import '../../word_guard/presentation/word_guard_map_screen.dart';
import '../../word_guard/presentation/word_guard_mini_entry.dart';
import 'navigation_destination.dart';

/// Test entry for both games.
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
            builder: (BuildContext context) => SafeArea(
              child: ListView(
                padding: const EdgeInsets.all(24),
                children: <Widget>[
                  Text('游戏', style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: 16),
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.auto_awesome_outlined),
                      title: const Text('森林守卫 · 收集与养成'),
                      subtitle: const Text('学习攒糖果 → 弹珠 → 宠物 → 30 关塔防'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context).push<void>(
                        MaterialPageRoute<void>(
                          builder: (_) => const WgHallScreen(),
                        ),
                      ),
                    ),
                  ),
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.forest_outlined),
                      title: const Text('森林守卫'),
                      subtitle: const Text('弹珠、塔防与伙伴养成'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context).push<void>(
                        MaterialPageRoute<void>(
                          builder: (_) => const ForestGuardWebScreen(),
                        ),
                      ),
                    ),
                  ),
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.emoji_events_outlined),
                      title: const Text('赛季排行'),
                      subtitle: const Text('周榜与赛季榜：学习分 + 游戏分'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context).push<void>(
                        MaterialPageRoute<void>(
                          builder: (_) => const SeasonScreen(),
                        ),
                      ),
                    ),
                  ),
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.hearing),
                      title: const Text('单词守卫'),
                      subtitle: const Text('6 区 30 关：听音选词，闯关守住森林'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context).push<void>(
                        MaterialPageRoute<void>(
                          builder: (_) => const WordGuardMapScreen(),
                        ),
                      ),
                    ),
                  ),
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.bolt),
                      title: const Text('自由练习一局'),
                      subtitle: const Text('不记关卡进度，按今天的复习词打一局'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => openWordGuardMiniGame(context),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
