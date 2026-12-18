import 'dart:math' as math;
import 'dart:ui' show PathMetric;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../grammar/presentation/grammar_theme.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';
import 'widgets/grammar_point_knowledge.dart';
import '../data/grammar_level_models.dart';
import '../data/grammar_level_api.dart';

/// Main grammar destination: learning path with reference material in each node.
class GrammarPathScreen extends ConsumerWidget {
  const GrammarPathScreen({super.key, this.embedded = false});

  /// Body only, for the 学学「语法闯关」页签.
  final bool embedded;

  Future<void> _openPoint(
    BuildContext context,
    WidgetRef ref,
    GrammarPointNode point,
  ) async {
    final String? levelId = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: GrammarTheme.bg,
      builder: (BuildContext sheetContext) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(sheetContext).height * .82,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            children: <Widget>[
              Text(
                point.title,
                style: TextStyle(
                  color: GrammarTheme.textPrimary,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                point.summary,
                style: TextStyle(
                  color: GrammarTheme.textSecondary,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 16),
              GrammarPointKnowledge(pointId: point.id),
              const SizedBox(height: 20),
              Text(
                '本节点关卡',
                style: TextStyle(
                  color: GrammarTheme.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              for (final GrammarLevelNode level in point.levels)
                ListTile(
                  key: ValueKey<String>('grammar-stage-${level.id}'),
                  contentPadding: EdgeInsets.zero,
                  enabled: !level.locked,
                  leading: Icon(
                    level.locked
                        ? Icons.lock_outline
                        : level.isTeach
                        ? Icons.menu_book_rounded
                        : level.isBoss
                        ? Icons.emoji_events_rounded
                        : Icons.play_circle_outline,
                    color: level.locked
                        ? GrammarTheme.textMuted
                        : GrammarTheme.lime,
                  ),
                  title: Text(
                    level.title,
                    style: TextStyle(
                      color: level.locked
                          ? GrammarTheme.textMuted
                          : GrammarTheme.textPrimary,
                    ),
                  ),
                  subtitle: Text(
                    level.locked
                        ? '完成前面的关卡后解锁'
                        : level.isTeach
                        ? '先理解知识，再开始练习'
                        : level.bestStars > 0
                        ? '已获得 ${level.bestStars} 星 · 可再次挑战'
                        : '开始挑战',
                    style: TextStyle(
                      color: GrammarTheme.textMuted,
                      fontSize: 12,
                    ),
                  ),
                  onTap: level.locked
                      ? null
                      : () => Navigator.pop(sheetContext, level.id),
                ),
            ],
          ),
        ),
      ),
    );
    if (levelId == null || !context.mounted) return;
    await _play(context, ref, levelId);
  }

