import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/word_guard_assets.dart';
import 'reward_events.dart';
import 'rolling_number.dart';

/// 全局奖励提示宿主：挂在 App 根，所有学习模块发奖都通过它统一展示。
///
/// 规则（见 design/game-replica/presentation-spec.md）：
/// - 顶部安全区下方 12pt，不遮挡操作区；
/// - 入场 200ms 下滑 + 淡入，停留 1.6s，出场 160ms 淡出；
/// - 400ms 内同类奖励合并成一条累计值；
/// - 同一时刻最多 1 条，其余排队；
/// - 减弱动效时改为 120ms 淡入。
class RewardToastHost extends ConsumerStatefulWidget {
  const RewardToastHost({super.key});

  @override
  ConsumerState<RewardToastHost> createState() => _RewardToastHostState();
}

class _RewardToastHostState extends ConsumerState<RewardToastHost> {
  StreamSubscription<RewardEvent>? _sub;
  final Map<RewardKind, int> _visible = <RewardKind, int>{};
  final List<RewardEvent> _queue = <RewardEvent>[];
  String _petLabel = '';
  Timer? _holdTimer;
  Timer? _mergeWindow;
  bool _showing = false;

  static const Duration _slide = Duration(milliseconds: 200);
  static const Duration _hold = Duration(milliseconds: 1600);
  static const Duration _fadeOut = Duration(milliseconds: 160);
  static const Duration _merge = Duration(milliseconds: 400);

  @override
  void initState() {
    super.initState();
    _sub = ref.read(rewardBusProvider).stream.listen(_onEvent);
  }

  @override
  void dispose() {
    _sub?.cancel();
    _holdTimer?.cancel();
    _mergeWindow?.cancel();
    super.dispose();
  }

  void _onEvent(RewardEvent event) {
    if (!mounted) return;
    if (!ref.read(rewardToastEnabledProvider)) return;
    if (event.kind == RewardKind.pet) {
      _queue.add(event);
      _pump();
      return;
    }
    _mergeWindow?.cancel();
    _mergeWindow = Timer(_merge, _flushMerge);
    if (_showing) {
      setState(() {
        _visible.update(
          event.kind,
          (int v) => v + event.amount,
          ifAbsent: () => event.amount,
        );
      });
      _restartHold();
      return;
    }
    _queue.add(event);
    _pump();
  }

  /// 合并窗口结束：队列里同类事件累加进正在展示的那条。
  void _flushMerge() {
    if (!mounted || _queue.isEmpty) return;
    setState(() {
      for (final RewardEvent e in _queue) {
        _visible.update(
          e.kind,
          (int v) => v + e.amount,
          ifAbsent: () => e.amount,
        );
      }
      _queue.removeWhere((RewardEvent e) => e.kind != RewardKind.pet);
    });
  }

  void _pump() {
    if (_showing || _queue.isEmpty) return;
    final RewardEvent first = _queue.removeAt(0);
    setState(() {
      _showing = true;
      _visible.addAll(<RewardKind, int>{first.kind: first.amount});
      _petLabel = first.label;
    });
    _restartHold();
  }

  void _restartHold() {
    _holdTimer?.cancel();
    _holdTimer = Timer(_hold, _hide);
  }

  void _hide() {
    if (!mounted) return;
    setState(() {
      _showing = false;
      _visible.clear();
      _petLabel = '';
    });
    Future<void>.delayed(_fadeOut, () {
      if (mounted) _pump();
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_showing || _visible.isEmpty) return const SizedBox.shrink();
    final bool reduceMotion = MediaQuery.of(context).disableAnimations;
    final double top = MediaQuery.of(context).padding.top;
    return Positioned(
      top: top + 12,
      left: 0,
      right: 0,
      child: IgnorePointer(
        child: Align(
          alignment: Alignment.topCenter,
          child: TweenAnimationBuilder<double>(
            key: ValueKey<String>('toast-${_visible.keys.join('-')}'),
            tween: Tween<double>(begin: reduceMotion ? 1 : 0, end: 1),
            duration: reduceMotion ? const Duration(milliseconds: 120) : _slide,
            curve: Curves.easeOutCubic,
            builder: (BuildContext context, double t, Widget? child) {
              return Opacity(
                opacity: t,
                child: Transform.translate(
                  offset: Offset(0, (1 - t) * -8),
                  child: child,
                ),
              );
            },
            child: _ToastCard(visible: _visible, petLabel: _petLabel),
          ),
        ),
      ),
    );
  }
}

class _ToastCard extends StatelessWidget {
  const _ToastCard({required this.visible, required this.petLabel});

  final Map<RewardKind, int> visible;
  final String petLabel;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Material(
      color: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xE624282B),
          borderRadius: BorderRadius.circular(18),
          boxShadow: const <BoxShadow>[
            BoxShadow(
              color: Color(0x33000000),
              blurRadius: 12,
              offset: Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (final MapEntry<RewardKind, int> entry in visible.entries) ...<Widget>[
              _Chip(kind: entry.key, amount: entry.value),
              const SizedBox(width: 10),
            ],
            if (petLabel.isNotEmpty)
              Text(
                petLabel,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.kind, required this.amount});

  final RewardKind kind;
  final int amount;

  static const Map<RewardKind, String> _emoji = <RewardKind, String>{
    RewardKind.candy: '🍬',
    RewardKind.shard: '✨',
    RewardKind.box: '🎁',
    RewardKind.ball: '🔮',
    RewardKind.pet: '🐾',
  };

  static const Map<RewardKind, String> _name = <RewardKind, String>{
    RewardKind.candy: '糖果',
    RewardKind.shard: '碎片',
    RewardKind.box: '进化盒',
    RewardKind.ball: '弹珠',
    RewardKind.pet: '新伙伴',
  };

  @override
  Widget build(BuildContext context) {
    final String emoji = _emoji[kind] ?? '🎁';
    final String name = _name[kind] ?? '奖励';
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (kind == RewardKind.candy)
          Image.asset(
            WordGuardAssets.iconWordCandy,
            width: 18,
            height: 18,
            errorBuilder: (BuildContext context, Object error, StackTrace? stack) {
              return Text(emoji, style: const TextStyle(fontSize: 15));
            },
          )
        else
          Text(emoji, style: const TextStyle(fontSize: 15)),
        const SizedBox(width: 4),
        Text(
          '+',
          style: const TextStyle(
            color: Colors.white70,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
        AnimatedCount(
          value: amount,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 15,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(width: 3),
        Text(
          name,
          style: const TextStyle(
            color: Colors.white70,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}