import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../navigation/presentation/navigation_destination.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';
import '../data/grammar_club_graph_loader.dart';
import '../data/grammar_mastery_store.dart';
import '../domain/grammar_graph.dart';
import 'grammar_courseware_screen.dart';
import 'grammar_stage_screen.dart';
import 'grammar_drill_screen.dart';
import 'grammar_example_text.dart';

/// `/grammar/node/:id` — section detail + examples + drill.
class GrammarNodeScreen extends ConsumerStatefulWidget {
  const GrammarNodeScreen({required this.nodeId, super.key});

  final String nodeId;

  @override
  ConsumerState<GrammarNodeScreen> createState() => _GrammarNodeScreenState();
}

class _GrammarNodeScreenState extends ConsumerState<GrammarNodeScreen> {
  GrammarGraphNode? _node;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(_load);
  }

  int? _chapterFromId(String id) {
    final RegExpMatch? m = RegExp(r'club\.ch(\d{2})').firstMatch(id);
    if (m == null) return null;
    return int.tryParse(m.group(1)!);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final int? chapter = _chapterFromId(widget.nodeId);
    if (chapter == null) {
      setState(() {
        _loading = false;
        _error = '节点不存在';
      });
      return;
    }
    try {
      final GrammarChapterDetail detail =
          await ref.read(grammarClubChapterProvider(chapter).future);
      GrammarGraphNode? found;
      for (final GrammarGraphNode n in detail.children) {
        if (n.id == widget.nodeId) {
          found = n;
          break;
        }
      }
      if (!mounted) return;
      setState(() {
        _node = found;
        _loading = false;
        if (found == null) _error = '节点不存在';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '评测服务暂未开通，请稍后重试';
      });
    }
  }

  String _sourceTypeLabel(GrammarExample ex) {
    final String t = (ex.sourceType).trim().toLowerCase();
    if (t.contains('video') || t.contains('user_video')) return '视频遭遇';
    if (t.contains('reading') || t.contains('book')) return '阅读遭遇';
    if (t.contains('phrase') || t.contains('scene')) return '情景句';
    if (t.contains('analyze') || t.contains('ai')) return 'AI 解析';
    if (ex.sourceLabel.trim().isNotEmpty) return ex.sourceLabel;
    return '系统典型';
  }

  void _openCourseware() {
    final GrammarGraphNode? node = _node;
    if (node == null) return;
    final int? chapter = _chapterFromId(node.id) ?? node.chapter;
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => GrammarCoursewareScreen(
          chapterTitle: node.titleZh,
          chapterNumber: chapter ?? 0,
          brief: node.definitionZh,
          sections: <GrammarGraphNode>[node],
        ),
      ),
    );
  }

  void _openStage() {
    final GrammarGraphNode? node = _node;
    if (node == null) return;
    final int? chapter = _chapterFromId(node.id) ?? node.chapter;
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => GrammarStageScreen(
          chapterTitle: node.titleZh,
          chapterNumber: chapter ?? 0,
          sections: <GrammarGraphNode>[node],
        ),
      ),
    );
  }

  Future<void> _openDrill() async {
    final GrammarGraphNode? node = _node;
    if (node == null) return;
    final Object? done = await Navigator.of(context).push<Object?>(
      MaterialPageRoute<Object?>(
        builder: (_) => GrammarDrillScreen(
          nodeId: node.id,
          titleZh: node.titleZh,
          examples: node.examples,
        ),
      ),
    );
    if (done == true && mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    AppDesignTokens.brightness = Theme.of(context).brightness;
    final GrammarGraphNode? node = _node;
    final double mastery =
        node == null ? 0 : ref.watch(grammarMasteryProvider)[node.id] ?? 0;
    final List<GrammarExample> examples = node?.examples ?? const <GrammarExample>[];
    final List<GrammarExample> shown =
        examples.length <= 10 ? examples : examples.take(10).toList();

    return PadScaffold(
      currentDestination: AppNavDestination.grammar,
      showContinueLearning: false,
      backgroundColor: AppDesignTokens.softWhite,
      topBar: PadTopBar(
        title: node?.titleZh ?? '知识点',
        description: mastery >= 0.6
            ? '已标绿 · ${(mastery * 100).round()}%'
            : '掌握度 ${(mastery * 100).round()}%',
        leading: IconButton(
          onPressed: () => context.pop(),
          icon: Icon(
            Icons.arrow_back_rounded,
            color: AppDesignTokens.textPrimary,
          ),
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Text(
                    _error!,
                    style: TextStyle(color: AppDesignTokens.textSecondary),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
                  children: <Widget>[
                    if ((node?.definitionZh ?? '').isNotEmpty)
                      Text(
                        node!.definitionZh,
                        style: TextStyle(
                          color: AppDesignTokens.textSecondary,
                          height: 1.7,
                          fontSize: 17,
                        ),
                      ),
                    const SizedBox(height: 18),
                    Text(
                      '典型例证（${shown.length}${examples.length > 10 ? ' / ${examples.length}' : ''}）',
                      style: TextStyle(
                        color: AppDesignTokens.textPrimary,
                        fontWeight: FontWeight.w900,
                        fontSize: 19,
                      ),
                    ),
                    if (shown.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          '点句中的单词可以查词，并收进单词闪卡的词袋',
                          style: TextStyle(
                            color: AppDesignTokens.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    const SizedBox(height: 10),
                    if (shown.isEmpty)
                      Text(
                        '暂无系统例句 · 可从 AI 解析「收入脚手架」',
                        style: TextStyle(color: AppDesignTokens.textSecondary),
                      )
                    else
                      for (final GrammarExample ex in shown)
                        Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: AppDesignTokens.appWhite,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: AppDesignTokens.borderGray,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: AppDesignTokens.softWhite,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: AppDesignTokens.borderGray,
                                  ),
                                ),
                                child: Text(
                                  _sourceTypeLabel(ex),
                                  style: TextStyle(
                                    color: AppDesignTokens.brandTeal,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              GrammarExampleText(
                                sentenceEn: ex.sentenceEn,
                                nodeId: node!.id,
                                style: TextStyle(
                                  color: AppDesignTokens.textPrimary,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 19,
                                  height: 1.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                    if (examples.length > 10)
                      Text(
                        '已封顶展示 10 条，更多留在练习与遭遇里',
                        style: TextStyle(
                          color: AppDesignTokens.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: _openCourseware,
                        icon: const Icon(Icons.slideshow_rounded, size: 20),
                        label: const Text('课件模式（大字逐页讲）'),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF8CFF00),
                          foregroundColor: const Color(0xFF102000),
                          minimumSize: const Size(0, 48),
                        ),
                        onPressed: _openStage,
                        child: const Text('剧场闯关（一幕一幕打）'),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton(
                        onPressed: _openDrill,
                        child: const Text('文字练习（含主动输出）'),
                      ),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton(
                      onPressed: () => context.push('/grammar/scenes'),
                      child: const Text('相关情景袋'),
                    ),
                    if ((node?.sourceUrl ?? '').isNotEmpty) ...<Widget>[
                      const SizedBox(height: 10),
                      TextButton(
                        onPressed: () async {
                          final Uri uri = Uri.parse(node!.sourceUrl);
                          await launchUrl(
                            uri,
                            mode: LaunchMode.externalApplication,
                          );
                        },
                        child: Text(
                          '打开语法俱乐部原文',
                          style: TextStyle(color: AppDesignTokens.brandTeal),
                        ),
                      ),
                    ],
                  ],
                ),
    );
  }
}
