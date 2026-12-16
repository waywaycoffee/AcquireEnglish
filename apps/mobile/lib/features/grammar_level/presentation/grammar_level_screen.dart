import '../../shared/presentation/learning_palette.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../word_guard/presentation/fx/reward_events.dart';
import '../../grammar/presentation/grammar_example_text.dart';
import '../../grammar/presentation/grammar_theme.dart';
import '../data/grammar_level_api.dart';
import '../data/grammar_level_models.dart';
import 'widgets/agreement_hint.dart';
import '../../word_guard/presentation/fx/settlement_stars.dart';
import 'widgets/grammar_point_knowledge.dart';
import 'widgets/grammar_lesson_text.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';

/// `/grammar/level/:id` — 单关作答。
/// 讲解关直接翻卡；其余关一题一屏，交卷后由服务端算星，前端只负责呈现。
class GrammarLevelScreen extends ConsumerStatefulWidget {
  const GrammarLevelScreen({super.key, required this.levelId});

  final String levelId;

  @override
  ConsumerState<GrammarLevelScreen> createState() => _GrammarLevelScreenState();
}

class _GrammarLevelScreenState extends ConsumerState<GrammarLevelScreen> {
  int _index = 0;
  final Map<String, dynamic> _answers = <String, dynamic>{};
  bool _busy = false;
  SubmitResult? _result;
  DateTime _startedAt = DateTime.now();