  Future<void> _play(
    BuildContext context,
    WidgetRef ref,
    String levelId,
  ) async {
    await context.push('/grammar/level/${Uri.encodeComponent(levelId)}');
    if (context.mounted) ref.invalidate(grammarPathProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<GrammarPath> path = ref.watch(grammarPathProvider);
    final GrammarPath? data = path.value;
    final int stars =
        data?.allPoints.fold<int>(
          0,
          (int s, GrammarPointNode p) => s + p.stars,
        ) ??
        0;
    final Widget body = path.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (Object e, StackTrace _) => _ErrorState(
        message: '$e',
        onRetry: () => ref.invalidate(grammarPathProvider),
      ),
      data: (GrammarPath data) => RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(grammarPathProvider);
          await ref.read(grammarPathProvider.future);
        },
        child: _PathBody(
          data: data,
          onPlay: (String id) => _play(context, ref, id),
          onOpen: (GrammarPointNode point) => _openPoint(context, ref, point),
        ),
      ),
    );
    if (embedded) {
      return ColoredBox(
        color: GrammarTheme.bg,
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 4, 0),
              child: Row(
                children: <Widget>[
                  Text(
                    '语法闯关',
                    style: TextStyle(
                      color: GrammarTheme.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const Spacer(),
                  _TopPill(
                    icon: Icons.star_rounded,
                    value: '$stars',
                    color: GrammarTheme.lime,
                  ),
                  IconButton(
                    tooltip: '错题复习',
                    onPressed: () => context.push('/grammar/review'),
                    icon: Icon(
                      Icons.history_edu_rounded,
                      color: GrammarTheme.limeMuted,
                    ),
                  ),
                  IconButton(
                    tooltip: '情景练习',
                    onPressed: () => context.push('/grammar/scenes'),
                    icon: Icon(
                      Icons.travel_explore_rounded,
                      color: GrammarTheme.limeMuted,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(child: body),
          ],
        ),
      );
    }
    return PadScaffold(
      currentDestination: AppNavDestination.grammar,
      showContinueLearning: false,
      backgroundColor: GrammarTheme.bg,
      topBar: PadTopBar(
        title: '语法闯关',
        description: '一步一步 · 英语更出色',
        actions: <Widget>[
          _TopPill(
            icon: Icons.star_rounded,
            value: '$stars',
            color: GrammarTheme.lime,
          ),
          IconButton(
            tooltip: '错题复习',
            onPressed: () => context.push('/grammar/review'),
            icon: Icon(
              Icons.history_edu_rounded,
              color: GrammarTheme.limeMuted,
            ),
          ),
          IconButton(
            tooltip: '情景练习',
            onPressed: () => context.push('/grammar/scenes'),
            icon: Icon(
              Icons.travel_explore_rounded,
              color: GrammarTheme.limeMuted,
            ),
          ),
        ],
      ),
      body: body,
    );
  }
}

class _PathBody extends StatelessWidget {
  const _PathBody({
    required this.data,
    required this.onOpen,
    required this.onPlay,
  });
  final ValueChanged<String> onPlay;
  final GrammarPath data;
  final void Function(GrammarPointNode point) onOpen;

  List<Object> get _rows {
    final String? currentPointId = data.nextPoint?.id;
    final List<Object> rows = <Object>[];
    for (int u = 0; u < data.units.length; u++) {
      final GrammarUnit unit = data.units[u];
      final List<_PathStop> stops = <_PathStop>[];
      for (final GrammarPointNode point in unit.points) {
        for (final GrammarLevelNode level in point.levels) {
          stops.add(
            _PathStop(
              point: point,
              level: level,
              label: '${u + 1}.${stops.length + 1}',
              index: stops.length,
            ),
          );
        }
      }
      final int current = currentPointId == null
          ? -1
          : stops.indexWhere(
              (_PathStop stop) =>
                  stop.playable && stop.point.id == currentPointId,
            );
      rows.add(
        _UnitHeading(
          unitNo: u + 1,
          totalUnits: data.units.length,
          title: unit.title,
          mastered: stops.where((_PathStop stop) => stop.done).length,
          total: stops.length,
          grammarPoints: unit.points.length,
        ),
      );
      if (stops.isEmpty) {
        rows.add(const _EmptyUnit());
        continue;
      }
      for (int i = 0; i < stops.length; i++) {
        rows.add(
          _StopSlot(
            stop: stops[i],
            next: i + 1 < stops.length ? stops[i + 1] : null,
            firstInUnit: i == 0,
            current: i == current,
          ),
        );
      }
    }
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final GrammarPointNode? next = data.nextPoint;
    final List<Object> rows = _rows;
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 6, 18, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '${data.allPoints.length} 个知识点 · ${data.allPoints.fold<int>(0, (int count, GrammarPointNode p) => count + p.levels.length)} 关',
                style: TextStyle(
                  color: GrammarTheme.textSecondary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '点关卡开始挑战，点单元标题查阅讲义。',
                style: TextStyle(color: GrammarTheme.textMuted, fontSize: 12),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            key: const PageStorageKey<String>('grammar-learning-path'),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 24),
            // Rows are one node tall. A 40-level unit must not be one child,
            // or the first frame lays out every node and the pulse repaints them.
            cacheExtent: 280,
            itemCount: rows.length,
            itemBuilder: (BuildContext context, int index) {
              final Object row = rows[index];
              if (row is _UnitHeading) {
                final points = data.units[row.unitNo - 1].points;
                final banner = _UnitBanner(
                  unitNo: row.unitNo,
                  totalUnits: row.totalUnits,
                  title: row.title,
                  mastered: row.mastered,
                  total: row.total,
                  grammarPoints: row.grammarPoints,
                );
                if (points.isEmpty) return banner;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () =>
                      onOpen(points.contains(next) ? next! : points.first),
                  child: banner,
                );
              }
              if (row is _EmptyUnit) return row;
              final _StopSlot slot = row as _StopSlot;
              return _StopRow(
                slot: slot,
                onOpen: (point) {
                  if (slot.stop.locked) {
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        const SnackBar(content: Text('先完成前一关，再来挑战！')),
                      );
                    return;
                  }
                  onPlay(slot.stop.level.id);
                },
              );
            },
          ),
        ),
        if (next != null)
          _ContinueBar(
            point: next,
            onTap: () {
              final level = next.levels.firstWhere(
                (l) => l.id == data.nextLevelId && !l.locked,
                orElse: () => next.levels.firstWhere(
                  (l) => l.state == 'available' || l.state == 'in_progress',
                ),
              );
              onPlay(level.id);
            },
          )
        else if (data.isComplete)
          SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                '全部通关！可点击已学节点巩固，或进入错题复习。',
                style: TextStyle(color: GrammarTheme.limeMuted),
              ),
            ),
          ),
      ],
    );
  }
}

