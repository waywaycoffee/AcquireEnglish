import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../navigation/presentation/navigation_destination.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';
import '../data/grammar_club_graph_loader.dart';
import '../data/grammar_knowledge_loader.dart';
import '../data/grammar_mastery_store.dart';
import '../domain/grammar_graph.dart';
import '../domain/grammar_knowledge.dart';
import 'grammar_courseware_screen.dart';
import 'grammar_stage_screen.dart';
import 'grammar_theme.dart';

/// `/grammar/topic/:id` — knowledge node + chapter sections on demand.
class GrammarTopicScreen extends ConsumerStatefulWidget {
  const GrammarTopicScreen({required this.topicId, super.key});

  final String topicId;

  @override
  ConsumerState<GrammarTopicScreen> createState() => _GrammarTopicScreenState();
}

class _GrammarTopicScreenState extends ConsumerState<GrammarTopicScreen> {
  GrammarChapterDetail? _detail;
  bool _loadingSections = false;
  String? _sectionError;

  Future<void> _loadSections(int chapter) async {
    if (_detail != null || _loadingSections) return;
    setState(() {
      _loadingSections = true;
      _sectionError = null;
    });
    try {
      final GrammarChapterDetail detail =
          await ref.read(grammarClubChapterProvider(chapter).future);
      if (!mounted) return;
      setState(() => _detail = detail);
    } catch (_) {
      if (!mounted) return;
      setState(() => _sectionError = '评测服务暂未开通，请稍后重试');
    } finally {
      if (mounted) setState(() => _loadingSections = false);
    }
  }