  @override
  void didUpdateWidget(covariant GrammarLevelScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.levelId != widget.levelId) {
      _index = 0;
      _answers.clear();
      _result = null;
      _busy = false;
      _startedAt = DateTime.now();
    }
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<GrammarLevelDetail> detail =
        ref.watch(grammarLevelProvider(widget.levelId));
    return Scaffold(
      backgroundColor: LearningPalette.canvas,
      appBar: AppBar(
        leading: secondaryBackLeading(context),
        backgroundColor: LearningPalette.canvas,
        foregroundColor: LearningPalette.ink,
        title: Text(detail.value?.pointTitle ?? '语法关卡',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        actions: <Widget>[
          if (detail.value case final GrammarLevelDetail d)
            IconButton(
              tooltip: '知识讲解',
              icon: const Icon(Icons.menu_book_outlined),
              onPressed: () => showGrammarPointKnowledge(
                context, pointId: d.pointId, title: d.pointTitle,
              ),
            ),
        ],
      ),
      body: detail.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object e, StackTrace _) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(_grammarFailureMessage(e),
                  style: TextStyle(color: LearningPalette.muted)),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => ref.invalidate(grammarLevelProvider(widget.levelId)),
                child: const Text('重新加载'),
              ),
            ],
          ),
        ),
        data: (GrammarLevelDetail d) {
          if (d.state == 'locked') {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text('完成前面的关卡后，再来挑战这一关',
                    style: TextStyle(color: LearningPalette.muted)),
                  const SizedBox(height: 12),
                  FilledButton(onPressed: () => context.go('/grammar'),
                    child: const Text('回到闯关路径')),
                ],
              ),
            );
          }
          if (_result != null) return _ResultView(
            result: _result!,
            items: d.items,
            responses: _answers,
            onRetry: () => setState(() {
              _result = null;
              _index = 0;
              _answers.clear();
              _startedAt = DateTime.now();
            }),
            onNext: !_result!.passed || _result!.nextLevelId == null ||
                    _result!.nextLevelId == widget.levelId
                ? null
                : () {
                    context.pushReplacement('/grammar/level/${_result!.nextLevelId}');
                    ref.invalidate(grammarPathProvider);
                  },
          );
          if (d.isTeach) {
            return _TeachView(
              detail: d,
              busy: _busy,
              onDone: () async {
                if (_busy) return;
                setState(() => _busy = true);
                try {
                  final String? next = await ref.read(grammarLevelApiProvider).markViewed(d.levelId);
                  if (!context.mounted || widget.levelId != d.levelId) return;
                  ref.invalidate(grammarPathProvider);
                  ref.invalidate(grammarLevelProvider(d.levelId));
                  if (next != null && next != d.levelId) {
                    context.pushReplacement('/grammar/level/$next');
                  } else {
                    context.pop();
                  }
                } catch (e) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context)
                        .showSnackBar(SnackBar(content: Text(_grammarFailureMessage(e))));
                  }
                } finally {
                  if (mounted && widget.levelId == d.levelId) setState(() => _busy = false);
                }
              },
            );
          }
          if (d.items.isEmpty) {
            return Center(
              child: Text('这一关还在填题，先去练已上线的关卡',
                  style: TextStyle(color: LearningPalette.muted)),
            );
          }
          return _quizView(d);
        },
      ),
    );
  }

  Widget _quizView(GrammarLevelDetail d) {
    final GrammarItem item = d.items[_index];
    final bool last = _index == d.items.length - 1;
    final bool answered = _hasAnswer(item);

    return Column(
      children: <Widget>[
        LinearProgressIndicator(
          value: (_index + 1) / d.items.length,
          backgroundColor: LearningPalette.line,
          valueColor: AlwaysStoppedAnimation<Color>(LearningPalette.accent),
          minHeight: 7,
          borderRadius: BorderRadius.circular(6),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
          child: Row(
            children: <Widget>[
              Text('${_index + 1} / ${d.items.length}',
                  style: TextStyle(
                      color: LearningPalette.muted, fontSize: 12)),
              const Spacer(),
              Text('交卷后定星',
                  style: TextStyle(color: LearningPalette.muted, fontSize: 11)),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 24),
            child: _ItemBody(
              key: ValueKey<String>(item.id),
              item: item,
              answer: _answers[item.id],
              onChanged: (dynamic value) => setState(() => _answers[item.id] = value),
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
            child: Row(
              children: <Widget>[
                if (_index > 0) ...<Widget>[
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: LearningPalette.ink,
                      minimumSize: const Size(0, 50),
                    ),
                    onPressed: _busy ? null : () => setState(() => _index--),
                    child: const Text('上一题'),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: SizedBox(
                    height: 50,
                    child: FilledButton(
                      style: GrammarTheme.primaryButton.copyWith(backgroundColor: WidgetStateProperty.resolveWith((states)=>states.contains(WidgetState.disabled)?LearningPalette.line:LearningPalette.accent),foregroundColor:WidgetStateProperty.resolveWith((states)=>states.contains(WidgetState.disabled)?LearningPalette.muted:LearningPalette.onAction)),
                      onPressed: (!answered || _busy) ? null : () => last ? _submit(d) : setState(() => _index++),
                      child: _busy
                          ? const SizedBox(width: 18, height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : Text(last ? '交卷' : '下一题'),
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

  bool _hasAnswer(GrammarItem item) {
    final dynamic a = _answers[item.id];
    switch (item.type) {
      case 'sentence_build':
        return a is List && a.isNotEmpty;
      case 'fill_blank':
        if (a is! Map) return false;
        return item.blanks.every((Map<String, dynamic> b) =>
            ((a[b['id']] as String?) ?? '').trim().isNotEmpty);
      case 'error_fix':
        if (a is! Map) return false;
        return ((a['replacement'] as String?) ?? '').trim().isNotEmpty &&
            a['span'] is List;
      default:
        return a is String ? a.trim().isNotEmpty : a != null;
    }
  }

  Future<void> _submit(GrammarLevelDetail d) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final SubmitResult r = await ref.read(grammarLevelApiProvider).submit(
            d.levelId,
            _answers,
            durationS: DateTime.now().difference(_startedAt).inSeconds,
          );
      if (!mounted || widget.levelId != d.levelId) return;
      ref.invalidate(grammarPathProvider);
      ref.invalidate(grammarReviewProvider);
      ref.invalidate(grammarLevelProvider(d.levelId));
      if (r.passed) ref.read(rewardBusProvider).completeTask('语法闯关');
      setState(() => _result = r);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_grammarFailureMessage(e))));
      }
    } finally {
      if (mounted && widget.levelId == d.levelId) setState(() => _busy = false);
    }
  }
}

// ---------------- 讲解 ----------------

class _TeachView extends StatelessWidget {
  const _TeachView({required this.detail, required this.onDone, required this.busy});

  final GrammarLevelDetail detail;
  final Future<void> Function() onDone;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(18),
            children: <Widget>[
              GrammarPointKnowledge(pointId: detail.pointId),
              const SizedBox(height: 18),
              for (final TeachCard card in detail.teachCards)
                Container(
                  margin: const EdgeInsets.only(bottom: 14),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: LearningPalette.panel,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: LearningPalette.line),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(card.title,
                          style: TextStyle(
                              color: LearningPalette.ink,
                              fontSize: 16,
                              fontWeight: FontWeight.w800)),
                      const SizedBox(height: 10),
                      GrammarLessonText(card.bodyMd,
                          style: TextStyle(
                              color: LearningPalette.muted,
                              fontSize: 14,
                              height: 1.5)),
                      const SizedBox(height: 12),
                      for (final ({String en, String zh}) ex in card.examples)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: RichText(
                            text: TextSpan(
                              style: TextStyle(
                                  color: LearningPalette.ink,
                                  fontSize: 13,
                                  height: 1.4),
                              children: <InlineSpan>[
                                TextSpan(text: ex.en),
                                TextSpan(
                                    text: '  ${ex.zh}',
                                    style: TextStyle(
                                        color: LearningPalette.muted,
                                        fontSize: 12)),
                              ],
                            ),
                          ),
                        ),
                      if (card.pitfall != null && card.pitfall!.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: const Color(0x22FFC53D),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              const Icon(Icons.warning_amber_rounded,
                                  size: 16, color: Color(0xFFFFC53D)),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(card.pitfall!,
                                    style: const TextStyle(
                                        color: Color(0xFFFFD77A),
                                        fontSize: 12,
                                        height: 1.4)),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
            child: SizedBox(
              height: 50,
              child: FilledButton(
                style: GrammarTheme.primaryButton.copyWith(backgroundColor: WidgetStateProperty.resolveWith((states)=>states.contains(WidgetState.disabled)?LearningPalette.line:LearningPalette.accent),foregroundColor:WidgetStateProperty.resolveWith((states)=>states.contains(WidgetState.disabled)?LearningPalette.muted:LearningPalette.onAction)),
                onPressed: busy ? null : onDone,
                child: busy
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('学会了，去练习'),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------- 六种题型 ----------------

class _ItemBody extends StatelessWidget {
  const _ItemBody({super.key, required this.item, required this.answer, required this.onChanged});

  final GrammarItem item;
  final dynamic answer;
  final ValueChanged<dynamic> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(item.stem,
            style: TextStyle(
                color: LearningPalette.ink,
                fontSize: 17,
                fontWeight: FontWeight.w700,
                height: 1.4)),
        const SizedBox(height: 18),
        switch (item.type) {
          'choice' => _ChoiceBody(item: item, answer: answer, onChanged: onChanged),
          'fill_blank' => _FillBlankBody(item: item, answer: answer, onChanged: onChanged),
          'sentence_build' => _SentenceBuildBody(item: item, answer: answer, onChanged: onChanged),
          'error_fix' => _ErrorFixBody(item: item, answer: answer, onChanged: onChanged),
          'transform' => _TransformBody(item: item, answer: answer, onChanged: onChanged),
          _ => _TranslateBody(item: item, answer: answer, onChanged: onChanged),
        },
      ],
    );
  }
}

class _ChoiceBody extends StatelessWidget {
  const _ChoiceBody({required this.item, required this.answer, required this.onChanged});

  final GrammarItem item;
  final dynamic answer;
  final ValueChanged<dynamic> onChanged;

  @override
  Widget build(BuildContext context) {
    final String? picked = answer is String ? answer as String : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if ((item.payload['sentence'] as String?) != null) ...<Widget>[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: LearningPalette.panel,
              borderRadius: BorderRadius.circular(16),
            ),
            child: GrammarExampleText(
              sentenceEn: item.payload['sentence'] as String,
              nodeId: item.id,
              hint: false,
              style: TextStyle(
                  color: LearningPalette.ink, fontSize: 15, height: 1.5),
            ),
          ),
          Padding(
            padding: EdgeInsets.only(top: 6, bottom: 14),
            child: Text(
              '点句中单词可查词，并收进单词闪卡的词袋',
              style: TextStyle(color: LearningPalette.muted, fontSize: 11),
            ),
          ),
        ],
        for (final Map<String, dynamic> opt in item.options)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => onChanged(opt['id'] as String),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                decoration: BoxDecoration(
                  color: picked == opt['id']
                      ? LearningPalette.soft
                      : LearningPalette.panel,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: picked == opt['id']
                        ? LearningPalette.accent
                        : LearningPalette.line,
                  ),
                ),
                child: Row(
                  children: <Widget>[
                    Text(opt['id'] as String,
                        style: TextStyle(
                            color: LearningPalette.muted,
                            fontWeight: FontWeight.w700)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(opt['text'] as String,
                          style: TextStyle(
                              color: LearningPalette.ink, fontSize: 15)),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _FillBlankBody extends StatefulWidget {
  const _FillBlankBody({required this.item, required this.answer, required this.onChanged});

  final GrammarItem item;
  final dynamic answer;
  final ValueChanged<dynamic> onChanged;

  @override
  State<_FillBlankBody> createState() => _FillBlankBodyState();
}

class _FillBlankBodyState extends State<_FillBlankBody> {
  late final Map<String, TextEditingController> _controllers = <String, TextEditingController>{
    for (final Map<String, dynamic> b in widget.item.blanks)
      b['id'] as String: TextEditingController(
        text: ((widget.answer as Map?)?[b['id']] as String?) ?? '',
      ),
  };

  @override
  void dispose() {
    for (final TextEditingController c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _emit() {
    widget.onChanged(<String, String>{
      for (final MapEntry<String, TextEditingController> e in _controllers.entries)
        e.key: e.value.text,
    });
  }

  @override
  Widget build(BuildContext context) {
    final String template = (widget.item.payload['template'] as String?) ?? '';
    final List<String> parts = template.split(RegExp(r'{{[^}]+}}'));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            for (int i = 0; i < parts.length; i++) ...<Widget>[
              Text(parts[i],
                  style: TextStyle(
                      color: LearningPalette.ink, fontSize: 16, height: 1.6)),
              if (i < widget.item.blanks.length)
                _blankField(widget.item.blanks[i]),
            ],
          ],
        ),
        const SizedBox(height: 8),
        Text('提示按括号里的原形变形；否定、疑问注意助动词',
            style: TextStyle(color: LearningPalette.muted, fontSize: 11)),
      ],
    );
  }

  Widget _blankField(Map<String, dynamic> blank) {
    final String cue = (blank['cue'] as String?) ?? '';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          SizedBox(
            width: 120,
            child: TextField(
              controller: _controllers[blank['id']],
              onChanged: (_) => _emit(),
              textAlign: TextAlign.center,
              style: TextStyle(color: LearningPalette.accent, fontSize: 15),
              decoration: InputDecoration(
                isDense: true,
                hintText: cue.isEmpty ? '填空' : cue,
                hintStyle: TextStyle(
                    color: LearningPalette.muted, fontSize: 12),
                enabledBorder: UnderlineInputBorder(
                    borderSide: BorderSide(color: LearningPalette.accent)),
                focusedBorder: UnderlineInputBorder(
                    borderSide: BorderSide(color: LearningPalette.accent, width: 2)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 整句构建：点词块入句，点已选词块撤回。交互照 earthworm 的"词块池 → 答题区"，
/// 但没有搬它的代码，只用这套动作逻辑。
class _SentenceBuildBody extends StatelessWidget {
  const _SentenceBuildBody({required this.item, required this.answer, required this.onChanged});

  final GrammarItem item;
  final dynamic answer;
  final ValueChanged<dynamic> onChanged;

  @override
  Widget build(BuildContext context) {
    final List<String> chosen = answer is List ? (answer as List).cast<String>() : <String>[];
    final String? zh = item.payload['zh'] as String?;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (zh != null)
          Text(zh,
              style: TextStyle(color: LearningPalette.muted, fontSize: 13)),
        const SizedBox(height: 12),
        Container(
          width: double.infinity,
          constraints: const BoxConstraints(minHeight: 72),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: LearningPalette.soft,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: LearningPalette.line),
          ),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final String id in chosen)
                _tokenChip(
                  label: _textOf(id),
                  filled: true,
                  onTap: () => onChanged(chosen.where((String x) => x != id).toList()),
                ),
              if (chosen.isEmpty)
                Padding(
                  padding: EdgeInsets.all(8),
                  child: Text('点下面的词块按顺序拼句',
                      style: TextStyle(color: LearningPalette.muted, fontSize: 12)),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            for (final Map<String, dynamic> t in item.tokens)
              if (!chosen.contains(t['id'] as String))
                _tokenChip(
                  label: t['text'] as String,
                  filled: false,
                  onTap: () => onChanged(<String>[...chosen, t['id'] as String]),
                ),
          ],
        ),
      ],
    );
  }

  String _textOf(String id) {
    for (final Map<String, dynamic> t in item.tokens) {
      if (t['id'] == id) return t['text'] as String;
    }
    return id;
  }

  Widget _tokenChip({
    required String label,
    required bool filled,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: filled ? LearningPalette.soft : LearningPalette.panel,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: filled ? LearningPalette.accent : LearningPalette.line),
        ),
        child: Text(label,
            style: TextStyle(
              color: filled ? LearningPalette.accent : LearningPalette.ink,
              fontSize: 14,
            )),
      ),
    );
  }
}

class _TransformBody extends StatefulWidget {
  const _TransformBody({required this.item, required this.answer, required this.onChanged});

  final GrammarItem item;
  final dynamic answer;
  final ValueChanged<dynamic> onChanged;

  @override
  State<_TransformBody> createState() => _TransformBodyState();
}

class _TransformBodyState extends State<_TransformBody> {
  late final TextEditingController _c =
      TextEditingController(text: (widget.answer as String?) ?? '');

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _enBox((widget.item.payload['source'] as String?) ?? '', widget.item.id),
        const SizedBox(height: 10),
        Text((widget.item.payload['instruction'] as String?) ?? '',
            style: TextStyle(color: LearningPalette.accent, fontSize: 13)),
        const SizedBox(height: 14),
        TextField(
          controller: _c,
          onChanged: (String v) => widget.onChanged(v),
          maxLines: 3,
          minLines: 2,
          style: TextStyle(color: LearningPalette.ink, fontSize: 15),
          decoration: _inputDecoration('写出转换后的句子'),
        ),
        AgreementHint(text: _c.text),
      ],
    );
  }
}

