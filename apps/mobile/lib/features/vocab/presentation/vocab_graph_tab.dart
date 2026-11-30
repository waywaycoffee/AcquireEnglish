import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../router/app_router.dart';
import '../../daily_review/domain/daily_review.dart';
import '../../daily_review/domain/vocab_unified_queue.dart';
import '../../daily_review/presentation/daily_review_provider.dart';
import '../../words/data/word_root_catalog.dart';
import '../../words/domain/syllabus_book.dart';
import '../../words/domain/word_root_models.dart';
import '../../words/presentation/syllabus_books_provider.dart';
import '../../words/presentation/word_root_provider.dart';
import '../data/vocab_chunk_graph_loader.dart';
import '../data/vocab_chunk_mastery_store.dart';
import '../data/vocab_goal_store.dart';
import 'vocab_scene_helpers.dart';
import 'vocab_theme.dart';

enum VocabGraphFilter { all, roots, scenes, chunks }

/// 02 单词图谱 — filters + node map with mastered green glow.
class VocabGraphTab extends ConsumerStatefulWidget {
  const VocabGraphTab({super.key});

  @override
  ConsumerState<VocabGraphTab> createState() => _VocabGraphTabState();
}

class _VocabGraphTabState extends ConsumerState<VocabGraphTab> {
  VocabGraphFilter _filter = VocabGraphFilter.roots;
  String? _focusRootId;
  String? _focusSceneId;
  String? _focusChunkSceneId;

