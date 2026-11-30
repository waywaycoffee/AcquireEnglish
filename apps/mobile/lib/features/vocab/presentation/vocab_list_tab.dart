import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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

enum VocabListFilter { roots, scenes, chunks, mastered, unmastered }

/// 03 单词列表 — search · filters · group cards with full-set green glow.
class VocabListTab extends ConsumerStatefulWidget {
  const VocabListTab({this.initialFilter, super.key});

  final VocabListFilter? initialFilter;

  @override
  ConsumerState<VocabListTab> createState() => _VocabListTabState();
}

class _VocabListTabState extends ConsumerState<VocabListTab> {
  late VocabListFilter _filter;
  final TextEditingController _search = TextEditingController();
  final Set<String> _expanded = <String>{};

  @override
  void initState() {
    super.initState();
    _filter = widget.initialFilter ?? VocabListFilter.roots;
  }

  @override
  void didUpdateWidget(covariant VocabListTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialFilter != null &&
        widget.initialFilter != oldWidget.initialFilter) {
      _filter = widget.initialFilter!;
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final DailyReviewState review = ref.watch(dailyReviewProvider);
    final DateTime now = DateTime.now();
    final SyllabusBooksState books = ref.watch(syllabusBooksProvider);
    final SyllabusBook? book = books.activeBook ??
        books.bookById(ref.watch(vocabGoalProvider).syllabusBookId);
    final String q = _search.text.trim().toLowerCase();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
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
                '单词列表',
                style: TextStyle(
                  color: VocabTheme.textPrimary,
                  fontSize: 28,
                  fontWeight: FontWeight.w900,
                  height: 1.1,
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _search,
                onChanged: (_) => setState(() {}),
                style: TextStyle(
                  color: VocabTheme.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
                decoration: InputDecoration(
                  hintText: '搜索词根 / 场景 / 语块',
                  hintStyle: TextStyle(color: VocabTheme.textMuted),
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    color: VocabTheme.textMuted,
                  ),
                  filled: true,
                  fillColor: VocabTheme.card,
                  contentPadding: const EdgeInsets.symmetric(vertical: 12),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: VocabTheme.border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: VocabTheme.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: VocabTheme.accent),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: <Widget>[
                    for (final (VocabListFilter f, String label)
                        in <(VocabListFilter, String)>[
                      (VocabListFilter.roots, '词根'),
                      (VocabListFilter.scenes, '场景'),
                      (VocabListFilter.chunks, '语块'),
                      (VocabListFilter.mastered, '已背会'),
                      (VocabListFilter.unmastered, '未背会'),
                    ]) ...<Widget>[
                      _Chip(
                        label: label,
                        selected: _filter == f,
                        onTap: () => setState(() => _filter = f),
                      ),
                      const SizedBox(width: 8),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: switch (_filter) {
            VocabListFilter.roots ||
            VocabListFilter.mastered ||
            VocabListFilter.unmastered =>
              _RootList(
                query: q,
                masteryOnly: _filter == VocabListFilter.mastered
                    ? true
                    : _filter == VocabListFilter.unmastered
                        ? false
                        : null,
                records: review.records,
                now: now,
                expanded: _expanded,
                onToggle: _toggle,
              ),
            VocabListFilter.scenes => _SceneList(
                book: book,
                query: q,
                records: review.records,
                now: now,
                expanded: _expanded,
                onToggle: _toggle,
              ),
            VocabListFilter.chunks => _ChunkList(
                query: q,
                expanded: _expanded,
                onToggle: _toggle,
              ),
          },
        ),
      ],
    );
  }

  void _toggle(String id) {
    setState(() {
      if (_expanded.contains(id)) {
        _expanded.remove(id);
      } else {
        _expanded.add(id);
      }
    });
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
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
      color: selected ? VocabTheme.accent : VocabTheme.card,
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
              color: selected ? VocabTheme.onAccent : VocabTheme.textSecondary,
              fontWeight: FontWeight.w800,
              fontSize: 12,
            ),
          ),
        ),
      ),
    );
  }
}

class _GroupCard extends StatelessWidget {
  const _GroupCard({
    required this.badge,
    required this.title,
    required this.subtitle,
    required this.progressLabel,
    required this.complete,
    required this.open,
    required this.onToggle,
    required this.children,
  });

