import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../daily_review/domain/daily_review.dart';
import '../../daily_review/domain/vocab_unified_queue.dart';
import '../../daily_review/presentation/daily_review_provider.dart';
import '../../../router/rail_branch_stack.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';
import '../../words/data/word_root_catalog.dart';
import '../../words/domain/syllabus_book.dart';
import '../../words/domain/word_root_models.dart';
import '../../words/presentation/syllabus_books_provider.dart';
import '../../words/presentation/word_root_provider.dart';
import '../data/vocab_chunk_graph_loader.dart';
import '../data/vocab_chunk_mastery_store.dart';
import '../data/vocab_goal_store.dart';
import '../domain/vocab_goal.dart';
import 'vocab_theme.dart';

/// `/vocab` — exam-goal hub with root / scene / chunk knowledge trunks.
class VocabHubScreen extends ConsumerStatefulWidget {
  const VocabHubScreen({super.key, this.initialTab = 0});

  final int initialTab;

  @override
  ConsumerState<VocabHubScreen> createState() => _VocabHubScreenState();
}

class _VocabHubScreenState extends ConsumerState<VocabHubScreen> {
  late int _tab;
  final Set<String> _expanded = <String>{};
  Widget? _cachedRail;
  int? _railSig;

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab.clamp(0, 2);
    Future<void>.microtask(() async {
      await ref.read(vocabGoalProvider.notifier).ensureGoalBookDownloaded();
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final VocabGoal goal = ref.watch(vocabGoalProvider);
    final SyllabusBooksState books = ref.watch(syllabusBooksProvider);
    final DailyReviewState review = ref.watch(dailyReviewProvider);
    final bool railActive = RailBranchActive.of(context);
    final int railSig = Object.hash(
      goal.index,
      identityHashCode(books),
      identityHashCode(review),
      _tab,
      _expanded.join('|'),
    );
    if (_cachedRail != null && (!railActive || railSig == _railSig)) {
      return _cachedRail!;
    }
    _railSig = railSig;
    final SyllabusBook? goalBook = books.bookById(goal.syllabusBookId);
    final DateTime now = DateTime.now();
    final int litWords = goalBook == null
        ? 0
        : goalBook.words.where((SyllabusWord w) {
            return isKnownLemma(
              w.word,
              records: review.records,
              now: now,
            );
          }).length;
    final int totalWords = goalBook?.words.length ?? 0;

    final Widget built = PadScaffold(
      currentDestination: AppNavDestination.words,
      showContinueLearning: false,
      backgroundColor: VocabTheme.bg,
      topBar: PadTopBar(
        title: AppNavDestination.words.title,
        description: '考试目标 · 词根 / 场景 / 语块掌握进度',
        actions: <Widget>[
          IconButton(
            tooltip: '词书书架',
            onPressed: () => context.push('/words/syllabus'),
            icon: const Icon(
              Icons.menu_book_outlined,
              color: VocabTheme.tealMuted,
            ),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: <Widget>[
                      for (final VocabGoal g in VocabGoal.values) ...<Widget>[
                        _GoalChip(
                          goal: g,
                          selected: goal == g,
                          onTap: () async {
                            await ref
                                .read(vocabGoalProvider.notifier)
                                .setGoal(g);
                            if (mounted) setState(() {});
                          },
                        ),
                        const SizedBox(width: 8),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                _GoalProgressCard(
                  goal: goal,
                  lit: litWords,
                  total: totalWords,
                  bookLoaded: goalBook != null,
                  onGetBook: () => context.push('/words/syllabus/cloud'),
                ),
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    _TabChip(
                      label: '词根',
                      selected: _tab == 0,
                      onTap: () => setState(() => _tab = 0),
                    ),
                    const SizedBox(width: 8),
                    _TabChip(
                      label: '场景词',
                      selected: _tab == 1,
                      onTap: () => setState(() => _tab = 1),
                    ),
                    const SizedBox(width: 8),
                    _TabChip(
                      label: '语块',
                      selected: _tab == 2,
                      onTap: () => setState(() => _tab = 2),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: switch (_tab) {
              0 => _RootTrunk(
                  records: review.records,
                  now: now,
                  expanded: _expanded,
                  onToggle: (String id) => setState(() {
                    if (_expanded.contains(id)) {
                      _expanded.remove(id);
                    } else {
                      _expanded.add(id);
                    }
                  }),
                  onOpenExplorer: () => context.push('/words/roots'),
                ),
              1 => _SceneWordTrunk(
                  book: goalBook,
                  records: review.records,
                  now: now,
                  expanded: _expanded,
                  onToggle: (String id) => setState(() {
                    if (_expanded.contains(id)) {
                      _expanded.remove(id);
                    } else {
                      _expanded.add(id);
                    }
                  }),
                  onGetBook: () => context.push('/words/syllabus/cloud'),
                ),
              _ => _ChunkTrunk(
                  expanded: _expanded,
                  onToggle: (String id) => setState(() {
                    if (_expanded.contains(id)) {
                      _expanded.remove(id);
                    } else {
                      _expanded.add(id);
                    }
                  }),
                ),
            },
          ),
        ],
      ),
    );
    _cachedRail = built;
    return built;
  }
}

class _GoalChip extends StatelessWidget {
  const _GoalChip({
    required this.goal,
    required this.selected,
    required this.onTap,
  });

  final VocabGoal goal;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? VocabTheme.tealSoft : VocabTheme.card,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? VocabTheme.teal : VocabTheme.border,
            ),
          ),
          child: Text(
            goal.label,
            style: TextStyle(
              color: selected ? VocabTheme.teal : VocabTheme.textSecondary,
              fontWeight: FontWeight.w800,
              fontSize: 13,
            ),
          ),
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
      color: selected ? VocabTheme.tealSoft : VocabTheme.card,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? VocabTheme.teal : VocabTheme.border,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? VocabTheme.teal : VocabTheme.textSecondary,
              fontWeight: FontWeight.w800,
              fontSize: 12,
            ),
          ),
        ),
      ),
    );
  }
}

