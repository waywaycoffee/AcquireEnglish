import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../navigation/presentation/navigation_destination.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';
import '../data/grammar_mastery_store.dart';
import '../domain/grammar_graph.dart';

/// `/grammar/node/:id/drill` — ≥2 active-output items + mastery bump.
class GrammarDrillScreen extends ConsumerStatefulWidget {
  const GrammarDrillScreen({
    required this.nodeId,
    required this.titleZh,
    required this.examples,
    super.key,
  });

  final String nodeId;
  final String titleZh;
  final List<GrammarExample> examples;

  @override
  ConsumerState<GrammarDrillScreen> createState() => _GrammarDrillScreenState();
}

class _DrillItem {
  const _DrillItem({
    required this.kind,
    required this.prompt,
    required this.answer,
    required this.produce,
  });

  final String kind;
  final String prompt;
  final String answer;
  final bool produce;
}

class _GrammarDrillScreenState extends ConsumerState<GrammarDrillScreen> {
  late final List<_DrillItem> _items;
  int _index = 0;
  final TextEditingController _input = TextEditingController();
  int _correct = 0;
  bool _finished = false;
  String? _feedback;

  @override
  void initState() {
    super.initState();
    _items = _buildItems(widget.titleZh, widget.examples);
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  List<_DrillItem> _buildItems(String title, List<GrammarExample> examples) {
    final List<String> sentences = <String>[
      for (final GrammarExample e in examples)
        if (e.sentenceEn.trim().isNotEmpty) e.sentenceEn.trim(),
    ];
    if (sentences.isEmpty) {
      sentences.addAll(<String>[
        'I know that she is right.',
        'The book which I bought is useful.',
      ]);
    }
    final String a = sentences.first;
    final String b = sentences.length > 1 ? sentences[1] : sentences.first;
    final List<String> words = a.split(RegExp(r'\s+'));
    final String blanked = words.length < 3
        ? a.replaceFirst(RegExp(r'\b\w+\b'), '____')
        : <String>[
            for (int i = 0; i < words.length; i++)
              i == (words.length ~/ 2) ? '____' : words[i],
          ].join(' ');
    final String missing = words.length < 3
        ? (words.isEmpty ? a : words.first)
        : words[words.length ~/ 2].replaceAll(RegExp(r'[^\w]'), '');

    return <_DrillItem>[
      _DrillItem(
        kind: '填空',
        prompt: '把空补上：\n$blanked',
        answer: missing.toLowerCase(),
        produce: false,
      ),
      _DrillItem(
        kind: '改写（主动输出）',
        prompt: '用「$title」相关结构，把下面意思写成一句英文：\n「$b」',
        answer: b.toLowerCase(),
        produce: true,
      ),
      _DrillItem(
        kind: '造句（主动输出）',
        prompt: '自己写一句包含「$title」用法的英文（至少 4 个单词）：',
        answer: '',
        produce: true,
      ),
    ];
  }

  bool _check(String raw, _DrillItem item) {
    final String t = raw.trim().toLowerCase();
    if (t.isEmpty) return false;
    if (item.kind.startsWith('造句')) {
      return t.split(RegExp(r'\s+')).length >= 4;
    }
    if (item.produce) {
      // Soft: accept if ≥50% of answer tokens appear.
      final List<String> need = item.answer
          .split(RegExp(r'[^a-z]+'))
          .where((String s) => s.length > 2)
          .toList();
      if (need.isEmpty) return t.length >= 8;
      int hit = 0;
      for (final String n in need) {
        if (t.contains(n)) hit++;
      }
      return hit >= (need.length / 2).ceil();
    }
    return t == item.answer || t.contains(item.answer);
  }

  Future<void> _submit() async {
    final _DrillItem item = _items[_index];
    final bool ok = _check(_input.text, item);
    setState(() {
      _feedback = ok ? '通过' : '再试一次或看参考后继续';
      if (ok) _correct++;
    });
    await Future<void>.delayed(const Duration(milliseconds: 450));
    if (!mounted) return;
    _input.clear();
    if (_index >= _items.length - 1) {
      final double bump = 0.15 + (_correct / _items.length) * 0.35;
      await ref.read(grammarMasteryProvider.notifier).bump(
            widget.nodeId,
            delta: bump,
          );
      if (!mounted) return;
      setState(() => _finished = true);
      return;
    }
    setState(() {
      _index++;
      _feedback = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    AppDesignTokens.brightness = Theme.of(context).brightness;
    final Color bg = AppDesignTokens.softWhite;
    final Color card = AppDesignTokens.appWhite;
    final Color text = AppDesignTokens.textPrimary;
    final Color muted = AppDesignTokens.textSecondary;
    final Color accent = AppDesignTokens.brandTeal;

    if (_finished) {
      final double m =
          ref.watch(grammarMasteryProvider)[widget.nodeId] ?? 0;
      return PadScaffold(
        currentDestination: AppNavDestination.grammar,
        showContinueLearning: false,
        backgroundColor: bg,
        topBar: PadTopBar(
          title: '练习完成',
          description: m >= 0.6 ? '已掌握' : '继续练可学会',
          leading: IconButton(
            onPressed: () => context.pop(true),
            icon: Icon(Icons.close_rounded, color: text),
          ),
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  m >= 0.6 ? Icons.check_circle : Icons.trending_up_rounded,
                  color: accent,
                  size: 56,
                ),
                const SizedBox(height: 12),
                Text(
                  '答对 $_correct / ${_items.length} · 掌握 ${(m * 100).round()}%',
                  style: TextStyle(
                    color: text,
                    fontWeight: FontWeight.w900,
                    fontSize: 18,
                  ),
                ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: () => context.pop(true),
                  child: const Text('返回知识点'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final _DrillItem item = _items[_index];
    return PadScaffold(
      currentDestination: AppNavDestination.grammar,
      showContinueLearning: false,
      backgroundColor: bg,
      topBar: PadTopBar(
        title: '语法练习',
        description: '${item.kind} · ${_index + 1}/${_items.length}',
        leading: IconButton(
          onPressed: () => context.pop(),
          icon: Icon(Icons.arrow_back_rounded, color: text),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
        children: <Widget>[
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: card,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppDesignTokens.borderGray),
            ),
            child: Text(
              item.prompt,
              style: TextStyle(color: text, height: 1.45, fontSize: 16),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _input,
            minLines: item.produce ? 3 : 1,
            maxLines: item.produce ? 5 : 2,
            style: TextStyle(color: text),
            decoration: InputDecoration(
              hintText: item.produce ? '在这里写出英文…' : '填入答案',
              filled: true,
              fillColor: card,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
          if (_feedback != null) ...<Widget>[
            const SizedBox(height: 10),
            Text(
              _feedback!,
              style: TextStyle(
                color: accent,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
          if (item.answer.isNotEmpty && item.produce) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              '参考：${item.answer}',
              style: TextStyle(color: muted, fontSize: 12),
            ),
          ],
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _submit,
            child: Text(_index == _items.length - 1 ? '完成并学会' : '下一题'),
          ),
        ],
      ),
    );
  }
}
