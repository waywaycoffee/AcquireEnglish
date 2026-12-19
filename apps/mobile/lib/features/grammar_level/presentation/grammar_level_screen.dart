import '../../word_guard/presentation/study_run_reward.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../word_guard/presentation/fx/reward_events.dart';
import '../../grammar/presentation/grammar_example_text.dart';
import '../data/grammar_level_api.dart';
import '../data/grammar_level_models.dart';
import 'widgets/agreement_hint.dart';
import '../../word_guard/presentation/fx/settlement_stars.dart';
import 'widgets/grammar_point_knowledge.dart';
import 'widgets/grammar_classroom.dart';
import '../../shared/presentation/pad/arcade_hub_theme.dart';
import '../../shared/presentation/pad/arcade_quiz.dart';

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
    final String title = detail.value?.pointTitle ?? '语法闯关';
    return ArcadeQuizScaffold(
      title: title,
      chip: _result != null ? '结算' : '第 ${_index + 1} 题',
      onBack: () => context.pop(),
      actions: <Widget>[
        if (detail.value case final GrammarLevelDetail d)
          IconButton(
            tooltip: '知识讲解',
            icon: Icon(Icons.menu_book_outlined, color: context.arcade.snow),
            onPressed: () => showGrammarPointKnowledge(
              context, pointId: d.pointId, title: d.pointTitle,
            ),
          ),
      ],
      body: detail.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object e, StackTrace _) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(_grammarFailureMessage(e),
                  style: TextStyle(color: context.arcade.mist)),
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
                    style: TextStyle(color: context.arcade.mist)),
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
            return GrammarClassroom(
              key: ValueKey(d.levelId),
              detail: d,
              busy: _busy,
              onDone: () async {
                if (_busy) return;
                setState(() => _busy = true);
                try {
                  final String? next = await ref.read(grammarLevelApiProvider).markViewed(d.levelId);
                  if (!context.mounted || widget.levelId != d.levelId) return;
                  await offerStudyRun(context, ref, 'grammar', [d.levelId]);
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
                  style: TextStyle(color: context.arcade.mist)),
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
        ArcadeQuizMeta(
          left: d.pointTitle,
          right: '${_index + 1} / ${d.items.length}',
        ),
        ArcadeSegmentedProgress(total: d.items.length, index: _index),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
          child: Align(
            alignment: Alignment.centerRight,
            child: Text('交卷后定星',
                style: TextStyle(color: context.arcade.mist, fontSize: 13)),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 24),
            child: _ItemBody(
              key: ValueKey<String>(item.id),
              item: item,
              answer: _answers[item.id],
              onChanged: (dynamic value) => setState(() => _answers[item.id] = value),
            ),
          ),
        ),
        if (_index > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: _busy ? null : () => setState(() => _index--),
                child: Text('上一题',
                    style: TextStyle(
                        color: context.arcade.snow, fontWeight: FontWeight.w700)),
              ),
            ),
          ),
        ArcadeQuizCta(
          label: last ? '交卷' : '下一题',
          busy: _busy,
          onPressed: (!answered || _busy)
              ? null
              : () => last ? _submit(d) : setState(() => _index++),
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
        return (a['deleteSpan'] is List || ((a['replacement'] as String?) ?? '').trim().isNotEmpty) &&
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
        ArcadeStemCard(
          tags: <Widget>[
            ArcadeTag(_typeLabel(item.type)),
            const ArcadeTag('交卷后定星', ghost: true),
          ],
          child: Text(item.stem,
              style: TextStyle(
                  color: context.arcade.snow,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  height: 1.35)),
        ),
        const SizedBox(height: 16),
        switch (item.type) {
          'choice' => _ChoiceBody(item: item, answer: answer, onChanged: onChanged),
          'fill_blank' => _FillBlankBody(item: item, answer: answer, onChanged: onChanged),
          'sentence_build' => _SentenceBuildBody(item: item, answer: answer, onChanged: onChanged),
          'error_fix' => GrammarErrorFixBody(item: item, answer: answer, onChanged: onChanged),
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
              color: context.arcade.panel,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: context.arcade.edge),
            ),
            child: GrammarExampleText(
              sentenceEn: explainPattern(item.payload['sentence'] as String),
              nodeId: item.id,
              hint: false,
              style: TextStyle(
                  color: context.arcade.snow, fontSize: 20, height: 1.5),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 14),
            child: Text(
              '点句中单词可查词，并收进单词闪卡的词袋',
              style: TextStyle(color: context.arcade.mist, fontSize: 14),
            ),
          ),
        ],
        for (final Map<String, dynamic> opt in item.options)
          ArcadeOption(
            label: opt['id'] as String,
            text: explainPattern(opt['text'] as String),
            state: picked == opt['id']
                ? ArcadeOptionState.picked
                : ArcadeOptionState.idle,
            onTap: () => onChanged(opt['id'] as String),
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
                      color: context.arcade.snow, fontSize: 20, height: 1.6)),
              if (i < widget.item.blanks.length)
                _blankField(widget.item.blanks[i]),
            ],
          ],
        ),
        const SizedBox(height: 8),
        Text('提示按括号里的原形变形；否定、疑问注意助动词',
            style: TextStyle(color: context.arcade.mist, fontSize: 14)),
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
            width: 156,
            child: TextField(
              textCapitalization: TextCapitalization.none,
              autocorrect: false,
              enableSuggestions: false,
              controller: _controllers[blank['id']],
              onChanged: (_) => _emit(),
              textAlign: TextAlign.center,
              style: TextStyle(color: context.quiz.lav, fontSize: 20),
              decoration: InputDecoration(
                isDense: true,
                hintText: cue.isEmpty ? '填空' : cue,
                hintStyle: TextStyle(
                    color: context.arcade.mist, fontSize: 15),
                enabledBorder: UnderlineInputBorder(
                    borderSide: BorderSide(color: context.quiz.lav)),
                focusedBorder: UnderlineInputBorder(
                    borderSide: BorderSide(color: context.quiz.lav, width: 2)),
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
              style: TextStyle(color: context.arcade.mist, fontSize: 16)),
        const SizedBox(height: 12),
        Container(
          width: double.infinity,
          constraints: const BoxConstraints(minHeight: 72),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: context.quiz.pick,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: context.arcade.edge),
          ),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final String id in chosen)
                _tokenChip(
                  context: context,
                  label: _textOf(id),
                  filled: true,
                  onTap: () => onChanged(chosen.where((String x) => x != id).toList()),
                ),
              if (chosen.isEmpty)
                Padding(
                  padding: EdgeInsets.all(8),
                  child: Text('点下面的词块按顺序拼句',
                      style: TextStyle(color: context.arcade.mist, fontSize: 15)),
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
                  context: context,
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
    required BuildContext context,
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
          color: filled ? context.quiz.pick : context.arcade.panel,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: filled ? context.quiz.lav : context.arcade.edge),
        ),
        child: Text(label,
            style: TextStyle(
              color: filled ? context.quiz.lav : context.arcade.snow,
              fontSize: 18,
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
        _enBox(context, (widget.item.payload['source'] as String?) ?? '', widget.item.id),
        const SizedBox(height: 10),
        Text((widget.item.payload['instruction'] as String?) ?? '',
            style: TextStyle(color: context.quiz.lav, fontSize: 16)),
        const SizedBox(height: 14),
        TextField(
          textCapitalization: TextCapitalization.none,
          autocorrect: false,
          enableSuggestions: false,
          controller: _c,
          onChanged: (String v) => widget.onChanged(v),
          maxLines: 3,
          minLines: 2,
          style: TextStyle(color: context.arcade.snow, fontSize: 20),
          decoration: _inputDecoration(context, '写出转换后的句子'),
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
        _box(context, (widget.item.payload['zh'] as String?) ?? ''),
        const SizedBox(height: 14),
        TextField(
          textCapitalization: TextCapitalization.none,
          autocorrect: false,
          enableSuggestions: false,
          controller: _c,
          onChanged: (String v) => widget.onChanged(v),
          maxLines: 4,
          minLines: 3,
          style: TextStyle(color: context.arcade.snow, fontSize: 20),
          decoration: _inputDecoration(context, '用目标语法点译成英文'),
        ),
        AgreementHint(text: _c.text),
      ],
    );
  }
}

