import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../router/rail_branch_stack.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';
import '../data/grammar_club_graph_loader.dart';
import '../data/grammar_knowledge_loader.dart';
import '../data/grammar_mastery_store.dart';
import '../domain/grammar_graph.dart';
import '../domain/grammar_knowledge.dart';
import 'grammar_theme.dart';

/// `/grammar` — 知识点目录（knowledge）+ 可展开知识图谱（ECS）。
class GrammarHubScreen extends ConsumerStatefulWidget {
  const GrammarHubScreen({super.key, this.initialTab = 0});

  final int initialTab;

  @override
  ConsumerState<GrammarHubScreen> createState() => _GrammarHubScreenState();
}

class _GrammarHubScreenState extends ConsumerState<GrammarHubScreen> {
  late int _tab;
  String _levelFilter = 'all'; // all | junior | senior
  bool _examOnly = false;
  final Set<String> _expanded = <String>{'scaffold.root', 'part.basic'};
  final Set<int> _loadingChapters = <int>{};
  final Map<int, GrammarChapterDetail> _chapterCache =
      <int, GrammarChapterDetail>{};
  Widget? _cachedRail;
  int? _railSig;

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
          // ignore: discarded_futures
          _expandChapter(chapter);
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<GrammarKnowledgeCatalog> knowledgeAsync =
        ref.watch(grammarKnowledgeProvider);
    final AsyncValue<GrammarClubGraph> outlineAsync =
        ref.watch(grammarClubOutlineProvider);
    final Map<String, double> mastery = ref.watch(grammarMasteryProvider);
    final bool railActive = RailBranchActive.of(context);
    final int railSig = Object.hash(
      identityHashCode(knowledgeAsync),
      identityHashCode(outlineAsync),
      identityHashCode(mastery),
      _tab,
      _levelFilter,
      _examOnly,
      _expanded.join('|'),
      _chapterCache.length,
      _loadingChapters.length,
    );
    if (_cachedRail != null && (!railActive || railSig == _railSig)) {
      return _cachedRail!;
    }
    _railSig = railSig;
    final int lit = mastery.values.where((double v) => v >= 0.6).length;

