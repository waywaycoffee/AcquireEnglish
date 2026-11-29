import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../navigation/presentation/navigation_destination.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';
import '../data/grammar_club_graph_loader.dart';
import '../data/grammar_mastery_store.dart';
import '../domain/grammar_graph.dart';
import 'grammar_theme.dart';

/// `/grammar` — 目录知识 + 可展开知识图谱（ECS 按需）。
class GrammarHubScreen extends ConsumerStatefulWidget {
  const GrammarHubScreen({super.key, this.initialTab = 0});

  final int initialTab;

  @override
  ConsumerState<GrammarHubScreen> createState() => _GrammarHubScreenState();
}

class _GrammarHubScreenState extends ConsumerState<GrammarHubScreen> {
  late int _tab;
  final Set<String> _expanded = <String>{'scaffold.root', 'part.basic'};
  final Set<int> _loadingChapters = <int>{};
  final Map<int, GrammarChapterDetail> _chapterCache =
      <int, GrammarChapterDetail>{};

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab.clamp(0, 1);
  }

  Future<void> _expandChapter(int chapter) async {
    if (_chapterCache.containsKey(chapter) ||
        _loadingChapters.contains(chapter)) {
      return;
    }
    setState(() => _loadingChapters.add(chapter));
    try {
      final GrammarChapterDetail detail = await ref.read(
        grammarClubChapterProvider(chapter).future,
      );
      if (!mounted) return;
      setState(() {
        _chapterCache[chapter] = detail;
        _expanded.add('club.ch${chapter.toString().padLeft(2, '0')}');
      });
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('评测服务暂未开通，请稍后重试')),
      );
    } finally {
      if (mounted) {
        setState(() => _loadingChapters.remove(chapter));
      }
    }
  }

  void _toggle(String id, {int? chapter}) {
    setState(() {
      if (_expanded.contains(id)) {
        _expanded.remove(id);
      } else {
        _expanded.add(id);
        if (chapter != null) {
          unawaitedExpand(chapter);
        }
      }
    });
  }

  void unawaitedExpand(int chapter) {
    // ignore: discarded_futures
    _expandChapter(chapter);
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<GrammarClubGraph> outlineAsync =
        ref.watch(grammarClubOutlineProvider);
    final Map<String, double> mastery = ref.watch(grammarMasteryProvider);
    final int lit = mastery.values.where((double v) => v >= 0.6).length;

    return PadScaffold(
      currentDestination: AppNavDestination.home,
      showContinueLearning: false,
      backgroundColor: GrammarTheme.bg,
      topBar: PadTopBar(
        title: _tab == 0 ? '目录知识' : '知识图谱',
        description: _tab == 0
            ? '语法俱乐部结构 · 点开进知识点'
            : '主干 → 支干 → 知识点 · 点击展开',
        leading: IconButton(
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/home'),
          icon: const Icon(Icons.arrow_back_rounded, color: GrammarTheme.textPrimary),
        ),
        actions: <Widget>[
          IconButton(
            tooltip: 'AI 语法解析',
            onPressed: () => context.push('/grammar/analyze?en=I%20know%20that.'),
            icon: const Icon(Icons.auto_awesome_outlined,
                color: GrammarTheme.limeMuted),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '已标绿 $lit',
                    style: const TextStyle(
                      color: GrammarTheme.textSecondary,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ),
                _TabChip(
                  label: '目录',
                  selected: _tab == 0,
                  onTap: () => setState(() => _tab = 0),
                ),
                const SizedBox(width: 8),
                _TabChip(
                  label: '图谱',
                  selected: _tab == 1,
                  onTap: () => setState(() => _tab = 1),
                ),
              ],
            ),
          ),
          Expanded(
            child: outlineAsync.when(
              loading: () => const Center(
                child: CircularProgressIndicator(color: GrammarTheme.lime),
              ),
              error: (Object e, _) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      const Text(
                        '评测服务暂未开通，请稍后重试',
                        style: TextStyle(color: GrammarTheme.textSecondary),
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        style: GrammarTheme.primaryButton,
                        onPressed: () => ref.invalidate(grammarClubOutlineProvider),
                        child: const Text('重试'),
                      ),
                    ],
                  ),
                ),
              ),
              data: (GrammarClubGraph graph) {
                final GrammarTreeNode? tree = graph.tree;
                if (tree == null) {
                  return const Center(
                    child: Text('暂无语法大纲',
                        style: TextStyle(color: GrammarTheme.textSecondary)),
                  );
                }
                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
                  children: <Widget>[
                    if (_tab == 0)
                      _CatalogBody(
                        tree: tree,
                        expanded: _expanded,
                        mastery: mastery,
                        chapterCache: _chapterCache,
                        loadingChapters: _loadingChapters,
                        onToggle: _toggle,
                        onOpenNode: (String id) =>
                            context.push('/grammar/node/${Uri.encodeComponent(id)}'),
                      )
                    else
                      _GraphBody(
                        tree: tree,
                        expanded: _expanded,
                        mastery: mastery,
                        chapterCache: _chapterCache,
                        loadingChapters: _loadingChapters,
                        onToggle: _toggle,
                        onOpenNode: (String id) =>
                            context.push('/grammar/node/${Uri.encodeComponent(id)}'),
                      ),
                    const SizedBox(height: 16),
                    Text(
                      '知识点按需从服务器加载 · ${graph.sourceBook}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: GrammarTheme.textMuted,
                        fontSize: 11,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _TabChip extends StatelessWidget {
  const _TabChip({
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
      color: selected ? GrammarTheme.limeSoft : GrammarTheme.card,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? GrammarTheme.lime : GrammarTheme.border,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? GrammarTheme.lime : GrammarTheme.textSecondary,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }
}

class _CatalogBody extends StatelessWidget {
  const _CatalogBody({
    required this.tree,
    required this.expanded,
    required this.mastery,
    required this.chapterCache,
    required this.loadingChapters,
    required this.onToggle,
    required this.onOpenNode,
  });

  final GrammarTreeNode tree;
  final Set<String> expanded;
  final Map<String, double> mastery;
  final Map<int, GrammarChapterDetail> chapterCache;
  final Set<int> loadingChapters;
  final void Function(String id, {int? chapter}) onToggle;
  final ValueChanged<String> onOpenNode;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        for (final GrammarTreeNode part in tree.children)
          _PartCard(
            part: part,
            expanded: expanded,
            mastery: mastery,
            chapterCache: chapterCache,
            loadingChapters: loadingChapters,
            onToggle: onToggle,
            onOpenNode: onOpenNode,
            graphStyle: false,
          ),
      ],
    );
  }
}

class _GraphBody extends StatelessWidget {
  const _GraphBody({
    required this.tree,
    required this.expanded,
    required this.mastery,
    required this.chapterCache,
    required this.loadingChapters,
    required this.onToggle,
    required this.onOpenNode,
  });

  final GrammarTreeNode tree;
  final Set<String> expanded;
  final Map<String, double> mastery;
  final Map<int, GrammarChapterDetail> chapterCache;
  final Set<int> loadingChapters;
  final void Function(String id, {int? chapter}) onToggle;
  final ValueChanged<String> onOpenNode;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: GrammarTheme.limeSoft,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: GrammarTheme.lime.withValues(alpha: 0.4)),
          ),
          child: const Row(
            children: <Widget>[
              Icon(Icons.account_tree_rounded, color: GrammarTheme.lime),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  '语法脚手架 · 点 ▶ 展开支干与知识点',
                  style: TextStyle(
                    color: GrammarTheme.lime,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        for (final GrammarTreeNode part in tree.children)
          _PartCard(
            part: part,
            expanded: expanded,
            mastery: mastery,
            chapterCache: chapterCache,
            loadingChapters: loadingChapters,
            onToggle: onToggle,
            onOpenNode: onOpenNode,
            graphStyle: true,
          ),
      ],
    );
  }
}

