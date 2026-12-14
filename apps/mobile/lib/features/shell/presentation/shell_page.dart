import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../growth/presentation/growth_provider.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../word_guard/domain/word_guard_collectibles.dart';
import '../../word_guard/presentation/word_guard_bag_sheet.dart';
import '../../word_guard/presentation/word_guard_collectibles_provider.dart';
import 'arcade.dart';

/// One of the six doors. Title matches the bottom-bar name.
class ShellPage extends ConsumerWidget {
  const ShellPage({
    required this.destination,
    required this.title,
    required this.child,
    this.trailing,
    this.clearStatusBar = true,
    super.key,
  });

  final AppNavDestination destination;
  final String title;
  final Widget child;
  final Widget? trailing;

  /// Phone status bar otherwise covers the title row.
  final bool clearStatusBar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final double top = clearStatusBar
        ? MediaQuery.paddingOf(context).top + 12
        : 8;
    final UserGrowth g = ref.watch(userGrowthProvider);
    final int shards = ref.watch(
      wordGuardCollectiblesProvider.select(
        (WordGuardCollectiblesState s) => s.shards,
      ),
    );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: PadScaffold(
        currentDestination: destination,
        backgroundColor: night,
        arcade: true,
        showContinueLearning: false,
        body: CustomPaint(painter: const ArcadeSky(), child: child),
        topBar: Padding(
          padding: EdgeInsets.fromLTRB(16, top, 16, 0),
          child: Row(
            children: <Widget>[
              Text(title, style: arcadeText(26)),
              const SizedBox(width: 9),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: ArcadeTag('Lv.${g.level}'),
                ),
              ),
              Flexible(
                flex: 3,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    children: <Widget>[
                      TextButton(
                        onPressed: () => context.push('/growth?tab=viz'),
                        child: ArcadeTag('${g.currentXP} XP'),
                      ),
                      TextButton(
                        onPressed: () => showWordGuardBagSheet(context),
                        child: ArcadeTag('碎片 $shards', color: lilac),
                      ),
                    ],
                  ),
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
        ),
      ),
    );
  }
}