/// 底部常驻主 CTA：整宽 lime 胶囊，文案随「下一个可玩的知识点」变化。
class _ContinueBar extends StatelessWidget {
  const _ContinueBar({required this.point, required this.onTap});

  final GrammarPointNode point;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      decoration: BoxDecoration(
        color: GrammarTheme.bg,
        border: Border(top: BorderSide(color: Color(0xFF23262E))),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          width: double.infinity,
          child: FilledButton(
            style: GrammarTheme.primaryButton.copyWith(
              minimumSize: WidgetStateProperty.all(const Size(0, 52)),
              shape: WidgetStateProperty.all(
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
              ),
            ),
            onPressed: onTap,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                const Icon(Icons.play_arrow_rounded, size: 20),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    '继续闯关 · ${point.title}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TopPill extends StatelessWidget {
  const _TopPill({
    required this.icon,
    required this.value,
    required this.color,
  });

  final IconData icon;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: GrammarTheme.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: GrammarTheme.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 4),
          Text(
            value,
            style: TextStyle(
              color: color,
              fontSize: 13,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

/// 路径上的一个点：一个关卡（level），不是知识点。
class _PathStop {
  const _PathStop({
    required this.point,
    required this.level,
    required this.label,
    required this.index,
  });

  final GrammarPointNode point;
  final GrammarLevelNode level;

  /// 单元内序号，显示成 "1.4"。
  final String label;

  /// 单元内序号，从 0 开始，用来排蛇形左右偏移。
  final int index;

  bool get locked => level.state == 'locked';

  bool get done =>
      level.bestStars > 0 ||
      level.state == 'mastered' ||
      level.state == 'passed';

  bool get playable =>
      !locked && (level.state == 'available' || level.state == 'in_progress');

  int get stars => level.bestStars.clamp(0, 3);
}

class _UnitHeading {
  const _UnitHeading({
    required this.unitNo,
    required this.totalUnits,
    required this.title,
    required this.mastered,
    required this.total,
    required this.grammarPoints,
  });

  final int unitNo;
  final int totalUnits;
  final String title;
  final int mastered;
  final int total;
  final int grammarPoints;
}

class _StopSlot {
  const _StopSlot({
    required this.stop,
    required this.next,
    required this.firstInUnit,
    required this.current,
  });

  final _PathStop stop;
  final _PathStop? next;
  final bool firstInUnit;
  final bool current;
}

/// One path node. The list builds only the rows near the viewport.
class _StopRow extends StatelessWidget {
  const _StopRow({required this.slot, required this.onOpen});

  /// 节点直径：设计稿一屏能放 4–5 个点。
  static const double nodeSize = 44.0;

  /// 相邻节点中心的纵向间距。
  static const double rowHeight = 84.0;

  /// 单元第一个节点上方留给「继续加油」气泡的空间。
  static const double topPad = 52.0;

  final _StopSlot slot;
  final void Function(GrammarPointNode point) onOpen;

  static double offsetX(int index, double amplitude) {
    const List<int> pattern = <int>[-1, 0, 1, 0];
    return amplitude * pattern[index % pattern.length];
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) {
        final double width = box.maxWidth;
        final double amplitude = math.max(46.0, math.min(74.0, width * 0.2));
        final double nodeTop = slot.firstInUnit ? topPad : 0;
        final double height = nodeTop + rowHeight;
        final double x = width / 2 + offsetX(slot.stop.index, amplitude);
        final Offset center = Offset(x, nodeTop + nodeSize / 2);
        final _PathStop? next = slot.next;
        final Offset? nextCenter = next == null
            ? null
            : Offset(
                width / 2 + offsetX(next.index, amplitude),
                height + nodeSize / 2,
              );
        return SizedBox(
          height: height,
          child: Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              if (nextCenter != null)
                Positioned(
                  left: 0,
                  top: 0,
                  width: width,
                  height: nextCenter.dy,
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _SegmentPainter(
                        from: center,
                        to: nextCenter,
                        done: slot.stop.done,
                      ),
                    ),
                  ),
                ),
              if (slot.current)
                Positioned.fill(
                  child: _PulsingNode(
                    stop: slot.stop,
                    centerX: x,
                    nodeTop: nodeTop,
                    onTap: () => onOpen(slot.stop.point),
                  ),
                )
              else
                Positioned(
                  left: x - 41,
                  top: nodeTop,
                  child: _PathNode(
                    key: ValueKey<String>(
                      'grammar-level-${slot.stop.level.id}',
                    ),
                    stop: slot.stop,
                    size: nodeSize,
                    expanded: false,
                    pulsing: false,
                    pulse: 0,
                    onTap: () => onOpen(slot.stop.point),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _EmptyUnit extends StatelessWidget {
  const _EmptyUnit();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.all(20),
      child: Text(
        '本单元题目待填充',
        style: TextStyle(color: GrammarTheme.textMuted, fontSize: 12),
      ),
    );
  }
}

/// Pulses only the current node. Other rows stay still.
class _PulsingNode extends StatefulWidget {
  const _PulsingNode({
    required this.stop,
    required this.centerX,
    required this.nodeTop,
    required this.onTap,
  });

  final _PathStop stop;
  final double centerX;
  final double nodeTop;
  final VoidCallback onTap;

  @override
  State<_PulsingNode> createState() => _PulsingNodeState();
}

class _PulsingNodeState extends State<_PulsingNode>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (TickerMode.of(context)) {
      if (!_pulse.isAnimating) _pulse.repeat(reverse: true);
    } else {
      _pulse.stop();
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _pulse,
      builder: (BuildContext context, Widget? _) {
        final double t = _pulse.value;
        return Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            Positioned(
              left: widget.centerX - 74,
              top: widget.nodeTop,
              child: _PathNode(
                key: ValueKey<String>('grammar-level-${widget.stop.level.id}'),
                stop: widget.stop,
                size: _StopRow.nodeSize * 1.18,
                expanded: true,
                pulsing: true,
                pulse: t,
                onTap: widget.onTap,
              ),
            ),
            Positioned(
              left: widget.centerX - 46,
              top: widget.nodeTop - 36 - 4 * t,
              child: IgnorePointer(
                child: _StartBubble(opacity: 0.8 + 0.2 * t, label: '继续加油!'),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _StartBubble extends StatelessWidget {
  const _StartBubble({required this.opacity, required this.label});

  final double opacity;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: opacity.clamp(0.0, 1.0),
      child: SizedBox(
        width: 92,
        child: Column(
          children: <Widget>[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: GrammarTheme.lime,
                borderRadius: BorderRadius.circular(10),
                boxShadow: const <BoxShadow>[
                  BoxShadow(color: Color(0x338CFF00), blurRadius: 10),
                ],
              ),
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Color(0xFF10130A),
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(height: 3),
            Container(
              width: 5,
              height: 5,
              decoration: const BoxDecoration(
                color: GrammarTheme.lime,
                shape: BoxShape.circle,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PathNode extends StatelessWidget {
  const _PathNode({
    super.key,
    required this.stop,
    required this.size,
    required this.expanded,
    required this.pulsing,
    required this.pulse,
    this.onTap,
  });

  final _PathStop stop;
  final double size;

  /// 当前节点展开显示关卡标题，其他节点只留编号。
  final bool expanded;
  final bool pulsing;
  final double pulse;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final bool locked = stop.locked;
    final bool done = stop.done;
    final Color fill = locked
        ? GrammarTheme.cardElevated
        : (done ? GrammarTheme.lime : GrammarTheme.border);
    final Color ring = locked
        ? const Color(0xFF333844)
        : (done ? GrammarTheme.lime : GrammarTheme.limeMuted);
    final IconData icon = done
        ? Icons.check_rounded
        : (locked ? Icons.lock_rounded : Icons.play_arrow_rounded);
    final double scale = pulsing ? 1.0 + 0.05 * pulse : 1.0;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTap: onTap,
      child: SizedBox(
        width: expanded ? 148 : 82,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            SizedBox(
              width: size,
              height: size,
              child: Transform.scale(
                scale: scale,
                child: Material(
                  color: Colors.transparent,
                  shape: const CircleBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: onTap,
                    child: Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: fill,
                        border: Border.all(
                          color: ring,
                          width: locked ? 1.5 : 3,
                        ),
                        boxShadow: <BoxShadow>[
                          if (!locked)
                            BoxShadow(
                              color: ring.withValues(alpha: 0.3),
                              blurRadius: pulsing ? 16 + 6 * pulse : 10,
                              spreadRadius: pulsing ? 2 : 1,
                            ),
                          const BoxShadow(
                            color: Color(0x66000000),
                            blurRadius: 8,
                            offset: Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Icon(
                        icon,
                        size: size * 0.56,
                        color: locked
                            ? const Color(0xFF6B7385)
                            : (done
                                  ? const Color(0xFF10130A)
                                  : GrammarTheme.textPrimary),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              stop.label,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: locked
                    ? const Color(0xFF7A8296)
                    : GrammarTheme.textPrimary,
                fontSize: 11,
                height: 1.1,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.2,
              ),
            ),
            if (expanded)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  stop.level.title,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: GrammarTheme.textPrimary,
                    fontSize: 11,
                    height: 1.15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            if (!locked)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    for (int i = 0; i < 3; i++)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 1),
                        child: Icon(
                          i < stop.stars
                              ? Icons.star_rounded
                              : Icons.star_border_rounded,
                          size: 12,
                          color: i < stop.stars
                              ? GrammarTheme.lime
                              : const Color(0xFF4A5160),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 相邻两个节点之间的一段连线。已通关用实线，未解锁用虚线。
class _SegmentPainter extends CustomPainter {
  _SegmentPainter({required this.from, required this.to, required this.done});

  final Offset from;
  final Offset to;
  final bool done;

  @override
  void paint(Canvas canvas, Size size) {
    final double dy = (to.dy - from.dy).abs() * 0.55;
    final Path seg = Path()
      ..moveTo(from.dx, from.dy)
      ..cubicTo(from.dx, from.dy + dy, to.dx, to.dy - dy, to.dx, to.dy);
    if (done) {
      canvas.drawPath(
        seg,
        Paint()
          ..color = GrammarTheme.lime.withValues(alpha: 0.92)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..strokeCap = StrokeCap.round,
      );
      return;
    }
    final Paint paint = Paint()
      ..color = const Color(0xFF3A4150).withValues(alpha: 0.8)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    for (final PathMetric metric in seg.computeMetrics()) {
      double distance = 0;
      const double dash = 7;
      const double gap = 6;
      while (distance < metric.length) {
        final double end = math.min(distance + dash, metric.length);
        canvas.drawPath(metric.extractPath(distance, end), paint);
        distance = end + gap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SegmentPainter old) =>
      old.from != from || old.to != to || old.done != done;
}

class _UnitBanner extends StatelessWidget {
  const _UnitBanner({
    required this.unitNo,
    required this.totalUnits,
    required this.title,
    required this.mastered,
    required this.total,
    required this.grammarPoints,
  });

  final int unitNo;
  final int totalUnits;
  final String title;
  final int mastered;
  final int total;

  /// 本单元的语法点数量，用于卡片上的胶囊标签。
  final int grammarPoints;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 2),
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: <Color>[Color(0xFF20320F), Color(0xFF141A16)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFF35501A)),
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 50,
            height: 50,
            decoration: BoxDecoration(
              color: GrammarTheme.lime,
              borderRadius: BorderRadius.circular(14),
              boxShadow: const <BoxShadow>[
                BoxShadow(color: Color(0x338CFF00), blurRadius: 12),
              ],
            ),
            child: Center(
              child: Text(
                '$unitNo',
                style: const TextStyle(
                  color: Color(0xFF102000),
                  fontWeight: FontWeight.w900,
                  fontSize: 22,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '单元 $unitNo / $totalUnits',
                  style: TextStyle(
                    color: GrammarTheme.lime,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.4,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: <Widget>[
                    _BannerChip(label: '$grammarPoints 个语法点'),
                    const SizedBox(width: 6),
                    _BannerChip(label: '$total 关 · 已过 $mastered'),
                  ],
                ),
              ],
            ),
          ),
          Column(
            children: <Widget>[
              Icon(
                Icons.menu_book_rounded,
                color: GrammarTheme.lime.withValues(alpha: 0.85),
                size: 30,
              ),
              const SizedBox(height: 3),
              Text(
                '$mastered/$total',
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BannerChip extends StatelessWidget {
  const _BannerChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFF3B4A2A)),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Color(0xFFBFD7A0),
          fontSize: 10,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Icons.cloud_off_rounded,
              color: GrammarTheme.textMuted,
              size: 40,
            ),
            const SizedBox(height: 10),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: GrammarTheme.textSecondary),
            ),
            const SizedBox(height: 14),
            FilledButton(onPressed: onRetry, child: const Text('重试')),
          ],
        ),
      ),
    );
  }
}