    final Widget built = PadScaffold(
      currentDestination: AppNavDestination.grammar,
      showContinueLearning: false,
      backgroundColor: GrammarTheme.bg,
      topBar: PadTopBar(
        title: AppNavDestination.grammar.title,
        description: _tab == 0
            ? '初高中知识点 · 依赖与考点'
            : '主干 → 支干 → 知识点 · 点击展开',
        actions: <Widget>[
          IconButton(
            tooltip: '闯关模式',
            onPressed: () => context.push('/grammar/path'),
            icon: const Icon(
              Icons.flag_circle_outlined,
              color: GrammarTheme.limeMuted,
            ),
          ),
          IconButton(
            tooltip: '情景袋',
            onPressed: () => context.push('/grammar/scenes'),
            icon: const Icon(
              Icons.travel_explore_outlined,
              color: GrammarTheme.limeMuted,
            ),
          ),
          IconButton(
            tooltip: 'AI 语法解析',
            onPressed: () =>
                context.push('/grammar/analyze?en=I%20know%20that.'),
            icon: const Icon(
              Icons.auto_awesome_outlined,
              color: GrammarTheme.limeMuted,
            ),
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
                  label: '知识点',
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
            child: _tab == 0
                ? knowledgeAsync.when(
                    loading: () => const Center(
                      child: CircularProgressIndicator(
                        color: GrammarTheme.lime,
                      ),
                    ),
                    error: (_, __) => _RetryPane(
                      onRetry: () =>
                          ref.invalidate(grammarKnowledgeProvider),
                    ),
                    data: (GrammarKnowledgeCatalog catalog) =>
                        _KnowledgeCatalogBody(
                      catalog: catalog,
                      mastery: mastery,
                      levelFilter: _levelFilter,
                      examOnly: _examOnly,
                      onLevelChanged: (String v) =>
                          setState(() => _levelFilter = v),
                      onExamOnlyChanged: (bool v) =>
                          setState(() => _examOnly = v),
                      onOpenTopic: (String id) => context.push(
                        '/grammar/topic/${Uri.encodeComponent(id)}',
                      ),
                    ),
                  )
                : outlineAsync.when(
                    loading: () => const Center(
                      child: CircularProgressIndicator(
                        color: GrammarTheme.lime,
                      ),
                    ),
                    error: (_, __) => _RetryPane(
                      onRetry: () =>
                          ref.invalidate(grammarClubOutlineProvider),
                    ),
                    data: (GrammarClubGraph graph) {
                      final GrammarTreeNode? tree = graph.tree;
                      if (tree == null) {
                        return const Center(
                          child: Text(
                            '暂无语法大纲',
                            style: TextStyle(
                              color: GrammarTheme.textSecondary,
                            ),
                          ),
                        );
                      }
                      return ListView(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
                        children: <Widget>[
                          _GraphBody(
                            tree: tree,
                            expanded: _expanded,
                            mastery: mastery,
                            chapterCache: _chapterCache,
                            loadingChapters: _loadingChapters,
                            onToggle: _toggle,
                            onOpenNode: (String id) => context.push(
                              '/grammar/node/${Uri.encodeComponent(id)}',
                            ),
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
    _cachedRail = built;
    return built;
  }
}

class _RetryPane extends StatelessWidget {
  const _RetryPane({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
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
              onPressed: onRetry,
              child: const Text('重试'),
            ),
          ],
        ),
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

class _KnowledgeCatalogBody extends StatelessWidget {
  const _KnowledgeCatalogBody({
    required this.catalog,
    required this.mastery,
    required this.levelFilter,
    required this.examOnly,
    required this.onLevelChanged,
    required this.onExamOnlyChanged,
    required this.onOpenTopic,
  });

  final GrammarKnowledgeCatalog catalog;
  final Map<String, double> mastery;
  final String levelFilter;
  final bool examOnly;
  final ValueChanged<String> onLevelChanged;
  final ValueChanged<bool> onExamOnlyChanged;
  final ValueChanged<String> onOpenTopic;

  @override
  Widget build(BuildContext context) {
    final List<GrammarKnowledgeItem> items = <GrammarKnowledgeItem>[
      for (final GrammarKnowledgeItem item in catalog.items)
        if ((levelFilter == 'all' || item.level == levelFilter) &&
            (!examOnly || item.isExamKey))
          item,
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
      children: <Widget>[
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: <Widget>[
              _FilterChip(
                label: '全部',
                selected: levelFilter == 'all',
                onTap: () => onLevelChanged('all'),
              ),
              const SizedBox(width: 8),
              _FilterChip(
                label: '初中',
                selected: levelFilter == 'junior',
                onTap: () => onLevelChanged('junior'),
              ),
              const SizedBox(width: 8),
              _FilterChip(
                label: '高中',
                selected: levelFilter == 'senior',
                onTap: () => onLevelChanged('senior'),
              ),
              const SizedBox(width: 8),
              _FilterChip(
                label: '高频考点',
                selected: examOnly,
                onTap: () => onExamOnlyChanged(!examOnly),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Text(
          '共 ${items.length} 个知识点 · v${catalog.version}',
          style: const TextStyle(
            color: GrammarTheme.textMuted,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 10),
        for (final GrammarKnowledgeItem item in items)
          _KnowledgeCard(
            item: item,
            mastery: mastery[item.clubChapterId] ?? 0,
            onTap: () => onOpenTopic(item.id),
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
      color: selected ? GrammarTheme.limeSoft : GrammarTheme.card,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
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
              fontSize: 12,
            ),
          ),
        ),
      ),
    );
  }
}

class _KnowledgeCard extends StatelessWidget {
  const _KnowledgeCard({
    required this.item,
    required this.mastery,
    required this.onTap,
  });

  final GrammarKnowledgeItem item;
  final double mastery;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: GrammarTheme.card,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: mastery >= 0.6
                    ? GrammarTheme.lime.withValues(alpha: 0.45)
                    : GrammarTheme.border,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                _MasteryDot(value: mastery),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              '${item.chapterNumber.toString().padLeft(2, '0')}  ${item.name}',
                              style: const TextStyle(
                                color: GrammarTheme.textPrimary,
                                fontWeight: FontWeight.w900,
                                fontSize: 15,
                              ),
                            ),
                          ),
                          Text(
                            item.levelLabel,
                            style: const TextStyle(
                              color: GrammarTheme.lime,
                              fontWeight: FontWeight.w800,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        item.brief,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: GrammarTheme.textSecondary,
                          fontSize: 12,
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: <Widget>[
                          if (item.isExamKey)
                            const _MiniTag(
                              label: '高频',
                              accent: true,
                            ),
                          for (final String tag in item.tags.take(3))
                            _MiniTag(label: tag),
                        ],
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: GrammarTheme.textMuted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniTag extends StatelessWidget {
  const _MiniTag({required this.label, this.accent = false});

  final String label;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: accent ? GrammarTheme.limeSoft : GrammarTheme.bg,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: accent ? GrammarTheme.lime.withValues(alpha: 0.4) : GrammarTheme.border,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: accent ? GrammarTheme.lime : GrammarTheme.textMuted,
          fontSize: 10,
          fontWeight: FontWeight.w700,
        ),
      ),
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
  });

  final GrammarTreeNode part;
  final Set<String> expanded;
  final Map<String, double> mastery;
  final Map<int, GrammarChapterDetail> chapterCache;
  final Set<int> loadingChapters;
  final void Function(String id, {int? chapter}) onToggle;
  final ValueChanged<String> onOpenNode;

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
            color: open
                ? GrammarTheme.lime.withValues(alpha: 0.45)
                : GrammarTheme.border,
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
                style: const TextStyle(
                  color: GrammarTheme.textSecondary,
                  fontSize: 12,
                ),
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
  });

  final GrammarTreeNode chapter;
  final Set<String> expanded;
  final Map<String, double> mastery;
  final GrammarChapterDetail? detail;
  final bool loading;
  final void Function(String id, {int? chapter}) onToggle;
  final ValueChanged<String> onOpenNode;

  @override
  Widget build(BuildContext context) {
    final bool open = expanded.contains(chapter.id);
    final double m = mastery[chapter.id] ?? 0;
    return Column(
      children: <Widget>[
        ListTile(
          contentPadding: const EdgeInsets.only(left: 28, right: 12),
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
                  open
                      ? Icons.expand_less_rounded
                      : Icons.chevron_right_rounded,
                  color: GrammarTheme.textMuted,
                ),
        ),
        if (open && detail != null)
          for (final GrammarGraphNode section in detail!.children)
            ListTile(
              contentPadding: const EdgeInsets.only(left: 48, right: 12),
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
