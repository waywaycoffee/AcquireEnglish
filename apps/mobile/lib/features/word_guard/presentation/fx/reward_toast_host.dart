import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../authentication/presentation/account_storage.dart';
import '../../../home/presentation/learning_dashboard_provider.dart';
import '../../../shared/audio/reward_preferences.dart';
import '../../../shared/presentation/reward_presentations.dart';
import '../forest_journal.dart';
import '../pet_companion.dart';
import '../word_guard_collectibles_provider.dart';
import 'mochu_media.dart';
import 'reward_events.dart';

/// 任务星只表示当天达成的学习目标，独立于关卡最佳星数。
List<RewardEvent> completedTaskEvents(
  LearningDailyRecord before,
  LearningDailyRecord after,
) {
  if (before.dayKey != after.dayKey) return const <RewardEvent>[];
  final Set<String> previous = forestTasks(before).toSet();
  return <RewardEvent>[
    for (final String task in forestTasks(after))
      if (!previous.contains(task))
        RewardEvent(
          kind: RewardKind.task,
          amount: 1,
          label: task,
          source: 'daily',
        ),
    if (!before.checkedIn && after.checkedIn)
      const RewardEvent(
        kind: RewardKind.task,
        amount: 1,
        label: '打卡',
        source: 'daily',
      ),
    if (before.oralTurns == 0 && after.oralTurns > 0)
      const RewardEvent(
        kind: RewardKind.task,
        amount: 1,
        label: '首次开口',
        source: 'daily',
      ),
  ];
}

class RewardToastHost extends ConsumerStatefulWidget {
  const RewardToastHost({super.key});

  @override
  ConsumerState<RewardToastHost> createState() => _RewardToastHostState();
}

class _RewardToastHostState extends ConsumerState<RewardToastHost> {
  StreamSubscription<RewardEvent>? _sub;
  final List<RewardEvent> _pending = <RewardEvent>[];
  Timer? _merge;
  Timer? _hold;
  List<RewardEvent> _shown = const <RewardEvent>[];
  int _sequence = 0;
  late final RewardPresentations _dialogs;

  void _dialogChanged() {
    if (!mounted) return;
    if (_dialogs.busy.value) {
      _merge?.cancel();
      _hold?.cancel();
      if (_shown.isNotEmpty) {
        _pending.insertAll(0, _shown);
        setState(() => _shown = const []);
      }
    } else if (_pending.isNotEmpty) {
      _merge = Timer(const Duration(milliseconds: 100), _showNext);
    }
  }

  @override
  void initState() {
    super.initState();
    _dialogs = ref.read(rewardPresentationsProvider);
    _dialogs.busy.addListener(_dialogChanged);
    _sub = ref.read(rewardBusProvider).stream.listen(_receive);
    ref.listenManual(studyAccountProvider, (_, __) {
      _sub?.cancel();
      _reset();
      _sub = ref.read(rewardBusProvider).stream.listen(_receive);
    });
    ref.listenManual(rewardToastEnabledProvider, (_, bool enabled) {
      if (!enabled) _reset();
    });
    ref.listenManual(
      learningActivityProvider.select((LearningActivityState s) => s.today),
      (LearningDailyRecord? before, LearningDailyRecord after) {
        if (before == null) return;
        for (final RewardEvent event in completedTaskEvents(before, after)) {
          _receive(event);
        }
      },
    );
  }

  void _reset() {
    _merge?.cancel();
    _hold?.cancel();
    _pending.clear();
    if (mounted && _shown.isNotEmpty)
      setState(() => _shown = const <RewardEvent>[]);
  }

  void _receive(RewardEvent event) {
    if (!mounted || event.amount <= 0 || !ref.read(rewardToastEnabledProvider))
      return;
    // Duplicate task notifications can arrive via the daily and lesson paths.
    // Currency increments, even identical ones, are always counted.
    if (event.kind == RewardKind.task &&
        [
          ..._shown,
          ..._pending,
        ].any((e) => e.kind == RewardKind.task && e.label == event.label))
      return;
    _pending.add(event);
    if (_dialogs.busy.value) return;
    if (_hold?.isActive == true || _merge?.isActive == true) return;
    _merge = Timer(const Duration(milliseconds: 220), _showNext);
  }