class GrammarErrorFixBody extends StatefulWidget {
  const GrammarErrorFixBody({required this.item, required this.answer, required this.onChanged});

  final GrammarItem item;
  final dynamic answer;
  final ValueChanged<dynamic> onChanged;

  @override
  State<GrammarErrorFixBody> createState() => _FixState();
}

class _FixState extends State<GrammarErrorFixBody> {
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
    final dynamic span = answer['deleteSpan'] ?? answer['span'];
    return span is List<dynamic> && span.length == 2 && span[index] is int
        ? span[index] as int : null;
  }
  late bool deleting = (widget.answer as Map?)?['deleteSpan'] is List;
  late final TextEditingController _c = TextEditingController(
    text: deleting ? '' : ((widget.answer as Map?)?['replacement'] as String?) ?? '',
  );

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _emit() {
    if (_selStart == null || _selEnd == null) return;
    if (deleting) {
      final String sentence = widget.item.payload['sentence'] as String;
      final dynamic span = widget.item.payload['error_span'];
      int start = _selStart!, end = _selEnd!;
      // The grader expects the remaining phrase, e.g. is works -> works.
      if (span is List && span.length == 2 && span[0] is int && span[1] is int &&
          (span[0] as int)>=0 && (span[0] as int)<=start && (span[1] as int)>=end && (span[1] as int)<=sentence.length) {
        start = span[0] as int;
        end = span[1] as int;
      }
      widget.onChanged(<String,dynamic>{
        'deleteSpan': [_selStart!,_selEnd!],
        'span': [start,end],
        'replacement': (sentence.substring(start,_selStart!)+sentence.substring(_selEnd!,end))
            .trim().replaceAll(RegExp(r'\s+'),' '),
      });
      return;
    }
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
                      deleting = false;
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
                            color: context.arcade.snow, fontSize: 20, height: 1.4)),
                  ),
                )
              else
                Text(w.word,
                    style: TextStyle(
                        color: context.arcade.snow, fontSize: 20, height: 1.4)),
          ],
        ),
        const SizedBox(height: 8),
        Text('点选有错的词，再输入正确形式或直接去掉它',
            style: TextStyle(color: context.arcade.mist, fontSize: 14)),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          key: const Key('grammar-delete'),
          onPressed: _selStart == null ? null : () {
            FocusScope.of(context).unfocus();
            setState(() { deleting = !deleting; _c.clear(); });
            _emit();
          },
          icon: Icon(deleting ? Icons.undo : Icons.remove_circle_outline),
          label: Text(deleting ? '撤销去掉' : _selStart == null ? '去掉选中的词' :
              '去掉 ${(widget.item.payload['sentence'] as String).substring(_selStart!,_selEnd!)}'),
        ),
        if(deleting)
          Text('修改后：${(widget.item.payload['sentence'] as String).replaceRange(_selStart!,_selEnd!,'').trim().replaceAll(RegExp(r'\s+'),' ')}',
            style: TextStyle(color:context.quiz.lav,fontSize:19)),
        if(!deleting) TextField(
          textCapitalization: TextCapitalization.none,
          autocorrect: false,
          enableSuggestions: false,
          controller: _c,
          onChanged: (_) => _emit(),
          style: TextStyle(color: context.quiz.lav, fontSize: 20),
          decoration: _inputDecoration(context, '正确形式'),
        ),
      ],
    );
  }
}