class _TranslateBody extends StatefulWidget {
  const _TranslateBody({required this.item, required this.answer, required this.onChanged});

  final GrammarItem item;
  final dynamic answer;
  final ValueChanged<dynamic> onChanged;

  @override
  State<_TranslateBody> createState() => _TranslateBodyState();
}

class _TranslateBodyState extends State<_TranslateBody> {
  late final TextEditingController _c =
      TextEditingController(text: (widget.answer as String?) ?? '');

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _box((widget.item.payload['zh'] as String?) ?? ''),
        const SizedBox(height: 14),
        TextField(
          controller: _c,
          onChanged: (String v) => widget.onChanged(v),
          maxLines: 4,
          minLines: 3,
          style: TextStyle(color: LearningPalette.ink, fontSize: 15),
          decoration: _inputDecoration('用目标语法点译成英文'),
        ),
        AgreementHint(text: _c.text),
      ],
    );
  }
}

class _ErrorFixBody extends StatefulWidget {
  const _ErrorFixBody({required this.item, required this.answer, required this.onChanged});

  final GrammarItem item;
  final dynamic answer;
  final ValueChanged<dynamic> onChanged;

  @override
  State<_ErrorFixBody> createState() => _ErrorFixBodyState();
}

class _ErrorFixBodyState extends State<_ErrorFixBody> {
  late final List<({int start, int end, String word})> _words = () {
    final String s = (widget.item.payload['sentence'] as String?) ?? '';
    final List<({int start, int end, String word})> out = <({int start, int end, String word})>[];
    for (final RegExpMatch m in RegExp(r"[A-Za-z']+|\S").allMatches(s)) {
      out.add((start: m.start, end: m.end, word: m[0]!));
    }
    return out;
  }();