  Future<void> _openCourseware(GrammarKnowledgeItem item) async {
    if (_detail == null) {
      await _loadSections(item.chapterNumber);
    }
    if (!mounted) return;
    final List<GrammarGraphNode> sections = _detail?.children ?? const <GrammarGraphNode>[];
    if (sections.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('本章小节还没拉到，稍后再试')),
      );
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => GrammarCoursewareScreen(
          chapterTitle: item.name,
          chapterNumber: item.chapterNumber,
          brief: item.brief,
          sections: sections,
        ),
      ),
    );
  }

  Future<void> _openCoursewareAt(
    GrammarKnowledgeItem item,
    GrammarGraphNode section,
  ) async {
    if (_detail == null) {
      await _loadSections(item.chapterNumber);
    }
    if (!mounted) return;
    final List<GrammarGraphNode> sections = _detail?.children ?? const <GrammarGraphNode>[];
    final int start = sections.indexWhere((GrammarGraphNode s) => s.id == section.id);
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => GrammarCoursewareScreen(
          chapterTitle: item.name,
          chapterNumber: item.chapterNumber,
          brief: item.brief,
          sections: sections.isEmpty ? <GrammarGraphNode>[section] : sections,
          initialSectionIndex: start < 0 ? 0 : start,
        ),
      ),
    );
  }

  Future<void> _openStage(GrammarKnowledgeItem item) async {
    if (_detail == null) {
      await _loadSections(item.chapterNumber);
    }
    if (!mounted) return;
    final List<GrammarGraphNode> sections =
        _detail?.children ?? const <GrammarGraphNode>[];
    if (sections.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('本章小节还没拉到，稍后再试')),
      );
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => GrammarStageScreen(
          chapterTitle: item.name,
          chapterNumber: item.chapterNumber,
          sections: sections,
        ),
      ),
    );
  }

  Future<void> _practiceChapter(String clubId) async {
    await ref.read(grammarMasteryProvider.notifier).bump(clubId);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('练习已记录，掌握度上升')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<GrammarKnowledgeCatalog> catalogAsync =
        ref.watch(grammarKnowledgeProvider);
    final Map<String, double> mastery = ref.watch(grammarMasteryProvider);

    return PadScaffold(
      currentDestination: AppNavDestination.grammar,
      showContinueLearning: false,
      backgroundColor: GrammarTheme.bg,
      topBar: PadTopBar(
        title: '知识点',
        description: '依赖路径 · 考点标签 · 按需展开小节',
        leading: IconButton(
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/grammar'),
          icon: const Icon(
            Icons.arrow_back_rounded,
            color: GrammarTheme.textPrimary,
          ),
        ),
      ),
      body: catalogAsync.when(
        loading: () => const Center(
          child: CircularProgressIndicator(color: GrammarTheme.lime),
        ),
        error: (_, __) => const Center(
          child: Text(
            '评测服务暂未开通，请稍后重试',
            style: TextStyle(color: GrammarTheme.textSecondary),
          ),
        ),
        data: (GrammarKnowledgeCatalog catalog) {
          final GrammarKnowledgeItem? item = catalog.byId(widget.topicId);
          if (item == null) {
            return const Center(
              child: Text(
                '知识点不存在',
                style: TextStyle(color: GrammarTheme.textSecondary),
              ),
            );
          }
          final double m = mastery[item.clubChapterId] ?? 0;
          final List<GrammarKnowledgeItem> deps = <GrammarKnowledgeItem>[
            for (final String id in item.dependsOn)
              if (catalog.byId(id) != null) catalog.byId(id)!,
          ];
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
            children: <Widget>[
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: GrammarTheme.card,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: GrammarTheme.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            item.name,
                            style: const TextStyle(
                              color: GrammarTheme.textPrimary,
                              fontWeight: FontWeight.w900,
                              fontSize: 20,
                            ),
                          ),
                        ),
                        _LevelChip(label: item.levelLabel),
                      ],
                    ),
                    if (item.isExamKey) ...<Widget>[
                      const SizedBox(height: 8),
                      const Text(
                        '高频考点',
                        style: TextStyle(
                          color: GrammarTheme.lime,
                          fontWeight: FontWeight.w800,
                          fontSize: 12,
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Text(
                      item.brief,
                      style: const TextStyle(
                        color: GrammarTheme.textSecondary,
                        fontSize: 16,
                        height: 1.6,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: <Widget>[
                        for (final String tag in item.tags)
                          _TagChip(label: tag),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: <Widget>[
                        Text(
                          '掌握 ${(m * 100).round()}%',
                          style: const TextStyle(
                            color: GrammarTheme.textSecondary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const Spacer(),
                        TextButton(
                          onPressed: () => _practiceChapter(item.clubChapterId),
                          child: const Text('记一次练习'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        style: GrammarTheme.primaryButton,
                        onPressed: _loadingSections
                            ? null
                            : () => _openCourseware(item),
                        icon: const Icon(Icons.slideshow_rounded, size: 20),
                        label: Text(
                          _loadingSections ? '正在准备课件…' : '课件模式（大字逐页讲）',
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        style: GrammarTheme.primaryButton,
                        onPressed: _loadingSections
                            ? null
                            : () => _openStage(item),
                        icon: const Icon(Icons.theater_comedy_rounded, size: 20),
                        label: const Text('剧场闯关（一幕一幕打）'),
                      ),
                    ),
                  ],
                ),
              ),
              if (deps.isNotEmpty) ...<Widget>[
                const SizedBox(height: 16),
                const Text(
                  '学习依赖',
                  style: TextStyle(
                    color: GrammarTheme.textPrimary,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 8),
                for (final GrammarKnowledgeItem dep in deps)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(
                      Icons.link_rounded,
                      color: GrammarTheme.limeMuted,
                    ),
                    title: Text(
                      dep.name,
                      style: const TextStyle(
                        color: GrammarTheme.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    trailing: const Icon(
                      Icons.chevron_right_rounded,
                      color: GrammarTheme.textMuted,
                    ),
                    onTap: () => context.push(
                      '/grammar/topic/${Uri.encodeComponent(dep.id)}',
                    ),
                  ),
              ],
              const SizedBox(height: 16),
              Row(
                children: <Widget>[
                  const Expanded(
                    child: Text(
                      '本章小节',
                      style: TextStyle(
                        color: GrammarTheme.textPrimary,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  if (_detail == null)
                    FilledButton(
                      style: GrammarTheme.primaryButton,
                      onPressed: _loadingSections
                          ? null
                          : () => _loadSections(item.chapterNumber),
                      child: Text(_loadingSections ? '加载中…' : '展开小节'),
                    ),
                ],
              ),
              if (_sectionError != null) ...<Widget>[
                const SizedBox(height: 8),
                Text(
                  _sectionError!,
                  style: const TextStyle(color: GrammarTheme.textSecondary),
                ),
              ],
              if (_detail != null) ...<Widget>[
                const SizedBox(height: 8),
                for (final GrammarGraphNode section in _detail!.children)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      (mastery[section.id] ?? 0) >= 0.6
                          ? Icons.check_circle
                          : Icons.circle_outlined,
                      color: GrammarTheme.lime,
                      size: 20,
                    ),
                    title: Text(
                      section.titleZh,
                      style: const TextStyle(
                        color: GrammarTheme.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                        height: 1.35,
                      ),
                    ),
                    subtitle: Text(
                      '${section.examples.length} 典型例',
                      style: const TextStyle(
                        color: GrammarTheme.textMuted,
                        fontSize: 13,
                      ),
                    ),
                    trailing: const Icon(
                      Icons.play_arrow_rounded,
                      color: GrammarTheme.limeMuted,
                    ),
                    onTap: () => _openCoursewareAt(item, section),
                  ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _LevelChip extends StatelessWidget {
  const _LevelChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: GrammarTheme.limeSoft,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: GrammarTheme.lime.withValues(alpha: 0.45)),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: GrammarTheme.lime,
          fontWeight: FontWeight.w800,
          fontSize: 12,
        ),
      ),
    );
  }
}

class _TagChip extends StatelessWidget {
  const _TagChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: GrammarTheme.bg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: GrammarTheme.border),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: GrammarTheme.textSecondary,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
