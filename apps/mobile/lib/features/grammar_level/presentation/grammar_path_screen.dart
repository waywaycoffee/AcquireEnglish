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
  const GrammarPathScreen({super.key});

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
                style: const TextStyle(
                  color: GrammarTheme.textPrimary,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                point.summary,
                style: const TextStyle(
                  color: GrammarTheme.textSecondary,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 16),
              GrammarPointKnowledge(pointId: point.id),
              const SizedBox(height: 20),
              const Text(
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
                    style: const TextStyle(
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
    await context.push('/grammar/level/$levelId');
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
    return PadScaffold(
      currentDestination: AppNavDestination.grammar,
      showContinueLearning: false,
      backgroundColor: GrammarTheme.bg,
      topBar: PadTopBar(
        title: '语法闯关',
        description: '学一点 · 练一关 · 点亮学习路径',
        actions: <Widget>[
          _TopPill(
            icon: Icons.star_rounded,
            value: '$stars',
            color: GrammarTheme.lime,
          ),
          IconButton(
            tooltip: '情景练习',
            onPressed: () => context.push('/grammar/scenes'),
            icon: const Icon(
              Icons.travel_explore_rounded,
              color: GrammarTheme.limeMuted,
            ),
          ),
        ],
      ),
      body: path.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object e, StackTrace _) => _ErrorState(
          message: '$e',
          onRetry: () => ref.invalidate(grammarPathProvider),
        ),
        data: (GrammarPath data) => RefreshIndicator(
          onRefresh: () async {
            await ref.refresh(grammarPathProvider.future);
          },
          child: _PathBody(
            data: data,
            onOpen: (GrammarPointNode point) => _openPoint(context, ref, point),
          ),
        ),
      ),
    );
  }
}

class _PathBody extends StatelessWidget {
  const _PathBody({required this.data, required this.onOpen});
  final GrammarPath data;
  final void Function(GrammarPointNode point) onOpen;
  @override
  Widget build(BuildContext context) => ListView.builder(
    key: const PageStorageKey<String>('grammar-learning-path'),
    physics: const AlwaysScrollableScrollPhysics(),
    padding: const EdgeInsets.only(bottom: 64),
    itemCount: data.units.length + 1,
    itemBuilder: (BuildContext context, int index) {
      if (index == 0)
        return Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '${data.allPoints.length} 个知识点 · ${data.allPoints.fold<int>(0, (int count, GrammarPointNode p) => count + p.levels.length)} 关',
                style: const TextStyle(
                  color: GrammarTheme.textSecondary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                '点击节点，先看知识讲解，再逐关练习。',
                style: TextStyle(color: GrammarTheme.textMuted, fontSize: 12),
              ),
              if (data.nextPoint case final GrammarPointNode next)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      style: GrammarTheme.primaryButton,
                      onPressed: () => onOpen(next),
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: Text('继续学习 · ${next.title}'),
                    ),
                  ),
                ),
            ],
          ),
        );
      return _UnitSection(
        unit: data.units[index - 1],
        unitNo: index,
        totalUnits: data.units.length,
        currentPointId: data.nextPoint?.id,
        onOpen: onOpen,
      );
    },
  );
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

class _UnitSection extends StatelessWidget {
  const _UnitSection({
    required this.unit,
    required this.unitNo,
    required this.totalUnits,
    required this.onOpen,
    required this.currentPointId,
  });

  static const double nodeSize = 62.0;
  static const double rowHeight = 116.0;
  static const double topPad = 64.0;

  final GrammarUnit unit;
  final int unitNo;
  final int totalUnits;
  final String? currentPointId;
  final void Function(GrammarPointNode point) onOpen;