  late int? _selStart = _restoreSpan(0);
  late int? _selEnd = _restoreSpan(1);

  int? _restoreSpan(int index) {
    final dynamic answer = widget.answer;
    if (answer is! Map<String, dynamic>) return null;
    final dynamic span = answer['span'];
    return span is List<dynamic> && span.length == 2 && span[index] is int
        ? span[index] as int : null;
  }
  late final TextEditingController _c = TextEditingController(
    text: ((widget.answer as Map?)?['replacement'] as String?) ?? '',
  );

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _emit() {
    if (_selStart == null || _selEnd == null) return;
    widget.onChanged(<String, dynamic>{
      'span': <int>[_selStart!, _selEnd!],
      'replacement': _c.text,
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Wrap(
          spacing: 4,
          runSpacing: 6,
          children: <Widget>[
            for (final ({int start, int end, String word}) w in _words)
              if (RegExp(r"[A-Za-z']").hasMatch(w.word))
                InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () {
                    setState(() {
                      _selStart = w.start;
                      _selEnd = w.end;
                    });
                    _emit();
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                    decoration: BoxDecoration(
                      color: _selStart == w.start
                          ? const Color(0x33FF6B6B)
                          : Colors.transparent,
                      border: Border.all(
                        color: _selStart == w.start
                            ? const Color(0xFFFF6B6B)
                            : Colors.transparent,
                      ),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(w.word,
                        style: TextStyle(
                            color: LearningPalette.ink, fontSize: 15, height: 1.4)),
                  ),
                )
              else
                Text(w.word,
                    style: TextStyle(
                        color: LearningPalette.ink, fontSize: 15, height: 1.4)),
          ],
        ),
        const SizedBox(height: 8),
        Text('先点出有错的那个词，再写正确形式',
            style: TextStyle(color: LearningPalette.muted, fontSize: 11)),
        const SizedBox(height: 12),
        TextField(
          controller: _c,
          onChanged: (_) => _emit(),
          style: TextStyle(color: LearningPalette.accent, fontSize: 15),
          decoration: _inputDecoration('正确形式'),
        ),
      ],
    );
  }
}