  @override
  Widget build(BuildContext context) {
    final DailyReviewState review = ref.watch(dailyReviewProvider);
    final DateTime now = DateTime.now();
    final SyllabusBooksState books = ref.watch(syllabusBooksProvider);
    final SyllabusBook? book = books.activeBook ??
        books.bookById(ref.watch(vocabGoalProvider).syllabusBookId);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'AcquireEnglish',
                      style: TextStyle(
                        color: VocabTheme.accent,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '单词图谱',
                      style: TextStyle(
                        color: VocabTheme.textPrimary,
                        fontSize: 28,
                        fontWeight: FontWeight.w900,
                        height: 1.1,
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  _LegendDot(color: VocabTheme.mastered, label: '已背会 · 绿光'),
                  const SizedBox(height: 4),
                  _LegendDot(color: VocabTheme.textMuted, label: '未背会'),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 36,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: <Widget>[
              for (final (VocabGraphFilter f, String label) in <(VocabGraphFilter, String)>[
                (VocabGraphFilter.all, '全部'),
                (VocabGraphFilter.roots, '词根网'),
                (VocabGraphFilter.scenes, '场景'),
                (VocabGraphFilter.chunks, '语块'),
              ]) ...<Widget>[
                _FilterChip(
                  label: label,
                  selected: _filter == f,
                  onTap: () => setState(() => _filter = f),
                ),
                const SizedBox(width: 8),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: switch (_filter) {
              VocabGraphFilter.roots || VocabGraphFilter.all => _RootGraphPane(
                  focusRootId: _focusRootId,
                  onFocusRoot: (String id) => setState(() => _focusRootId = id),
                  records: review.records,
                  now: now,
                ),
              VocabGraphFilter.scenes => _SceneGraphPane(
                  book: book,
                  focusSceneId: _focusSceneId,
                  onFocusScene: (String id) =>
                      setState(() => _focusSceneId = id),
                  records: review.records,
                  now: now,
                ),
              VocabGraphFilter.chunks => _ChunkGraphPane(
                  focusSceneId: _focusChunkSceneId,
                  onFocusScene: (String id) =>
                      setState(() => _focusChunkSceneId = id),
                ),
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: VocabTheme.masteredSoft,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: VocabTheme.mastered.withValues(alpha: 0.35),
              ),
            ),
            child: Row(
              children: <Widget>[
                Icon(
                  Icons.help_outline_rounded,
                  size: 18,
                  color: VocabTheme.mastered,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '背会的词会整网变绿发光 · 点节点可复习',
                    style: TextStyle(
                      color: VocabTheme.mastered,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            color: VocabTheme.textSecondary,
            fontSize: 11,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? VocabTheme.accentSoft : VocabTheme.card,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? VocabTheme.accent : VocabTheme.border,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? VocabTheme.accent : VocabTheme.textSecondary,
              fontWeight: FontWeight.w800,
              fontSize: 12,
            ),
          ),
        ),
      ),
    );
  }
}

class _RootGraphPane extends ConsumerWidget {
  const _RootGraphPane({
    required this.focusRootId,
    required this.onFocusRoot,
    required this.records,
    required this.now,
  });

  final String? focusRootId;
  final ValueChanged<String> onFocusRoot;
  final Map<String, ReviewRecord> records;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<WordRootCatalog> async = ref.watch(wordRootCatalogProvider);
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, __) => Center(
        child: Text(
          '词根库暂不可用',
          style: TextStyle(color: VocabTheme.textSecondary),
        ),
      ),
      data: (WordRootCatalog catalog) {
        final List<WordRootEntry> roots = catalog.roots
            .where((WordRootEntry r) => r.level == '高频' || r.level == 'core')
            .where((WordRootEntry r) => catalog.wordsForRoot(r.id).isNotEmpty)
            .toList(growable: false);
        if (roots.isEmpty) {
          return Center(
            child: Text(
              '暂无词根数据',
              style: TextStyle(color: VocabTheme.textSecondary),
            ),
          );
        }
        final WordRootEntry root = roots.firstWhere(
          (WordRootEntry r) => r.id == focusRootId,
          orElse: () => roots.first,
        );
        final List<WordRootWord> words =
            catalog.wordsForRoot(root.id).take(10).toList(growable: false);
        return Column(
          children: <Widget>[
            SizedBox(
              height: 36,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: math.min(roots.length, 24),
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (BuildContext context, int i) {
                  final WordRootEntry r = roots[i];
                  final bool sel = r.id == root.id;
                  return _FilterChip(
                    label: r.root,
                    selected: sel,
                    onTap: () => onFocusRoot(r.id),
                  );
                },
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: _NodeCanvas(
                title: '${root.root} = ${root.cn}',
                nodes: <_GraphNode>[
                  for (final WordRootWord w in words)
                    _GraphNode(
                      id: w.word,
                      label: w.word,
                      mastered: isKnownLemma(
                        w.word,
                        records: records,
                        now: now,
                      ),
                    ),
                ],
                onTapNode: (String word) {
                  // Must use focus= (not q=); practice=1 opens that lemma, not the due queue.
                  context.push(
                    '${SGRoute.reviewSession.route}?practice=1&kind=word&focus=${Uri.encodeComponent(word)}',
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

class _SceneGraphPane extends StatelessWidget {
  const _SceneGraphPane({
    required this.book,
    required this.focusSceneId,
    required this.onFocusScene,
    required this.records,
    required this.now,
  });

  final SyllabusBook? book;
  final String? focusSceneId;
  final ValueChanged<String> onFocusScene;
  final Map<String, ReviewRecord> records;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    if (book == null) {
      return Center(
        child: Text(
          '先下载词表后再看场景图谱',
          style: TextStyle(color: VocabTheme.textSecondary),
        ),
      );
    }
    final Map<String, List<SyllabusWord>> byScene =
        guessScenesForSyllabus(book!);
    if (byScene.isEmpty) {
      return Center(
        child: Text(
          '暂无场景词',
          style: TextStyle(color: VocabTheme.textSecondary),
        ),
      );
    }
    final String sceneId = byScene.containsKey(focusSceneId)
        ? focusSceneId!
        : byScene.keys.first;
    final List<SyllabusWord> words =
        (byScene[sceneId] ?? <SyllabusWord>[]).take(10).toList(growable: false);
    return Column(
      children: <Widget>[
        SizedBox(
          height: 36,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: byScene.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (BuildContext context, int i) {
              final String id = byScene.keys.elementAt(i);
              return _FilterChip(
                label: VocabSceneTitle.fromId(id),
                selected: id == sceneId,
                onTap: () => onFocusScene(id),
              );
            },
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: _NodeCanvas(
            title: VocabSceneTitle.fromId(sceneId),
            nodes: <_GraphNode>[
              for (final SyllabusWord w in words)
                _GraphNode(
                  id: w.word,
                  label: w.word,
                  mastered: isKnownLemma(w.word, records: records, now: now),
                ),
            ],
            onTapNode: (String word) {
              context.push(
                '${SGRoute.reviewSession.route}?practice=1&kind=word&focus=${Uri.encodeComponent(word)}',
              );
            },
          ),
        ),
      ],
    );
  }
}

class _ChunkGraphPane extends ConsumerWidget {
  const _ChunkGraphPane({
    required this.focusSceneId,
    required this.onFocusScene,
  });

  final String? focusSceneId;
  final ValueChanged<String> onFocusScene;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<VocabChunkGraph> async =
        ref.watch(vocabChunkGraphProvider);
    final Set<String> masteredKeys = ref.watch(vocabChunkMasteryProvider);
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, __) => Center(
        child: Text(
          '语块图谱暂不可用',
          style: TextStyle(color: VocabTheme.textSecondary),
        ),
      ),
      data: (VocabChunkGraph graph) {
        if (graph.groups.isEmpty) {
          return Center(
            child: Text(
              '暂无语块',
              style: TextStyle(color: VocabTheme.textSecondary),
            ),
          );
        }
        final VocabChunkSceneGroup group = graph.groups.firstWhere(
          (VocabChunkSceneGroup g) => g.sceneId == focusSceneId,
          orElse: () => graph.groups.first,
        );
        final List<VocabChunkItem> chunks =
            group.chunks.take(8).toList(growable: false);
        return Column(
          children: <Widget>[
            SizedBox(
              height: 36,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: graph.groups.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (BuildContext context, int i) {
                  final VocabChunkSceneGroup g = graph.groups[i];
                  return _FilterChip(
                    label: g.titleZh,
                    selected: g.sceneId == group.sceneId,
                    onTap: () => onFocusScene(g.sceneId),
                  );
                },
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: _NodeCanvas(
                title: group.titleZh,
                nodes: <_GraphNode>[
                  for (final VocabChunkItem c in chunks)
                    _GraphNode(
                      id: c.text,
                      label: c.text,
                      mastered: masteredKeys.contains(
                        VocabChunkMasteryController.keyFor(c.text),
                      ),
                    ),
                ],
                onTapNode: (_) {},
              ),
            ),
          ],
        );
      },
    );
  }
}

class _GraphNode {
  const _GraphNode({
    required this.id,
    required this.label,
    required this.mastered,
  });

  final String id;
  final String label;
  final bool mastered;
}

class _NodeCanvas extends StatelessWidget {
  const _NodeCanvas({
    required this.title,
    required this.nodes,
    required this.onTapNode,
  });

  final String title;
  final List<_GraphNode> nodes;
  final ValueChanged<String> onTapNode;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: VocabTheme.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: VocabTheme.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints c) {
          final Size size = Size(c.maxWidth, c.maxHeight);
          final List<Offset> centers = _layout(nodes.length, size);
          return Stack(
            children: <Widget>[
              CustomPaint(
                size: size,
                painter: _EdgePainter(
                  centers: centers,
                  color: VocabTheme.border,
                ),
              ),
              Positioned(
                left: 16,
                right: 16,
                top: 14,
                child: Text(
                  title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: VocabTheme.accent,
                    fontWeight: FontWeight.w900,
                    fontSize: 15,
                  ),
                ),
              ),
              for (int i = 0; i < nodes.length; i++)
                Positioned(
                  left: (centers[i].dx - 54).clamp(8.0, size.width - 116),
                  top: (centers[i].dy - 18).clamp(40.0, size.height - 44),
                  child: _NodePill(
                    node: nodes[i],
                    onTap: () => onTapNode(nodes[i].id),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  static List<Offset> _layout(int n, Size size) {
    if (n <= 0) return const <Offset>[];
    final double cx = size.width / 2;
    final double cy = size.height * 0.55;
    final double rx = size.width * 0.36;
    final double ry = size.height * 0.28;
    final List<Offset> out = <Offset>[];
    for (int i = 0; i < n; i++) {
      final double t = -math.pi / 2 + (2 * math.pi * i / n);
      out.add(Offset(cx + rx * math.cos(t), cy + ry * math.sin(t)));
    }
    return out;
  }
}

class _NodePill extends StatelessWidget {
  const _NodePill({required this.node, required this.onTap});

  final _GraphNode node;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bool m = node.mastered;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          constraints: const BoxConstraints(minWidth: 72, maxWidth: 108),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: m ? VocabTheme.masteredSoft : VocabTheme.card,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: m ? VocabTheme.mastered : VocabTheme.border,
              width: m ? 1.5 : 1,
            ),
            boxShadow: m ? VocabTheme.masteredGlow(blur: 12) : null,
          ),
          child: Text(
            node.label,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: m ? VocabTheme.mastered : VocabTheme.textPrimary,
              fontWeight: FontWeight.w800,
              fontSize: 12,
            ),
          ),
        ),
      ),
    );
  }
}

class _EdgePainter extends CustomPainter {
  _EdgePainter({required this.centers, required this.color});

  final List<Offset> centers;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (centers.length < 2) return;
    final Offset hub = Offset(size.width / 2, size.height * 0.22);
    final Paint paint = Paint()
      ..color = color.withValues(alpha: 0.7)
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;
    for (final Offset p in centers) {
      canvas.drawLine(hub, p, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _EdgePainter oldDelegate) {
    return oldDelegate.centers != centers || oldDelegate.color != color;
  }
}