  final String badge;
  final String title;
  final String subtitle;
  final String progressLabel;
  final bool complete;
  final bool open;
  final VoidCallback onToggle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        decoration: BoxDecoration(
          color: VocabTheme.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: complete ? VocabTheme.mastered : VocabTheme.border,
            width: complete ? 1.5 : 1,
          ),
          boxShadow: complete ? VocabTheme.masteredGlow(blur: 16) : null,
        ),
        child: Column(
          children: <Widget>[
            ListTile(
              onTap: onToggle,
              leading: Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: complete
                      ? VocabTheme.masteredSoft
                      : VocabTheme.accentSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  badge.length > 5 ? badge.substring(0, 5) : badge,
                  style: TextStyle(
                    color: complete ? VocabTheme.mastered : VocabTheme.accent,
                    fontWeight: FontWeight.w900,
                    fontSize: 11,
                  ),
                ),
              ),
              title: Text(
                title,
                style: TextStyle(
                  color: complete ? VocabTheme.mastered : VocabTheme.textPrimary,
                  fontWeight: FontWeight.w800,
                ),
              ),
              subtitle: Text(
                '$subtitle\n$progressLabel',
                style: TextStyle(
                  color: complete
                      ? VocabTheme.mastered.withValues(alpha: 0.85)
                      : VocabTheme.textSecondary,
                  fontSize: 12,
                  height: 1.35,
                ),
              ),
              isThreeLine: true,
              trailing: Icon(
                complete
                    ? Icons.check_circle_rounded
                    : (open
                        ? Icons.expand_less_rounded
                        : Icons.chevron_right_rounded),
                color: complete ? VocabTheme.mastered : VocabTheme.textMuted,
              ),
            ),
            if (open) ...children,
          ],
        ),
      ),
    );
  }
}

class _RootList extends ConsumerWidget {
  const _RootList({
    required this.query,
    required this.masteryOnly,
    required this.records,
    required this.now,
    required this.expanded,
    required this.onToggle,
  });

  final String query;
  final bool? masteryOnly;
  final Map<String, ReviewRecord> records;
  final DateTime now;
  final Set<String> expanded;
  final ValueChanged<String> onToggle;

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
            .where((WordRootEntry r) {
              if (query.isEmpty) return true;
              final String hay =
                  '${r.root} ${r.cn} ${r.en}'.toLowerCase();
              return hay.contains(query);
            })
            .toList(growable: false);

        final List<Widget> cards = <Widget>[];
        for (final WordRootEntry root in roots.take(80)) {
          final List<WordRootWord> words = catalog.wordsForRoot(root.id);
          if (words.isEmpty) continue;
          final int lit = words
              .where(
                (WordRootWord w) =>
                    isKnownLemma(w.word, records: records, now: now),
              )
              .length;
          final bool complete = lit >= words.length && words.isNotEmpty;
          if (masteryOnly == true && !complete) continue;
          if (masteryOnly == false && complete) continue;
          final String id = root.id;
          final bool open = expanded.contains(id);
          cards.add(
            _GroupCard(
              badge: root.root,
              title: root.root,
              subtitle: root.cn,
              progressLabel: '${words.length} 词 · 已背会 $lit',
              complete: complete,
              open: open,
              onToggle: () => onToggle(id),
              children: <Widget>[
                for (final WordRootWord w in words.take(40))
                  ListTile(
                    dense: true,
                    contentPadding:
                        const EdgeInsets.only(left: 28, right: 16),
                    title: Text(
                      w.word,
                      style: TextStyle(
                        color: isKnownLemma(
                          w.word,
                          records: records,
                          now: now,
                        )
                            ? VocabTheme.mastered
                            : VocabTheme.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: Text(
                      w.gloss,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: VocabTheme.textMuted,
                        fontSize: 11,
                      ),
                    ),
                  ),
              ],
            ),
          );
        }
        if (cards.isEmpty) {
          return Center(
            child: Text(
              '没有匹配的词根组',
              style: TextStyle(color: VocabTheme.textSecondary),
            ),
          );
        }
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: cards,
        );
      },
    );
  }
}

class _SceneList extends StatelessWidget {
  const _SceneList({
    required this.book,
    required this.query,
    required this.records,
    required this.now,
    required this.expanded,
    required this.onToggle,
  });

  final SyllabusBook? book;
  final String query;
  final Map<String, ReviewRecord> records;
  final DateTime now;
  final Set<String> expanded;
  final ValueChanged<String> onToggle;