class _PartCard extends StatelessWidget {
  const _PartCard({
    required this.part,
    required this.expanded,
    required this.mastery,
    required this.chapterCache,
    required this.loadingChapters,
    required this.onToggle,
    required this.onOpenNode,
    required this.graphStyle,
  });

  final GrammarTreeNode part;
  final Set<String> expanded;
  final Map<String, double> mastery;
  final Map<int, GrammarChapterDetail> chapterCache;
  final Set<int> loadingChapters;
  final void Function(String id, {int? chapter}) onToggle;
  final ValueChanged<String> onOpenNode;
  final bool graphStyle;

  @override
  Widget build(BuildContext context) {
    final bool open = expanded.contains(part.id);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        decoration: BoxDecoration(
          color: GrammarTheme.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: open ? GrammarTheme.lime.withValues(alpha: 0.45) : GrammarTheme.border,
          ),
        ),
        child: Column(
          children: <Widget>[
            ListTile(
              onTap: () => onToggle(part.id),
              title: Text(
                part.titleZh,
                style: const TextStyle(
                  color: GrammarTheme.textPrimary,
                  fontWeight: FontWeight.w900,
                ),
              ),
              subtitle: Text(
                '${part.children.length} 章',
                style: const TextStyle(color: GrammarTheme.textSecondary, fontSize: 12),
              ),
              trailing: Icon(
                open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                color: GrammarTheme.lime,
              ),
            ),
            if (open)
              for (final GrammarTreeNode ch in part.children)
                _ChapterTile(
                  chapter: ch,
                  expanded: expanded,
                  mastery: mastery,
                  detail: ch.chapter == null
                      ? null
                      : chapterCache[ch.chapter!],
                  loading: ch.chapter != null &&
                      loadingChapters.contains(ch.chapter),
                  onToggle: onToggle,
                  onOpenNode: onOpenNode,
                  indented: graphStyle,
                ),
          ],
        ),
      ),
    );
  }
}