class _GoalProgressCard extends StatelessWidget {
  const _GoalProgressCard({
    required this.goal,
    required this.lit,
    required this.total,
    required this.bookLoaded,
    required this.onGetBook,
  });

  final VocabGoal goal;
  final int lit;
  final int total;
  final bool bookLoaded;
  final VoidCallback onGetBook;

  @override
  Widget build(BuildContext context) {
    final double ratio = total <= 0 ? 0 : (lit / total).clamp(0.0, 1.0);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: VocabTheme.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: VocabTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  '${goal.label} · ${goal.subtitle}',
                  style: const TextStyle(
                    color: VocabTheme.textPrimary,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              if (!bookLoaded)
                TextButton(
                  onPressed: onGetBook,
                  child: const Text('去下载词表'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: bookLoaded ? ratio : null,
              minHeight: 8,
              color: VocabTheme.teal,
              backgroundColor: VocabTheme.border,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            bookLoaded
                ? '大纲已掌握 $lit / $total'
                : '下载对应词书后显示大纲掌握进度；词根与语块可先浏览',
            style: const TextStyle(
              color: VocabTheme.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _RootTrunk extends ConsumerWidget {
  const _RootTrunk({
    required this.records,
    required this.now,
    required this.expanded,
    required this.onToggle,
    required this.onOpenExplorer,
  });

  final Map<String, ReviewRecord> records;
  final DateTime now;
  final Set<String> expanded;
  final ValueChanged<String> onToggle;
  final VoidCallback onOpenExplorer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<WordRootCatalog> async =
        ref.watch(wordRootCatalogProvider);
    return async.when(
      loading: () => const Center(
        child: CircularProgressIndicator(color: VocabTheme.teal),
      ),
      error: (_, __) => const Center(
        child: Text(
          '词根库暂不可用',
          style: TextStyle(color: VocabTheme.textSecondary),
        ),
      ),
      data: (WordRootCatalog catalog) {
        final List<WordRootEntry> roots = catalog.roots
            .where((WordRootEntry r) => r.level == '高频' || r.level == 'core')
            .toList(growable: false);
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
          children: <Widget>[
            _HintBanner(
              text:
                  '词根簇覆盖约 ${catalog.words.length} 个可拆词；「已掌握」跟跨词书复习与水平测试同步，不是手工打勾。完整检索可开词根浏览器。',
              actionLabel: '打开词根浏览器',
              onAction: onOpenExplorer,
            ),
            const SizedBox(height: 10),
            for (final WordRootEntry root in roots.take(80))
              _RootClusterTile(
                root: root,
                words: catalog.wordsForRoot(root.id),
                records: records,
                now: now,
                open: expanded.contains(root.id),
                onToggle: () => onToggle(root.id),
              ),
          ],
        );
      },
    );
  }
}

class _RootClusterTile extends StatelessWidget {
  const _RootClusterTile({
    required this.root,
    required this.words,
    required this.records,
    required this.now,
    required this.open,
    required this.onToggle,
  });

  final WordRootEntry root;
  final List<WordRootWord> words;
  final Map<String, ReviewRecord> records;
  final DateTime now;
  final bool open;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final int lit = words.where((WordRootWord w) {
      return isKnownLemma(w.word, records: records, now: now);
    }).length;
    final double ratio = words.isEmpty ? 0 : lit / words.length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        decoration: BoxDecoration(
          color: VocabTheme.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: ratio >= 0.6
                ? VocabTheme.teal.withValues(alpha: 0.45)
                : VocabTheme.border,
          ),
        ),
        child: Column(
          children: <Widget>[
            ListTile(
              onTap: onToggle,
              title: Text(
                '${root.root} · ${root.cn}',
                style: const TextStyle(
                  color: VocabTheme.textPrimary,
                  fontWeight: FontWeight.w800,
                ),
              ),
              subtitle: Text(
                '已掌握 $lit / ${words.length}',
                style: const TextStyle(
                  color: VocabTheme.textSecondary,
                  fontSize: 12,
                ),
              ),
              trailing: Icon(
                open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                color: VocabTheme.teal,
              ),
            ),
            if (open)
              for (final WordRootWord w in words)
                ListTile(
                  dense: true,
                  contentPadding: const EdgeInsets.only(left: 28, right: 12),
                  leading: Tooltip(
                    message: isKnownLemma(w.word, records: records, now: now)
                        ? '已掌握'
                        : '复习学会后会亮起',
                    child: Icon(
                      isKnownLemma(w.word, records: records, now: now)
                          ? Icons.auto_awesome
                          : Icons.circle_outlined,
                      color: VocabTheme.teal,
                      size: 18,
                    ),
                  ),
                  title: Text(
                    w.word,
                    style: const TextStyle(
                      color: VocabTheme.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: Text(
                    w.gloss,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: VocabTheme.textMuted,
                      fontSize: 11,
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

class _SceneWordTrunk extends StatelessWidget {
  const _SceneWordTrunk({
    required this.book,
    required this.records,
    required this.now,
    required this.expanded,
    required this.onToggle,
    required this.onGetBook,
  });

  final SyllabusBook? book;
  final Map<String, ReviewRecord> records;
  final DateTime now;
  final Set<String> expanded;
  final ValueChanged<String> onToggle;
  final VoidCallback onGetBook;

  @override
  Widget build(BuildContext context) {
    if (book == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Text(
                '先下载当前考试词表，再按场景查看无词根词的掌握进度',
                textAlign: TextAlign.center,
                style: TextStyle(color: VocabTheme.textSecondary),
              ),
              const SizedBox(height: 12),
              FilledButton(
                style: VocabTheme.primaryButton,
                onPressed: onGetBook,
                child: const Text('去词书库'),
              ),
            ],
          ),
        ),
      );
    }

    final Map<String, List<SyllabusWord>> byScene =
        guessScenesForSyllabus(book!);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
      children: <Widget>[
        const _HintBanner(
          text: '无可靠词根标注的大纲词，按使用场景归簇显示掌握进度；不编假词根。',
        ),
        const SizedBox(height: 10),
        for (final MapEntry<String, List<SyllabusWord>> e in byScene.entries)
          _SceneWordTile(
            sceneId: e.key,
            words: e.value,
            records: records,
            now: now,
            open: expanded.contains('scene:${e.key}'),
            onToggle: () => onToggle('scene:${e.key}'),
          ),
      ],
    );
  }
}

class _SceneWordTile extends StatelessWidget {
  const _SceneWordTile({
    required this.sceneId,
    required this.words,
    required this.records,
    required this.now,
    required this.open,
    required this.onToggle,
  });

  final String sceneId;
  final List<SyllabusWord> words;
  final Map<String, ReviewRecord> records;
  final DateTime now;
  final bool open;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final String title =
        VocabSceneTitle.fromId(sceneId);
    final int lit = words.where((SyllabusWord w) {
      return isKnownLemma(w.word, records: records, now: now);
    }).length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        decoration: BoxDecoration(
          color: VocabTheme.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: VocabTheme.border),
        ),
        child: Column(
          children: <Widget>[
            ListTile(
              onTap: onToggle,
              title: Text(
                title,
                style: const TextStyle(
                  color: VocabTheme.textPrimary,
                  fontWeight: FontWeight.w800,
                ),
              ),
              subtitle: Text(
                '已掌握 $lit / ${words.length}',
                style: const TextStyle(
                  color: VocabTheme.textSecondary,
                  fontSize: 12,
                ),
              ),
              trailing: Icon(
                open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                color: VocabTheme.teal,
              ),
            ),
            if (open)
              for (final SyllabusWord w in words.take(40))
                ListTile(
                  dense: true,
                  contentPadding: const EdgeInsets.only(left: 28, right: 12),
                  leading: Tooltip(
                    message: isKnownLemma(w.word, records: records, now: now)
                        ? '已掌握'
                        : '复习学会后会亮起',
                    child: Icon(
                      isKnownLemma(w.word, records: records, now: now)
                          ? Icons.auto_awesome
                          : Icons.circle_outlined,
                      color: VocabTheme.teal,
                      size: 18,
                    ),
                  ),
                  title: Text(
                    w.word,
                    style: const TextStyle(
                      color: VocabTheme.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: Text(
                    w.gloss,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: VocabTheme.textMuted,
                      fontSize: 11,
                    ),
                  ),
                ),
            if (open && words.length > 40)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  '仅展示前 40 / ${words.length}',
                  style: const TextStyle(
                    color: VocabTheme.textMuted,
                    fontSize: 11,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ChunkTrunk extends ConsumerWidget {
  const _ChunkTrunk({
    required this.expanded,
    required this.onToggle,
  });

  final Set<String> expanded;
  final ValueChanged<String> onToggle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<VocabChunkGraph> async =
        ref.watch(vocabChunkGraphProvider);
    final Set<String> masteredKeys = ref.watch(vocabChunkMasteryProvider);
    bool isMastered(String text) =>
        masteredKeys.contains(VocabChunkMasteryController.keyFor(text));

    return async.when(
      loading: () => const Center(
        child: CircularProgressIndicator(color: VocabTheme.teal),
      ),
      error: (_, __) => const Center(
        child: Text(
          '语块图谱暂不可用',
          style: TextStyle(color: VocabTheme.textSecondary),
        ),
      ),
      data: (VocabChunkGraph graph) {
        final Map<String, bool> masteredByText = <String, bool>{};
        bool cachedIsMastered(String text) =>
            masteredByText.putIfAbsent(text, () => isMastered(text));
        final Map<VocabChunkSceneGroup, int> masteredByGroup =
            <VocabChunkSceneGroup, int>{};
        int masteredAll = 0;
        for (final VocabChunkSceneGroup g in graph.groups) {
          final int count = g.chunks
              .where((VocabChunkItem c) => cachedIsMastered(c.text))
              .length;
          masteredByGroup[g] = count;
          masteredAll += count;
        }
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
          children: <Widget>[
            _HintBanner(
              text:
                  '语块整存整取（先听后说、不现场拼词）。自有会话语块 ${graph.chunkCount} 条 · 已掌握 $masteredAll。点按可「标记为已掌握」，长按取消；复习忘记会熄灭。',
            ),
            const SizedBox(height: 10),
            for (final VocabChunkSceneGroup g in graph.groups)
              _ChunkSceneTile(
                group: g,
                masteredCount: masteredByGroup[g] ?? 0,
                open: expanded.contains('chunk:${g.sceneId}'),
                onToggle: () => onToggle('chunk:${g.sceneId}'),
                isMastered: cachedIsMastered,
                onMarkMastered: (String text) async {
                  await ref
                      .read(vocabChunkMasteryProvider.notifier)
                      .markMastered(text);
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('已标记为已掌握'),
                      duration: Duration(seconds: 1),
                    ),
                  );
                },
                onUnmarkMastered: (String text) async {
                  await ref
                      .read(vocabChunkMasteryProvider.notifier)
                      .unmarkMastered(text);
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('已熄灭 · 我还不会'),
                      duration: Duration(seconds: 1),
                    ),
                  );
                },
              ),
          ],
        );
      },
    );
  }
}

class _ChunkSceneTile extends StatelessWidget {
  const _ChunkSceneTile({
    required this.group,
    required this.masteredCount,
    required this.open,
    required this.onToggle,
    required this.isMastered,
    required this.onMarkMastered,
    required this.onUnmarkMastered,
  });

  final VocabChunkSceneGroup group;
  final int masteredCount;
  final bool open;
  final VoidCallback onToggle;
  final bool Function(String text) isMastered;
  final ValueChanged<String> onMarkMastered;
  final ValueChanged<String> onUnmarkMastered;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        decoration: BoxDecoration(
          color: VocabTheme.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: VocabTheme.border),
        ),
        child: Column(
          children: <Widget>[
            ListTile(
              onTap: onToggle,
              title: Text(
                group.titleZh,
                style: const TextStyle(
                  color: VocabTheme.textPrimary,
                  fontWeight: FontWeight.w800,
                ),
              ),
              subtitle: Text(
                '语块已掌握 $masteredCount / ${group.chunks.length}',
                style: const TextStyle(
                  color: VocabTheme.textSecondary,
                  fontSize: 12,
                ),
              ),
              trailing: Icon(
                open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                color: VocabTheme.teal,
              ),
            ),
            if (open)
              for (final VocabChunkItem c in group.chunks.take(50))
                ListTile(
                  dense: true,
                  contentPadding: const EdgeInsets.only(left: 28, right: 12),
                  onTap: () {
                    if (isMastered(c.text)) return;
                    onMarkMastered(c.text);
                  },
                  onLongPress: () {
                    if (!isMastered(c.text)) return;
                    onUnmarkMastered(c.text);
                  },
                  leading: Tooltip(
                    message: isMastered(c.text)
                        ? '已掌握 · 长按熄灭'
                        : '标记为已掌握',
                    child: Icon(
                      isMastered(c.text)
                          ? Icons.auto_awesome
                          : Icons.circle_outlined,
                      color: VocabTheme.teal,
                      size: 18,
                    ),
                  ),
                  title: Text(
                    c.text,
                    style: const TextStyle(
                      color: VocabTheme.textPrimary,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                  subtitle: Text(
                    c.gloss.isEmpty
                        ? (isMastered(c.text) ? '已掌握' : '标记为已掌握')
                        : c.gloss,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: VocabTheme.textMuted,
                      fontSize: 11,
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

class _HintBanner extends StatelessWidget {
  const _HintBanner({
    required this.text,
    this.actionLabel,
    this.onAction,
  });

  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: VocabTheme.tealSoft,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: VocabTheme.teal.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: <Widget>[
          const Icon(Icons.info_outline, color: VocabTheme.teal, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                color: VocabTheme.teal,
                fontSize: 12,
                fontWeight: FontWeight.w700,
                height: 1.35,
              ),
            ),
          ),
          if (actionLabel != null && onAction != null)
            TextButton(onPressed: onAction, child: Text(actionLabel!)),
        ],
      ),
    );
  }
}

/// Local helper so scene titles work without importing scene dart in every file.
class VocabSceneTitle {
  static String fromId(String id) {
    const Map<String, String> map = <String, String>{
      'school': '校园学习',
      'travel': '出行交通',
      'food': '饮食购物',
      'home': '家庭起居',
      'social': '社交沟通',
      'emotion': '情绪态度',
      'work': '工作职场',
      'health': '健康医疗',
      'nature': '自然天气',
      'tech': '科技媒体',
      'money': '金钱消费',
      'time': '时间计划',
      'request': '请求礼貌',
      'opinion': '观点看法',
      'other': '其他常用',
    };
    return map[id] ?? id;
  }
}

Map<String, List<SyllabusWord>> guessScenesForSyllabus(SyllabusBook book) {
  final Map<String, List<SyllabusWord>> out = <String, List<SyllabusWord>>{};
  for (final SyllabusWord w in book.words) {
    final String scene = guessSceneId('${w.word} ${w.gloss}');
    (out[scene] ??= <SyllabusWord>[]).add(w);
  }
  // Stable order matching ontology.
  const List<String> order = <String>[
    'school',
    'travel',
    'food',
    'home',
    'social',
    'emotion',
    'work',
    'health',
    'nature',
    'tech',
    'money',
    'time',
    'request',
    'opinion',
    'other',
  ];
  final Map<String, List<SyllabusWord>> ordered = <String, List<SyllabusWord>>{};
  for (final String id in order) {
    final List<SyllabusWord>? list = out[id];
    if (list != null && list.isNotEmpty) ordered[id] = list;
  }
  return ordered;
}

String guessSceneId(String hay) {
  final String t = hay.toLowerCase();
  bool has(RegExp r) => r.hasMatch(t);
  if (has(RegExp(r'school|class|homework|teacher|student|exam|study|learn|学校|作业|老师|考试|学习'))) {
    return 'school';
  }
  if (has(RegExp(r'train|bus|flight|airport|travel|hotel|taxi|火车|飞机|机场|旅行|酒店|交通'))) {
    return 'travel';
  }
  if (has(RegExp(r'eat|food|drink|coffee|restaurant|hungry|吃|喝|咖啡|餐厅|饿'))) {
    return 'food';
  }
  if (has(RegExp(r'home|house|room|sleep|family|家|房间|睡觉|家庭'))) {
    return 'home';
  }
  if (has(RegExp(r'friend|party|meet|hello|朋友|见面|聚会|你好'))) {
    return 'social';
  }
  if (has(RegExp(r'happy|sad|worry|afraid|love|feel|sorry|高兴|难过|担心|喜欢|抱歉'))) {
    return 'emotion';
  }
  if (has(RegExp(r'work|job|office|meeting|工作|办公室|会议'))) {
    return 'work';
  }
  if (has(RegExp(r'doctor|hospital|sick|medicine|医生|医院|生病|药'))) {
    return 'health';
  }
  if (has(RegExp(r'weather|rain|sun|park|animal|天气|下雨|公园|动物'))) {
    return 'nature';
  }
  if (has(RegExp(r'phone|computer|internet|video|手机|电脑|网络|视频'))) {
    return 'tech';
  }
  if (has(RegExp(r'money|buy|pay|price|cheap|钱|买|付|价格|便宜'))) {
    return 'money';
  }
  if (has(RegExp(r'time|today|tomorrow|week|plan|时间|今天|明天|计划'))) {
    return 'time';
  }
  if (has(RegExp(r'please|could you|would you|can you|请|能不能|可以吗'))) {
    return 'request';
  }
  if (has(RegExp(r'think|believe|agree|opinion|觉得|认为|同意'))) {
    return 'opinion';
  }
  return 'other';
}