String _typeLabel(String type) => switch (type) {
      'choice' => '选择',
      'fill_blank' => '填空',
      'sentence_build' => '组句',
      'error_fix' => '改错',
      'transform' => '转换',
      _ => '翻译',
    };

BoxDecoration _cardDecoration(BuildContext context) => BoxDecoration(
      color: context.arcade.panel,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: context.arcade.edge),
    );

/// 英文原句：逐词可点，点词即查词并可收进闪卡词袋。
Widget _enBox(BuildContext context, String text, String refId) => Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: _cardDecoration(context),
      child: GrammarExampleText(
        sentenceEn: text,
        nodeId: refId,
        style: TextStyle(
            color: context.arcade.snow, fontSize: 20, height: 1.5),
      ),
    );

Widget _box(BuildContext context, String text) => Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: _cardDecoration(context),
      child: Text(text,
          style: TextStyle(
              color: context.arcade.snow, fontSize: 20, height: 1.5)),
    );

InputDecoration _inputDecoration(BuildContext context, String hint) => InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(color: context.arcade.mist, fontSize: 13),
      filled: true,
      fillColor: context.arcade.panel,
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: context.arcade.edge),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: context.quiz.lav),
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
      final dynamic removed = answer['deleteSpan'];
      if (removed is List && removed.length == 2 && item != null) {
        return '去掉 ${(item.payload['sentence'] as String).substring(removed[0] as int, removed[1] as int)}';
      }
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
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 32),
      children: <Widget>[
        ArcadeStemCard(
          tags: <Widget>[
            ArcadeTag(result.passed ? '通关' : '再练'),
          ],
          child: Column(
            children: <Widget>[
              SettlementStars(stars: result.stars, size: 40),
              const SizedBox(height: 10),
              Text(
                result.stars >= 3
                    ? '三星，零错零提示'
                    : (result.passed ? '过关，还能再稳一点' : '没过，再看一遍讲解'),
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: context.arcade.snow,
                    fontSize: 18,
                    fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              Text(
                '正确率 ${(result.accuracy * 100).round()}% · 错 ${result.wrong}/${result.total} 题 · 最好成绩 ${result.bestStars} 星',
                textAlign: TextAlign.center,
                style: TextStyle(color: context.arcade.mist, fontSize: 12),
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
              color: context.arcade.panel,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: f.correct ? context.arcade.mint : context.arcade.coral,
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
                      color: f.correct ? context.arcade.mint : context.arcade.coral,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        f.correct ? '答对' : (f.reason.isEmpty ? '答错' : f.reason),
                        style: TextStyle(
                          color: f.correct ? context.arcade.mint : context.arcade.coral,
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
                    color: context.arcade.snow, height: 1.4)),
                ],
                const SizedBox(height: 6),
                Text('你的答案：${_responseText(f)}',
                  style: TextStyle(color: context.arcade.mist, fontSize: 13)),
                if (!f.correct && f.answer.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 6),
                  Text('正确答案：${f.answer}',
                      style: TextStyle(
                          color: context.arcade.snow, fontSize: 13)),
                ],
                if (f.explanation.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 6),
                  Text(f.explanation,
                      style: TextStyle(
                          color: context.arcade.mist,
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
                  foregroundColor: context.arcade.snow,
                  side: BorderSide(color: context.arcade.edge),
                  minimumSize: const Size(0, 48),
                ),
                child: const Text('再来一次'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: context.arcade.coral,
                  foregroundColor: context.quiz.onCoral,
                  minimumSize: const Size(0, 48),
                ),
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