BoxDecoration _cardDecoration() => BoxDecoration(
      color: LearningPalette.panel,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: LearningPalette.line),
    );

/// 英文原句：逐词可点，点词即查词并可收进闪卡词袋。
Widget _enBox(String text, String refId) => Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: _cardDecoration(),
      child: GrammarExampleText(
        sentenceEn: text,
        nodeId: refId,
        style: TextStyle(
            color: LearningPalette.ink, fontSize: 15, height: 1.5),
      ),
    );

Widget _box(String text) => Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: _cardDecoration(),
      child: Text(text,
          style: TextStyle(
              color: LearningPalette.ink, fontSize: 15, height: 1.5)),
    );

InputDecoration _inputDecoration(String hint) => InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(color: LearningPalette.muted, fontSize: 13),
      filled: true,
      fillColor: LearningPalette.panel,
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: LearningPalette.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: LearningPalette.accent),
      ),
    );

// ---------------- 结果 ----------------

class _ResultView extends StatelessWidget {
  const _ResultView({
    required this.result,
    required this.items,
    required this.responses,
    required this.onRetry,
    this.onNext,
  });

  final SubmitResult result;
  final List<GrammarItem> items;
  final Map<String, dynamic> responses;
  final VoidCallback onRetry;

  GrammarItem? _item(String id) {
    for (final GrammarItem item in items) {
      if (item.id == id) return item;
    }
    return null;
  }

