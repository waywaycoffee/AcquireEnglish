import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../home/presentation/learning_dashboard_provider.dart';
import '../../growth/presentation/growth_provider.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../word_guard/domain/word_guard_collectibles.dart';
import '../../word_guard/presentation/word_guard_bag_sheet.dart';
import '../../word_guard/presentation/word_guard_collectibles_provider.dart';
import 'arcade.dart';

// One shared local calendar clock for all mounted tabs.
final _localDayClock = Provider.autoDispose<void>((Ref ref) {
  DateTime day = DateUtils.dateOnly(DateTime.now());
  Timer? timer;
  void schedule() {
    timer?.cancel();
    final DateTime now = DateTime.now();
    final DateTime current = DateUtils.dateOnly(now);
    if (day != current) {
      day = current;
      ref.read(learningActivityProvider.notifier).refreshLocalDay();
    }
    final DateTime midnight = DateTime(now.year, now.month, now.day + 1);
    timer = Timer(midnight.difference(now), schedule);
  }

  schedule();
  final AppLifecycleListener listener = AppLifecycleListener(
    onResume: schedule,
  );
  ref.onDispose(() {
    timer?.cancel();
    listener.dispose();
  });
});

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
    ref.watch(_localDayClock);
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
      value: context.arcade.dark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      child: PadScaffold(
        currentDestination: destination,
        backgroundColor: context.arcade.night,
        arcade: true,
        showContinueLearning: false,
        body: CustomPaint(
          painter: ArcadeSky(context.arcade.dark),
          child: child,
        ),
        topBar: Padding(
          padding: EdgeInsets.fromLTRB(16, top, 16, 0),
          child: Row(
            children: <Widget>[
              Text(title, style: context.arcade.text(26)),
              const SizedBox(width: 9),
              Expanded(
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: _ResourceButton(
                        key: const ValueKey<String>('hub-growth'),
                        label: '查看等级和经验明细',
                        hint: g.hasReachedTopLevel
                            ? '已满级'
                            : '距离下一级还差 ${g.remainingXPToNextLevel} 经验',
                        open: () => context.push<void>('/growth?tab=viz'),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            ArcadeTag('Lv.${g.level}'),
                            const SizedBox(width: 4),
                            ArcadeTag('${g.currentXP} XP'),
                          ],
                        ),
                      ),
                    ),
                    Flexible(
                      child: _ResourceButton(
                        key: const ValueKey<String>('hub-shards'),
                        label: '打开森林背包',
                        hint: '碎片 $shards，可兑换宠物和护盾',
                        open: () => showWordGuardBagSheet(context),
                        child: ArcadeTag(
                          '碎片 $shards',
                          color: context.arcade.lilac,
                        ),
                      ),
                    ),
                  ],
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

class _ResourceButton extends StatefulWidget {
  const _ResourceButton({
    required this.label,
    required this.hint,
    required this.open,
    required this.child,
    super.key,
  });
  final String label, hint;
  final Future<void> Function() open;
  final Widget child;
  @override
  State<_ResourceButton> createState() => _ResourceButtonState();
}

class _ResourceButtonState extends State<_ResourceButton> {
  bool _busy = false;
  Future<void> _open() async {
    if (_busy) return;
    _busy = true;
    try {
      await widget.open();
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: widget.label,
    hint: widget.hint,
    child: Tooltip(
      message: widget.hint,
      excludeFromSemantics: true,
      child: InkWell(
        onTap: _open,
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          height: 48,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: FittedBox(fit: BoxFit.scaleDown, child: widget.child),
          ),
        ),
      ),
    ),
  );
}