  @override
  Widget build(BuildContext context) {
    final List<GrammarPointNode> points = unit.points;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _UnitBanner(
          unitNo: unitNo,
          totalUnits: totalUnits,
          title: unit.title,
          mastered: points.where((GrammarPointNode p) => p.mastered).length,
          total: points.length,
        ),
        if (points.isEmpty)
          const Padding(
            padding: EdgeInsets.all(20),
            child: Text(
              '本单元题目待填充',
              style: TextStyle(color: GrammarTheme.textMuted, fontSize: 12),
            ),
          )
        else
          LayoutBuilder(
            builder: (BuildContext context, BoxConstraints box) {
              return SizedBox(
                height:
                    topPad + rowHeight * (points.length - 1) + nodeSize + 44,
                child: _PathCanvas(
                  width: box.maxWidth,
                  points: points,
                  currentPointId: currentPointId,
                  onOpen: onOpen,
                ),
              );
            },
          ),
      ],
    );
  }
}

/// 圆点位置与连线的画布。
/// 左右偏移按 [-1, 0, 1, 0] 循环：不排成一条直线，也不至于摆得太夸张。
class _PathCanvas extends StatefulWidget {
  const _PathCanvas({
    required this.width,
    required this.points,
    required this.currentPointId,
    required this.onOpen,
  });

  final double width;
  final List<GrammarPointNode> points;
  final String? currentPointId;
  final void Function(GrammarPointNode point) onOpen;

  @override
  State<_PathCanvas> createState() => _PathCanvasState();
}