class _ChapterTile extends StatelessWidget {
  const _ChapterTile({
    required this.chapter,
    required this.expanded,
    required this.mastery,
    required this.detail,
    required this.loading,
    required this.onToggle,
    required this.onOpenNode,
    required this.indented,
  });

  final GrammarTreeNode chapter;
  final Set<String> expanded;
  final Map<String, double> mastery;
  final GrammarChapterDetail? detail;
  final bool loading;
  final void Function(String id, {int? chapter}) onToggle;
  final ValueChanged<String> onOpenNode;
  final bool indented;

  @override
  Widget build(BuildContext context) {
    final bool open = expanded.contains(chapter.id);
    final double m = mastery[chapter.id] ?? 0;
    return Column(
      children: <Widget>[
        ListTile(
          contentPadding: EdgeInsets.only(
            left: indented ? 28 : 16,
            right: 12,
          ),
          onTap: () => onToggle(chapter.id, chapter: chapter.chapter),
          leading: _MasteryDot(value: m),
          title: Text(
            chapter.titleZh,
            style: const TextStyle(
              color: GrammarTheme.textPrimary,
              fontWeight: FontWeight.w800,
              fontSize: 14,
            ),
          ),
          trailing: loading
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: GrammarTheme.lime,
                  ),
                )
              : Icon(
                  open ? Icons.expand_less_rounded : Icons.chevron_right_rounded,
                  color: GrammarTheme.textMuted,
                ),
        ),
        if (open && detail != null)
          for (final GrammarGraphNode section in detail!.children)
            ListTile(
              contentPadding: EdgeInsets.only(
                left: indented ? 48 : 36,
                right: 12,
              ),
              dense: true,
              onTap: () => onOpenNode(section.id),
              leading: _MasteryDot(value: mastery[section.id] ?? 0, size: 14),
              title: Text(
                section.titleZh,
                style: const TextStyle(
                  color: GrammarTheme.textPrimary,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(
                '${section.examples.length} 典型例',
                style: const TextStyle(
                  color: GrammarTheme.textMuted,
                  fontSize: 11,
                ),
              ),
              trailing: const Icon(
                Icons.play_arrow_rounded,
                color: GrammarTheme.limeMuted,
                size: 20,
              ),
            ),
        if (open && detail != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: OutlinedButton(
              onPressed: () => onToggle(chapter.id),
              style: OutlinedButton.styleFrom(
                foregroundColor: GrammarTheme.lime,
                side: const BorderSide(color: GrammarTheme.border),
              ),
              child: const Text('收起本章'),
            ),
          ),
      ],
    );
  }
}

class _MasteryDot extends StatelessWidget {
  const _MasteryDot({required this.value, this.size = 18});

  final double value;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (value >= 0.6) {
      return Icon(Icons.check_circle, color: GrammarTheme.lime, size: size);
    }
    if (value > 0.05) {
      return SizedBox(
        width: size,
        height: size,
        child: CircularProgressIndicator(
          value: value,
          strokeWidth: 2.5,
          color: GrammarTheme.lime,
          backgroundColor: GrammarTheme.border,
        ),
      );
    }
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: GrammarTheme.border, width: 2),
      ),
    );
  }
}
