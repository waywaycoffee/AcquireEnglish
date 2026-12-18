import 'package:flutter/material.dart';

import '../../navigation/presentation/navigation_destination.dart';
import '../../shared/presentation/perf/frame_jank_meter.dart';
import '../../shared/presentation/perf/perf_layout_probe.dart';
import '../../shared/presentation/pad/arcade_hub_theme.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';

/// One of the six doors. Title matches the bottom-bar name.
class ShellPage extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final double top = clearStatusBar
        ? MediaQuery.paddingOf(context).top + 12
        : 8;
    return PadScaffold(
      currentDestination: destination,
      showContinueLearning: false,
      arcadeHub: true,
      // PERF：按门给整页布局计时，用于回答"这一帧的 140ms 到底花在哪个页"。
      body: FrameJankMeter.enabled
          ? PerfLayoutProbe(name: 'page.${destination.name}', child: child)
          : child,
      topBar: Padding(
        padding: EdgeInsets.fromLTRB(20, top, 20, 0),
        child: Row(
          children: <Widget>[
            DecoratedBox(
              decoration: BoxDecoration(
                color: context.arcade.tile,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: context.arcade.edge),
              ),
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Icon(destination.shellIcon, color: context.arcade.coral),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  color: context.arcade.snow,
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  height: 1.1,
                ),
              ),
            ),
            if (trailing != null) trailing!,
          ],
        ),
      ),
    );
  }
}
