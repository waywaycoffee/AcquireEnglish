import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../navigation/presentation/navigation_destination.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';
import '../data/grammar_club_graph_loader.dart';
import '../data/grammar_mastery_store.dart';
import '../domain/grammar_graph.dart';
import 'grammar_theme.dart';

/// `/grammar/node/:id` — section detail + examples + practice bump.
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

  Future<void> _practice() async {
    final GrammarGraphNode? node = _node;
    if (node == null) return;
    await ref.read(grammarMasteryProvider.notifier).bump(node.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('练习已记录，掌握度上升')),
    );
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final GrammarGraphNode? node = _node;
    final double mastery =
        node == null ? 0 : ref.watch(grammarMasteryProvider)[node.id] ?? 0;

    return PadScaffold(
      currentDestination: AppNavDestination.grammar,
      showContinueLearning: false,
      backgroundColor: GrammarTheme.bg,
      topBar: PadTopBar(
        title: node?.titleZh ?? '知识点',
        description: mastery >= 0.6
            ? '已标绿 · ${(mastery * 100).round()}%'
            : '掌握度 ${(mastery * 100).round()}%',
        leading: IconButton(
          onPressed: () => context.pop(),
          icon: const Icon(Icons.arrow_back_rounded,
              color: GrammarTheme.textPrimary),
        ),
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(color: GrammarTheme.lime),
            )
          : _error != null
              ? Center(
                  child: Text(
                    _error!,
                    style: const TextStyle(color: GrammarTheme.textSecondary),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
                  children: <Widget>[
                    if ((node?.definitionZh ?? '').isNotEmpty)
                      Text(
                        node!.definitionZh,
                        style: const TextStyle(
                          color: GrammarTheme.textSecondary,
                          height: 1.5,
                          fontSize: 14,
                        ),
                      ),
                    const SizedBox(height: 18),
                    const Text(
                      '典型例证',
                      style: TextStyle(
                        color: GrammarTheme.textPrimary,
                        fontWeight: FontWeight.w900,
                        fontSize: 17,
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (node!.examples.isEmpty)
                      const Text(
                        '暂无系统例句 · 可在日常遭遇中收入',
                        style: TextStyle(color: GrammarTheme.textMuted),
                      )
                    else
                      for (final GrammarExample ex in node.examples)
                        Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: GrammarTheme.card,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: GrammarTheme.border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                ex.sourceLabel.isEmpty
                                    ? '系统典型'
                                    : ex.sourceLabel,
                                style: const TextStyle(
                                  color: GrammarTheme.limeMuted,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                ex.sentenceEn,
                                style: const TextStyle(
                                  color: GrammarTheme.textPrimary,
                                  fontWeight: FontWeight.w800,
                                  height: 1.35,
                                ),
                              ),
                            ],
                          ),
                        ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        style: GrammarTheme.primaryButton,
                        onPressed: _practice,
                        child: const Text('开始练习（主动输出占位）'),
                      ),
                    ),
                    if ((node.sourceUrl).isNotEmpty) ...<Widget>[
                      const SizedBox(height: 10),
                      TextButton(
                        onPressed: () async {
                          final Uri uri = Uri.parse(node.sourceUrl);
                          await launchUrl(
                            uri,
                            mode: LaunchMode.externalApplication,
                          );
                        },
                        child: const Text(
                          '打开语法俱乐部原文',
                          style: TextStyle(color: GrammarTheme.limeMuted),
                        ),
                      ),
                    ],
                  ],
                ),
    );
  }
}