  @override
  Widget build(BuildContext context) {
    if (book == null) {
      return Center(
        child: Text(
          '先下载词表后再按场景浏览',
          style: TextStyle(color: VocabTheme.textSecondary),
        ),
      );
    }
    final Map<String, List<SyllabusWord>> byScene =
        guessScenesForSyllabus(book!);
    final List<Widget> cards = <Widget>[];
    for (final MapEntry<String, List<SyllabusWord>> e in byScene.entries) {
      final String title = VocabSceneTitle.fromId(e.key);
      if (query.isNotEmpty &&
          !title.toLowerCase().contains(query) &&
          !e.value.any((SyllabusWord w) => w.word.toLowerCase().contains(query))) {
        continue;
      }
      final int lit = e.value
          .where(
            (SyllabusWord w) =>
                isKnownLemma(w.word, records: records, now: now),
          )
          .length;
      final bool complete = lit >= e.value.length && e.value.isNotEmpty;
      final String id = 'scene:${e.key}';
      cards.add(
        _GroupCard(
          badge: title.length <= 2 ? title : title.substring(0, 2),
          title: title,
          subtitle: '场景词组',
          progressLabel: '${e.value.length} 词 · 已背会 $lit',
          complete: complete,
          open: expanded.contains(id),
          onToggle: () => onToggle(id),
          children: <Widget>[
            for (final SyllabusWord w in e.value.take(40))
              ListTile(
                dense: true,
                contentPadding: const EdgeInsets.only(left: 28, right: 16),
                title: Text(
                  w.word,
                  style: TextStyle(
                    color: isKnownLemma(w.word, records: records, now: now)
                        ? VocabTheme.mastered
                        : VocabTheme.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                subtitle: Text(
                  w.gloss,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: VocabTheme.textMuted,
                    fontSize: 11,
                  ),
                ),
              ),
          ],
        ),
      );
    }
    if (cards.isEmpty) {
      return Center(
        child: Text(
          '没有匹配的场景组',
          style: TextStyle(color: VocabTheme.textSecondary),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      children: cards,
    );
  }
}

class _ChunkList extends ConsumerWidget {
  const _ChunkList({
    required this.query,
    required this.expanded,
    required this.onToggle,
  });

  final String query;
  final Set<String> expanded;
  final ValueChanged<String> onToggle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<VocabChunkGraph> async =
        ref.watch(vocabChunkGraphProvider);
    final Set<String> masteredKeys = ref.watch(vocabChunkMasteryProvider);
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, __) => Center(
        child: Text(
          '语块列表暂不可用',
          style: TextStyle(color: VocabTheme.textSecondary),
        ),
      ),
      data: (VocabChunkGraph graph) {
        final List<Widget> cards = <Widget>[];
        for (final VocabChunkSceneGroup g in graph.groups) {
          if (query.isNotEmpty &&
              !g.titleZh.toLowerCase().contains(query) &&
              !g.chunks.any(
                (VocabChunkItem c) => c.text.toLowerCase().contains(query),
              )) {
            continue;
          }
          final int lit = g.chunks
              .where(
                (VocabChunkItem c) => masteredKeys.contains(
                  VocabChunkMasteryController.keyFor(c.text),
                ),
              )
              .length;
          final bool complete = lit >= g.chunks.length && g.chunks.isNotEmpty;
          final String id = 'chunk:${g.sceneId}';
          cards.add(
            _GroupCard(
              badge: '语块',
              title: g.titleZh,
              subtitle: '会话语块',
              progressLabel: '${g.chunks.length} 条 · 已背会 $lit',
              complete: complete,
              open: expanded.contains(id),
              onToggle: () => onToggle(id),
              children: <Widget>[
                for (final VocabChunkItem c in g.chunks.take(40))
                  ListTile(
                    dense: true,
                    contentPadding:
                        const EdgeInsets.only(left: 28, right: 16),
                    onTap: () async {
                      final String key =
                          VocabChunkMasteryController.keyFor(c.text);
                      if (masteredKeys.contains(key)) {
                        await ref
                            .read(vocabChunkMasteryProvider.notifier)
                            .unmarkMastered(c.text);
                      } else {
                        await ref
                            .read(vocabChunkMasteryProvider.notifier)
                            .markMastered(c.text);
                      }
                    },
                    title: Text(
                      c.text,
                      style: TextStyle(
                        color: masteredKeys.contains(
                          VocabChunkMasteryController.keyFor(c.text),
                        )
                            ? VocabTheme.mastered
                            : VocabTheme.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                    subtitle: Text(
                      c.gloss.isEmpty ? '点按标记掌握' : c.gloss,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: VocabTheme.textMuted,
                        fontSize: 11,
                      ),
                    ),
                  ),
              ],
            ),
          );
        }
        if (cards.isEmpty) {
          return Center(
            child: Text(
              '没有匹配的语块组',
              style: TextStyle(color: VocabTheme.textSecondary),
            ),
          );
        }
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: cards,
        );
      },
    );
  }
}
