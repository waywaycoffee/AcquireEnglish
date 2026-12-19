import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../shared/presentation/pad/arcade_hub_theme.dart';
import '../../shared/presentation/pad/arcade_quiz.dart';
import '../domain/cambridge_catalog.dart';
import '../domain/cambridge_mock.dart';

const _examples = {
  CambridgeLevelId.ket: [
    'Hi Sam, I’m free on Saturday. Shall we meet outside the park at ten?',
    'When I reached the bus stop, the bus was already turning the corner.',
  ],
  CambridgeLevelId.pet: [
    'Thanks for asking! If you want somewhere peaceful, I’d recommend the lake near my school.',
    'At first, it seemed like an ordinary Tuesday. Then I noticed a small envelope on my desk.',
  ],
  CambridgeLevelId.fce: [
    'Preparing for a career is one purpose of education, but predicting what skills a teenager will need in twenty years is difficult.',
    'What if you could explore a thousand years of history without ever getting on a bus? Spend a weekend in York and find out.',
  ],
};

class CambridgeTraining extends StatefulWidget {
  const CambridgeTraining(this.level, {super.key});
  final CambridgeLevel level;
  @override
  State<CambridgeTraining> createState() => _TrainingState();
}

class _TrainingState extends State<CambridgeTraining> {
  SharedPreferences? prefs;
  String keyFor(int i) => 'cambridge.mock.v1.${widget.level.code}.$i';
  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((value) {
      if (mounted) setState(() => prefs = value);
    });
  }

  @override
  Widget build(BuildContext context) {
    final papers = mockPapers[widget.level.id]!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('分级训练 · 原创短模考', style: Theme.of(context).textTheme.titleMedium),
        const Text('先学专项，再计时完成读、听、写、说。客观题自动批改，写作和口语自评。'),
        for (int i = 0; i < papers.length; i++)
          Builder(
            builder: (context) {
              final saved = prefs?.getString(keyFor(i));
              final record = saved == null
                  ? null
                  : jsonDecode(saved) as Map<String, dynamic>;
              final answers = (record?['answers'] as List<dynamic>?)
                  ?.cast<int?>();
              final wrong = answers == null ? null : papers[i].missed(answers);
              final minutes = [12, 22, 32][widget.level.id.index];
              Future<void> open({
                bool review = false,
                bool retry = false,
              }) async {
                await Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => _Attempt(
                      level: widget.level,
                      index: i,
                      minutes: minutes,
                      record: review ? record : null,
                      retry: retry ? wrong : null,
                      save: (data) =>
                          prefs!.setString(keyFor(i), jsonEncode(data)),
                    ),
                  ),
                );
                if (mounted) setState(() {});
              }

              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${i == 0 ? "A" : "B"} 卷 · $minutes 分钟',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 6),
                      ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        title: Text(
                          '考前微课 · ${papers[i].lesson.split(' · ').first}',
                        ),
                        children: [Text(papers[i].lesson.split(' · ').last)],
                      ),
                      if (wrong != null)
                        Text(
                          '最近一次 · 客观题 ${papers[i].items.length - wrong.length}/${papers[i].items.length}',
                        ),
                      Wrap(
                        spacing: 6,
                        children: [
                          FilledButton(
                            onPressed: prefs == null ? null : () => open(),
                            child: Text(record == null ? '开始模考' : '重新模考'),
                          ),
                          if (record != null)
                            TextButton(
                              onPressed: () => open(review: true),
                              child: const Text('查看复盘'),
                            ),
                          if (wrong != null && wrong.isNotEmpty)
                            TextButton(
                              onPressed: () => open(retry: true),
                              child: Text('重练 ${wrong.length} 题'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}

class _Attempt extends StatefulWidget {
  const _Attempt({
    required this.level,
    required this.index,
    required this.minutes,
    required this.save,
    this.record,
    this.retry,
  });
  final CambridgeLevel level;
  final int index, minutes;
  final Map<String, dynamic>? record;
  final List<int>? retry;
  final Future<bool> Function(Map<String, Object> data) save;
  @override
  State<_Attempt> createState() => _AttemptState();
}

class _AttemptState extends State<_Attempt> {
  late final paper = mockPapers[widget.level.id]![widget.index];
  late final ids = widget.retry ?? List.generate(paper.items.length, (i) => i);
  late final answers =
      (widget.record?['answers'] as List<dynamic>?)?.cast<int?>() ??
      List<int?>.filled(paper.items.length, null);
  late final writing = TextEditingController(
    text: widget.record?['text'] as String?,
  );
  late bool spoken = widget.record?['spoken'] == true;
  late bool done = widget.record != null;
  late int seconds = widget.minutes * 60;
  final scroll = ScrollController();
  final plays = <int, int>{};
  FlutterTts? voice;
  bool playing = false;
  Timer? timer;
  int cursor = 0;
  @override
  void initState() {
    super.initState();
    if (!done && widget.retry == null) {
      final end = DateTime.now().add(Duration(seconds: seconds));
      timer = Timer.periodic(const Duration(seconds: 1), (tick) {
        final left = end.difference(DateTime.now()).inMilliseconds;
        if (left <= 0 || tick.tick >= widget.minutes * 60) {
          submit();
        } else {
          setState(() => seconds = (left / 1000).ceil());
        }
      });
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    voice?.stop();
    writing.dispose();
    scroll.dispose();
    super.dispose();
  }

  Future<void> play(int id) async {
    setState(() => playing = true);
    try {
      final engine = voice ??= FlutterTts();
      await engine.awaitSpeakCompletion(true);
      if (await engine.setLanguage('en-GB') != 1 &&
          await engine.setLanguage('en-US') != 1) {
        throw StateError('English voice unavailable');
      }
      if (!mounted || done) return;
      if (await engine.speak(paper.items[id].audio) != 1)
        throw StateError('tts');
      plays[id] = (plays[id] ?? 0) + 1;
    } catch (_) {
      if (mounted && !done)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('播放失败，请检查系统英文语音包后重试。')));
    } finally {
      if (mounted) setState(() => playing = false);
    }
  }

  Future<void> submit() async {
    if (done) return;
    timer?.cancel();
    FocusScope.of(context).unfocus();
    voice?.stop();
    setState(() => done = true);
    if (scroll.hasClients) scroll.jumpTo(0);
    if (widget.retry != null) return;
    try {
      if (await widget.save({
        'answers': answers,
        'text': writing.text,
        'spoken': spoken,
      }))
        return;
    } catch (_) {}
    if (mounted)
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('本次记录未保存，请在当前页查看解析。')));
  }

  String get _clock =>
      '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, "0")}';

  @override
  Widget build(BuildContext context) {
    final task = widget.level.writingTasks[widget.index];
    final wrong = paper.missed(answers).where(ids.contains).toList();
    final count = RegExp(
      r"[a-zA-Z]+(?:['-][a-zA-Z]+)*",
    ).allMatches(writing.text).length;
    final retry = widget.retry != null;
    final arcade = context.arcade;
    if (done) {
      return ArcadeQuizScaffold(
        title: '${widget.level.code} · 复盘',
        chip: retry ? '重练' : '短模考',
        body: ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 24),
          children: [
            ArcadeStemCard(
              tags: const <Widget>[ArcadeTag('结算')],
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '客观题答对 ${ids.length - wrong.length} / ${ids.length}',
                    style: TextStyle(
                      color: arcade.snow,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    wrong.isEmpty
                        ? '全部答对。试着解释每个干扰项。'
                        : '建议回练：${wrong.map((i) => paper.items[i].listening ? "听力" : "阅读与语言运用").toSet().join("、")}',
                    style: TextStyle(color: arcade.mist, height: 1.4),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '未答计错。练习成绩不换算官方分数。',
                    style: TextStyle(color: arcade.mist, fontSize: 13),
                  ),
                ],
              ),
            ),
            for (final id in ids) question(id, review: true),
            if (!retry) ..._writingSpeaking(task, count, review: true),
            ArcadeQuizCta(
              label: '返回学习',
              onPressed: () => Navigator.pop(context),
            ),
          ],
        ),
      );
    }

    final bool onWriting = !retry && cursor >= ids.length;
    final int shown = ids.isEmpty ? 0 : cursor.clamp(0, ids.length - 1);
    return ArcadeQuizScaffold(
      title: '${widget.level.code} · ${retry ? "错题重练" : "短模考"}',
      chip: retry ? '重练' : _clock,
      body: Column(
        children: [
          ArcadeQuizMeta(
            left: onWriting
                ? '写作与口语'
                : paper.items[ids[shown]].listening
                    ? '听力'
                    : '阅读与语言运用',
            right: onWriting
                ? '${ids.length} / ${ids.length}'
                : '${shown + 1} / ${ids.length}',
          ),
          ArcadeSegmentedProgress(
            total: retry ? ids.length : ids.length + 1,
            index: onWriting ? ids.length : shown,
          ),
          Expanded(
            child: ListView(
              controller: scroll,
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 16),
              children: [
                if (onWriting)
                  ..._writingSpeaking(task, count, review: false)
                else
                  question(ids[shown], review: false),
              ],
            ),
          ),
          if (cursor > 0)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => setState(() => cursor--),
                child: Text(
                  '上一题',
                  style: TextStyle(
                    color: arcade.snow,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ArcadeQuizCta(
            label: onWriting || (retry && cursor >= ids.length - 1)
                ? '交卷并查看解析'
                : '下一题',
            onPressed: () {
              if (onWriting || (retry && cursor >= ids.length - 1)) {
                submit();
              } else {
                setState(() => cursor++);
              }
            },
          ),
        ],
      ),
    );
  }

  List<Widget> _writingSpeaking(
    CambridgePractice task,
    int count, {
    required bool review,
  }) {
    final arcade = context.arcade;
    return [
      ArcadeStemCard(
        tags: <Widget>[
          ArcadeTag('写作'),
          ArcadeTag(task.title, ghost: true),
        ],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              task.editorPrompt,
              style: TextStyle(color: arcade.snow, height: 1.45, fontSize: 16),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: writing,
              readOnly: review,
              minLines: 5,
              maxLines: null,
              onChanged: (_) => setState(() {}),
              style: TextStyle(color: arcade.snow, fontSize: 16),
              decoration: InputDecoration(
                filled: true,
                fillColor: arcade.tile,
                hintText: '用英语作答',
                hintStyle: TextStyle(color: arcade.mist),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: arcade.edge),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '已写 $count 词 · ${task.brief}',
              style: TextStyle(color: arcade.mist, fontSize: 13),
            ),
            if (review) ...[
              if (count < task.targetWords)
                Text(
                  '距离参考字数还差 ${task.targetWords - count} 词。试着补充一个具体细节。',
                  style: TextStyle(color: arcade.mist),
                ),
              if (widget.level.id == CambridgeLevelId.fce && count > 190)
                Text('超过 190 词，试着删除重复论点。', style: TextStyle(color: arcade.mist)),
              Text(
                '自评：逐条核对题目要求，检查段落衔接、时态与拼写。可回写作专项继续修改。',
                style: TextStyle(color: arcade.mist),
              ),
              Text(
                '参考开头 · ${_examples[widget.level.id]![widget.index]}',
                style: TextStyle(color: arcade.snow),
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: 12),
      ArcadeStemCard(
        tags: const <Widget>[ArcadeTag('口语')],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '口语 · 限时内开口练习',
              style: TextStyle(
                color: arcade.snow,
                fontWeight: FontWeight.w800,
                fontSize: 16,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              widget.level.speakingTasks[widget.index].brief,
              style: TextStyle(color: arcade.mist, height: 1.4),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: spoken,
              onChanged: review ? null : (v) => setState(() => spoken = v!),
              title: Text('已开口作答（不录音）', style: TextStyle(color: arcade.snow)),
              activeColor: arcade.coral,
              checkColor: context.quiz.onCoral,
            ),
            if (review)
              Text(
                '自评：是否说清观点、举例说明并回应同伴？再说一遍，减少长停顿。',
                style: TextStyle(color: arcade.mist),
              ),
          ],
        ),
      ),
    ];
  }

  Widget question(int id, {required bool review}) {
    final q = paper.items[id];
    final used = plays[id] ?? 0;
    final arcade = context.arcade;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ArcadeStemCard(
          tags: <Widget>[
            ArcadeTag(widget.level.code),
            ArcadeTag(q.listening ? '听力' : '阅读与语言运用', ghost: true),
          ],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                q.prompt,
                style: TextStyle(
                  color: arcade.snow,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  height: 1.35,
                ),
              ),
              if (q.listening && !review) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: playing || used >= 2 ? null : () => play(id),
                  icon: Icon(Icons.volume_up, color: arcade.snow),
                  label: Text(
                    '播放 · 剩余 ${2 - used} 次',
                    style: TextStyle(color: arcade.snow),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        for (int i = 0; i < q.options.length; i++)
          ArcadeOption(
            label: String.fromCharCode(65 + i),
            text: q.options[i],
            state: review
                ? (i == q.key
                    ? ArcadeOptionState.correct
                    : answers[id] == i
                        ? ArcadeOptionState.wrong
                        : ArcadeOptionState.idle)
                : (answers[id] == i
                    ? ArcadeOptionState.picked
                    : ArcadeOptionState.idle),
            onTap: review ? null : () => setState(() => answers[id] = i),
          ),
        if (review) ...[
          if (q.listening)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text('原文 · ${q.audio}', style: TextStyle(color: arcade.mist)),
            ),
          ArcadeFeedbackBanner(
            ok: answers[id] == q.key,
            text:
                '${answers[id] == null
                    ? "未答"
                    : answers[id] == q.key
                    ? "正确"
                    : "答错"} · ${q.options[q.key]}\n${q.reason}',
          ),
        ],
      ],
    );
  }
}