class _PathCanvasState extends State<_PathCanvas>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  double _offsetX(int i, double amplitude) {
    const List<int> pattern = <int>[-1, 0, 1, 0];
    return amplitude * pattern[i % pattern.length];
  }

  @override
  Widget build(BuildContext context) {
    const double nodeSize = _UnitSection.nodeSize;
    const double rowHeight = _UnitSection.rowHeight;
    const double topPad = _UnitSection.topPad;
    final double amplitude = math.max(
      22.0,
      math.min(46.0, widget.width * 0.13),
    );

    final List<Offset> centers = <Offset>[
      for (int i = 0; i < widget.points.length; i++)
        Offset(
          widget.width / 2 + _offsetX(i, amplitude),
          topPad + rowHeight * i + nodeSize / 2,
        ),
    ];
    final int currentIndex = widget.points.indexWhere(
      (GrammarPointNode p) => p.id == widget.currentPointId,
    );

    return AnimatedBuilder(
      animation: _pulse,
      builder: (BuildContext context, Widget? _) {
        final double t = _pulse.value;
        return Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            Positioned.fill(
              child: CustomPaint(
                painter: _PathPainter(
                  centers: centers,
                  points: widget.points,
                  colorLit: GrammarTheme.lime,
                  colorDim: const Color(0xFF3A4150),
                ),
              ),
            ),
            for (int i = 0; i < widget.points.length; i++)
              Positioned(
                left: centers[i].dx - 48,
                top: centers[i].dy - nodeSize / 2,
                child: _PathNode(
                  key: ValueKey<String>('grammar-point-${widget.points[i].id}'),
                  point: widget.points[i],
                  size: nodeSize,
                  pulsing: i == currentIndex,
                  pulse: t,
                  onTap: () => widget.onOpen(widget.points[i]),
                ),
              ),
            if (currentIndex >= 0)
              Positioned(
                left: centers[currentIndex].dx - 42,
                top: centers[currentIndex].dy - nodeSize / 2 - 44 - 6 * t,
                child: IgnorePointer(
                  child: _StartBubble(opacity: 0.75 + 0.25 * t),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _StartBubble extends StatelessWidget {
  const _StartBubble({required this.opacity});

  final double opacity;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: opacity.clamp(0.0, 1.0),
      child: SizedBox(
        width: 84,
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
              child: const Text(
                '开始',
                textAlign: TextAlign.center,
                style: TextStyle(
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
    required this.point,
    required this.size,
    required this.pulsing,
    required this.pulse,
    this.onTap,
  });

  final GrammarPointNode point;
  final double size;
  final bool pulsing;
  final double pulse;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final bool locked = point.locked;
    final bool mastered = point.mastered;
    final Color fill = locked
        ? const Color(0xFF23262E)
        : (mastered ? GrammarTheme.lime : const Color(0xFF2A3140));
    final Color ring = locked
        ? const Color(0xFF333844)
        : (mastered ? GrammarTheme.lime : GrammarTheme.limeMuted);
    final IconData icon = mastered
        ? Icons.check_rounded
        : (locked ? Icons.lock_rounded : Icons.play_arrow_rounded);
    final double scale = pulsing ? 1.0 + 0.06 * pulse : 1.0;

    return SizedBox(
      width: math.max(size, 96),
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
                      border: Border.all(color: ring, width: locked ? 1.5 : 3),
                      boxShadow: <BoxShadow>[
                        if (!locked)
                          BoxShadow(
                            color: ring.withValues(alpha: 0.28),
                            blurRadius: pulsing ? 14 + 6 * pulse : 10,
                            spreadRadius: 1,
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
                      size: 26,
                      color: locked
                          ? const Color(0xFF6B7385)
                          : (mastered
                                ? const Color(0xFF10130A)
                                : GrammarTheme.textPrimary),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 5),
          Text(
            point.title,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: locked
                  ? const Color(0xFF7A8296)
                  : GrammarTheme.textPrimary,
              fontSize: 11.5,
              height: 1.15,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (!locked)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                '${point.stars}/${point.maxStars} 星',
                style: const TextStyle(
                  color: GrammarTheme.textMuted,
                  fontSize: 10,
                ),
              ),
            ),
          if (point.isExamKey && !locked)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                '考点',
                style: TextStyle(
                  color: GrammarTheme.lime.withValues(alpha: 0.75),
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 连线：已走完的一段实心，未解锁的一段虚线。
class _PathPainter extends CustomPainter {
  _PathPainter({
    required this.centers,
    required this.points,
    required this.colorLit,
    required this.colorDim,
  });

  final List<Offset> centers;
  final List<GrammarPointNode> points;
  final Color colorLit;
  final Color colorDim;

  @override
  void paint(Canvas canvas, Size size) {
    for (int i = 0; i < centers.length - 1; i++) {
      final Path seg = _segment(centers[i], centers[i + 1]);
      final bool lit = points[i].stars > 0;
      if (lit) {
        canvas.drawPath(
          seg,
          Paint()
            ..color = colorLit.withValues(alpha: 0.9)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 5
            ..strokeCap = StrokeCap.round,
        );
      } else {
        _drawDashed(canvas, seg, colorDim);
      }
    }
  }

  Path _segment(Offset a, Offset b) {
    final double dy = (b.dy - a.dy).abs() * 0.55;
    return Path()
      ..moveTo(a.dx, a.dy)
      ..cubicTo(a.dx, a.dy + dy, b.dx, b.dy - dy, b.dx, b.dy);
  }

  void _drawDashed(Canvas canvas, Path path, Color color) {
    final Paint paint = Paint()
      ..color = color.withValues(alpha: 0.8)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    for (final PathMetric metric in path.computeMetrics()) {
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
  bool shouldRepaint(covariant _PathPainter old) => old.points != points;
}

class _UnitBanner extends StatelessWidget {
  const _UnitBanner({
    required this.unitNo,
    required this.totalUnits,
    required this.title,
    required this.mastered,
    required this.total,
  });

  final int unitNo;
  final int totalUnits;
  final String title;
  final int mastered;
  final int total;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 18, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: <Color>[Color(0xFF232B1A), Color(0xFF1B1F26)],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: GrammarTheme.limeSoft),
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: GrammarTheme.limeSoft,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Center(
              child: Text(
                '$unitNo',
                style: const TextStyle(
                  color: GrammarTheme.lime,
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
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
                  style: const TextStyle(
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
                  style: const TextStyle(
                    color: GrammarTheme.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
          Text(
            '$mastered/$total',
            style: const TextStyle(
              color: GrammarTheme.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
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
            const Icon(
              Icons.cloud_off_rounded,
              color: GrammarTheme.textMuted,
              size: 40,
            ),
            const SizedBox(height: 10),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: GrammarTheme.textSecondary),
            ),
            const SizedBox(height: 14),
            FilledButton(onPressed: onRetry, child: const Text('重试')),
          ],
        ),
      ),
    );
  }
}