  String _responseText(SubmitFeedback feedback) {
    final GrammarItem? item = _item(feedback.itemId);
    final dynamic answer = responses[feedback.itemId];
    if (answer == null) return '未作答';
    if (answer is Map) {
      if (answer.containsKey('replacement')) return '${answer['replacement']}';
      return answer.values.join(' / ');
    }
    String label(dynamic value) {
      if (item != null) {
        final List<Map<String, dynamic>> choices = item.type == 'sentence_build' ? item.tokens : item.options;
        for (final Map<String, dynamic> option in choices) {
          if (option['id'] == value) return '${option['text']}';
        }
      }
      return '$value';
    }
    return answer is List ? answer.map(label).join(' ') : label(answer);
  }
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 24, 18, 32),
      children: <Widget>[
        Center(
          child: Column(
            children: <Widget>[
              SettlementStars(stars: result.stars, size: 40),
              const SizedBox(height: 10),
              Text(
                result.stars >= 3
                    ? '三星，零错零提示'
                    : (result.passed ? '过关，还能再稳一点' : '没过，再看一遍讲解'),
                style: TextStyle(
                    color: LearningPalette.ink,
                    fontSize: 18,
                    fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              Text(
                '正确率 ${(result.accuracy * 100).round()}% · 错 ${result.wrong}/${result.total} 题 · 最好成绩 ${result.bestStars} 星',
                style: TextStyle(color: LearningPalette.muted, fontSize: 12),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        for (final SubmitFeedback f in result.feedback)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: LearningPalette.panel,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: f.correct ? const Color(0x338CFF00) : const Color(0x33FF6B6B),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Icon(
                      f.correct ? Icons.check_circle_rounded : Icons.cancel_rounded,
                      size: 16,
                      color: f.correct ? LearningPalette.accent : const Color(0xFFFF6B6B),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        f.correct ? '答对' : (f.reason.isEmpty ? '答错' : f.reason),
                        style: TextStyle(
                          color: f.correct ? LearningPalette.accent : const Color(0xFFFF9B9B),
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                if (_item(f.itemId) case final GrammarItem item) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(item.stem, style: TextStyle(
                    color: LearningPalette.ink, height: 1.4)),
                ],
                const SizedBox(height: 6),
                Text('你的答案：${_responseText(f)}',
                  style: TextStyle(color: LearningPalette.muted, fontSize: 13)),
                if (!f.correct && f.answer.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 6),
                  Text('正确答案：${f.answer}',
                      style: TextStyle(
                          color: LearningPalette.ink, fontSize: 13)),
                ],
                if (f.explanation.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 6),
                  Text(f.explanation,
                      style: TextStyle(
                          color: LearningPalette.muted,
                          fontSize: 12,
                          height: 1.45)),
                ],
              ],
            ),
          ),
        const SizedBox(height: 8),
        Row(
          children: <Widget>[
            Expanded(
              child: OutlinedButton(
                onPressed: onRetry,
                style: OutlinedButton.styleFrom(
                  foregroundColor: LearningPalette.ink,
                  side: BorderSide(color: LearningPalette.line),
                  minimumSize: const Size(0, 48),
                ),
                child: const Text('再来一次'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                style: GrammarTheme.primaryButton.copyWith(backgroundColor: WidgetStateProperty.resolveWith((states)=>states.contains(WidgetState.disabled)?LearningPalette.line:LearningPalette.accent),foregroundColor:WidgetStateProperty.resolveWith((states)=>states.contains(WidgetState.disabled)?LearningPalette.muted:LearningPalette.onAction)),
                onPressed: onNext ?? () => context.pop(),
                child: Text(onNext == null ? '返回路径' : '下一关'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

String _grammarFailureMessage(Object error) {
  if (error is DioException) {
    if (error.response?.statusCode == 401) return '登录状态已失效，请重新登录';
    if (error.response?.statusCode == 403) return '请先完成前面的关卡，再来挑战这一关';
  }
  return '暂时无法完成请求，请稍后重试';
}
