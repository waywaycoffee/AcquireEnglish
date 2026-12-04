import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../grammar/data/grammar_club_graph_loader.dart';
import '../../../grammar/data/grammar_knowledge_loader.dart';
import '../../../grammar/domain/grammar_graph.dart';
import '../../../grammar/domain/grammar_knowledge.dart';
import '../../../grammar/presentation/grammar_theme.dart';
import '../../domain/grammar_point_knowledge.dart';

Future<void> showGrammarPointKnowledge(
  BuildContext context, {
  required String pointId,
  required String title,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  backgroundColor: GrammarTheme.bg,
  builder: (BuildContext context) => SafeArea(
    child: SizedBox(
      height: MediaQuery.sizeOf(context).height * .8,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        children: <Widget>[
          Text(
            title,
            style: const TextStyle(
              color: GrammarTheme.textPrimary,
              fontSize: 21,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 16),
          GrammarPointKnowledge(pointId: pointId),
        ],
      ),
    ),
  ),
);

/// Read-only reference: opening a chapter never awards progress or stars.
class GrammarPointKnowledge extends ConsumerWidget {
  const GrammarPointKnowledge({super.key, required this.pointId});
  final String pointId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<GrammarKnowledgeCatalog> catalog = ref.watch(
      grammarKnowledgeProvider,
    );
    return catalog.when(
      loading: () => const Padding(
        padding: EdgeInsets.all(16),
        child: LinearProgressIndicator(),
      ),
      error: (_, __) => TextButton.icon(
        onPressed: () => ref.invalidate(grammarKnowledgeProvider),
        icon: const Icon(Icons.refresh),
        label: const Text('重新加载知识讲解'),
      ),
      data: (GrammarKnowledgeCatalog catalog) {
        final List<GrammarKnowledgeItem> items = <GrammarKnowledgeItem>[
          for (final String id in knowledgeIdsForGrammarPoint(pointId))
            if (catalog.byId(id) case final GrammarKnowledgeItem item) item,
        ];
        if (items.isEmpty) {
          return const Text(
            '从本节点的「知识讲解」关开始学习。',
            style: TextStyle(color: GrammarTheme.textSecondary),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text(
              '知识讲解',
              style: TextStyle(
                color: GrammarTheme.textPrimary,
                fontWeight: FontWeight.w800,
                fontSize: 16,
              ),
            ),
            for (final GrammarKnowledgeItem item in items) ...<Widget>[
              const SizedBox(height: 12),
              Text(
                item.name,
                style: const TextStyle(
                  color: GrammarTheme.lime,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                item.brief,
                style: const TextStyle(
                  color: GrammarTheme.textSecondary,
                  height: 1.5,
                ),
              ),
              if (item.dependsOn.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    '先修知识：${item.dependsOn.map((String id) => catalog.byId(id)?.name ?? id).join('、')}',
                    style: const TextStyle(
                      color: GrammarTheme.textMuted,
                      fontSize: 12,
                    ),
                  ),
                ),
              if (item.chapterNumber > 0) _ChapterNotes(item: item),
            ],
          ],
        );
      },
    );
  }
}

class _ChapterNotes extends ConsumerStatefulWidget {
  const _ChapterNotes({required this.item});
  final GrammarKnowledgeItem item;
  @override
  ConsumerState<_ChapterNotes> createState() => _ChapterNotesState();
}

class _ChapterNotesState extends ConsumerState<_ChapterNotes> {
  bool _expanded = false;
  @override
  Widget build(BuildContext context) {
    final AsyncValue<GrammarChapterDetail>? detail = _expanded
        ? ref.watch(grammarClubChapterProvider(widget.item.chapterNumber))
        : null;
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: const Text(
        '展开知识小节',
        style: TextStyle(color: GrammarTheme.textSecondary, fontSize: 13),
      ),
      onExpansionChanged: (bool expanded) =>
          setState(() => _expanded = expanded),
      children: <Widget>[
        if (detail != null)
          detail.when(
            loading: () => const LinearProgressIndicator(),
            error: (_, __) => TextButton(
              onPressed: () => ref.invalidate(
                grammarClubChapterProvider(widget.item.chapterNumber),
              ),
              child: const Text('重试加载小节'),
            ),
            data: (GrammarChapterDetail detail) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                for (final GrammarGraphNode section in detail.children)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          section.titleZh,
                          style: const TextStyle(
                            color: GrammarTheme.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (section.definitionZh.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              section.definitionZh,
                              style: const TextStyle(
                                color: GrammarTheme.textSecondary,
                                height: 1.5,
                              ),
                            ),
                          ),
                        for (final GrammarExample example in section.examples)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              '${example.sentenceEn}\n${example.sentenceZh}',
                              style: const TextStyle(
                                color: GrammarTheme.textSecondary,
                                height: 1.5,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