  void _showNext() {
    if (!mounted || _dialogs.busy.value) return;
    final bool reviewsOnly = _pending.every((e) => e.source == 'review');
    final List<RewardEvent> batch = _pending
        .where((e) => reviewsOnly || e.source != 'review')
        .toList();
    _pending.removeWhere((e) => reviewsOnly || e.source != 'review');
    setState(() {
      _shown = batch;
      _sequence++;
    });
    if (batch.isEmpty) return;
    final bool small = batch.every((RewardEvent e) => e.source == 'review');
    _hold = Timer(Duration(milliseconds: small ? 1250 : 2650), _showNext);
  }

  @override
  void dispose() {
    _dialogs.busy.removeListener(_dialogChanged);
    _sub?.cancel();
    _merge?.cancel();
    _hold?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_shown.isEmpty) return const SizedBox.shrink();
    final bool quiet =
        MediaQuery.disableAnimationsOf(context) || RewardPreferences.reduced;
    final bool small = _shown.every((RewardEvent e) => e.source == 'review');
    return Positioned.fill(
      child: IgnorePointer(
        child: SafeArea(
          minimum: const EdgeInsets.all(12),
          child: Align(
            alignment: Alignment.topCenter,
            child: RepaintBoundary(
              child: TweenAnimationBuilder<double>(
                key: ValueKey<int>(_sequence),
                duration: Duration(
                  milliseconds: quiet
                      ? 0
                      : small
                      ? 1250
                      : 2650,
                ),
                tween: Tween<double>(
                  begin: quiet ? .6 : 0,
                  end: quiet ? .6 : 1,
                ),
                child: _RewardCard(events: _shown, small: small, quiet: quiet),
                builder: (BuildContext context, double t, Widget? child) {
                  final double intro = (t * 7).clamp(0, 1);
                  final double opacity = math.min(
                    intro,
                    ((1 - t) * 9).clamp(0.0, 1.0),
                  );
                  return Opacity(
                    opacity: opacity,
                    child: Transform.translate(
                      offset: Offset(
                        0,
                        -18 * (1 - Curves.easeOutBack.transform(intro)),
                      ),
                      child: CustomPaint(
                        foregroundPainter: quiet || small ? null : _Sparkles(t),
                        child: Transform.scale(
                          scale: quiet || small
                              ? 1
                              : .9 + .1 * Curves.easeOutBack.transform(intro),
                          alignment: Alignment.topCenter,
                          child: child,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RewardCard extends ConsumerWidget {
  const _RewardCard({
    required this.events,
    required this.small,
    required this.quiet,
  });
  final List<RewardEvent> events;
  final bool small;
  final bool quiet;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Map<(RewardKind, String), int> counts = <(RewardKind, String), int>{};
    final Set<String> tasks = <String>{};
    final Set<String> sources = <String>{};
    for (final RewardEvent e in events) {
      sources.add(e.source);
      if (e.kind == RewardKind.task) {
        tasks.add(e.label);
      } else {
        counts.update(
          (e.kind, e.label),
          (int n) => n + e.amount,
          ifAbsent: () => e.amount,
        );
      }
    }
    final bool showPet =
        !small && !quiet && ref.watch(petCompanionEnabledProvider);
    final String? pet = showPet
        ? ref.watch(
            wordGuardCollectiblesProvider.select((s) => s.equippedPet.name),
          )
        : null;
    final String reaction =
        events.any((RewardEvent e) => e.kind == RewardKind.candy)
        ? 'eat'
        : 'love';
    final String title = tasks.isNotEmpty
        ? '${tasks.join(' · ')}完成'
        : sources.contains('stageFirstClear')
        ? '首次通关'
        : sources.contains('stageReplay')
        ? '再次通关'
        : sources.contains('journal')
        ? '默契奖励'
        : sources.contains('reviewSession')
        ? '复习完成'
        : sources.contains('petStar')
        ? '伙伴升星'
        : sources.contains('pachinko')
        ? '弹珠奖励'
        : sources.contains('bag') || sources.contains('shop')
        ? '收入背包'
        : sources.any((String s) => s.startsWith('rotating:'))
        ? '挑战完成'
        : '获得奖励';
    return Material(
      color: Colors.transparent,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 364),
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: small ? 8 : 14),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: <Color>[Color(0xFF243954), Color(0xFF142737)],
          ),
          border: Border.all(color: const Color(0xFFFFD57A), width: 1.5),
          borderRadius: BorderRadius.circular(22),
          boxShadow: const <BoxShadow>[
            BoxShadow(
              color: Color(0x33000000),
              blurRadius: 14,
              offset: Offset(0, 5),
            ),
          ],
        ),
        child: Semantics(
          liveRegion: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (!small) ...<Widget>[
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    if (pet != null) ...<Widget>[
                      ForestPortrait(
                        id: '${pet}_$reaction',
                        size: 46,
                        fallback: const Icon(
                          Icons.auto_awesome,
                          color: Colors.amber,
                          size: 32,
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Flexible(
                      child: Text(
                        title,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Color(0xFFFFE9A9),
                          fontSize: 17,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
              ],
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 6,
                children: <Widget>[
                  if (tasks.isNotEmpty)
                    _chip(RewardKind.task, '', tasks.length, 0),
                  for (final (int i, MapEntry<(RewardKind, String), int> entry)
                      in counts.entries.indexed)
                    _chip(entry.key.$1, entry.key.$2, entry.value, i),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chip(RewardKind kind, String label, int amount, int i) {
    final (IconData icon, String name, Color color) = switch (kind) {
      RewardKind.star => (Icons.star_rounded, '星星', Colors.amber),
      RewardKind.task => (Icons.star_rounded, '任务星', Colors.amber),
      RewardKind.candy => (Icons.cake, '糖果', Colors.pinkAccent),
      RewardKind.box => (Icons.redeem_rounded, '进化盒', Colors.orangeAccent),
      RewardKind.ball => (Icons.lens, '弹珠', Colors.lightBlueAccent),
      RewardKind.shard => (Icons.diamond_rounded, '碎片', Colors.cyanAccent),
      RewardKind.pet => (Icons.pets_rounded, label, Colors.orangeAccent),
      RewardKind.item => (Icons.shield_rounded, label, Colors.lightGreenAccent),
      RewardKind.friendship => (
        Icons.favorite_rounded,
        '默契',
        Colors.pinkAccent,
      ),
    };
    final int delay = math.min(i, 6) * 75;
    return TweenAnimationBuilder<double>(
      duration: Duration(milliseconds: quiet ? 0 : 420 + delay),
      tween: Tween<double>(begin: quiet ? 1 : 0, end: 1),
      builder: (BuildContext context, double t, Widget? child) {
        final double u = ((t * (420 + delay) - delay) / 420).clamp(0, 1);
        final double scale = Curves.easeOutBack.transform(u);
        return Transform.translate(
          offset: Offset(0, -14 * (1 - scale)),
          child: Transform.scale(scale: scale, child: child),
        );
      },
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: .10),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (kind == RewardKind.candy)
                const CustomPaint(size: Size.square(24), painter: _CandyIcon())
              else
                Icon(icon, color: color, size: 24),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  '$name +$amount',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Sparkles extends CustomPainter {
  const _Sparkles(this.progress);
  final double progress;
  @override
  void paint(Canvas canvas, Size size) {
    final double t = (progress * 2.2).clamp(0, 1);
    if (t >= 1) return;
    final Paint pen = Paint()..strokeCap = StrokeCap.round;
    for (int i = 0; i < 18; i++) {
      final double a = i * math.pi / 9;
      final Offset center =
          size.center(Offset.zero) +
          Offset(math.cos(a) * size.width, math.sin(a) * size.height) *
              (.36 + .25 * Curves.easeOut.transform(t));
      final double r = math.sin(math.pi * t) * (i.isEven ? 5 : 3);
      pen
        ..color = (i.isEven ? Colors.amberAccent : Colors.white).withValues(
          alpha: 1 - t,
        )
        ..strokeWidth = 2;
      canvas.drawLine(center.translate(-r, 0), center.translate(r, 0), pen);
      canvas.drawLine(center.translate(0, -r), center.translate(0, r), pen);
    }
  }

  @override
  bool shouldRepaint(_Sparkles oldDelegate) => progress != oldDelegate.progress;
}

class _CandyIcon extends CustomPainter {
  const _CandyIcon();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.rotate(-.55);
    final Paint paint = Paint()..color = const Color(0xFFFF83AE);
    for (final double side in <double>[-1, 1]) {
      canvas.drawPath(
        Path()
          ..moveTo(side * 4, 0)
          ..lineTo(side * 11, -5)
          ..lineTo(side * 10, 0)
          ..lineTo(side * 11, 5)
          ..close(),
        paint,
      );
    }
    canvas.drawCircle(Offset.zero, 7, paint..color = const Color(0xFFFFDAE7));
    canvas.clipPath(
      Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: 6)),
    );
    paint
      ..color = const Color(0xFFFF528E)
      ..strokeWidth = 3;
    for (final double x in <double>[-6, 0, 6]) {
      canvas.drawLine(Offset(x - 3, 7), Offset(x + 3, -7), paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CandyIcon oldDelegate) => false;
}
