import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  @override
  Widget build(BuildContext context) {
    final task = widget.level.writingTasks[widget.index];
    final wrong = paper.missed(answers).where(ids.contains).toList();
    final count = RegExp(
      r"[a-zA-Z]+(?:['-][a-zA-Z]+)*",
    ).allMatches(writing.text).length;
    final retry = widget.retry != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          '${widget.level.code} · ${done
              ? "复盘"
              : retry
              ? "错题重练"
              : "短模考"}',
        ),
        actions: [
          if (!done && !retry)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, "0")}',
              ),
            ),
        ],
      ),
      body: ListView(
        controller: scroll,
        padding: const EdgeInsets.all(16),
        children: [
          if (done) ...[
            Text(
              '客观题答对 ${ids.length - wrong.length} / ${ids.length}',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            Text(
              wrong.isEmpty
                  ? '全部答对。试着解释每个干扰项。'
                  : '建议回练：${wrong.map((i) => paper.items[i].listening ? "听力" : "阅读与语言运用").toSet().join("、")}',
            ),
            const Text('未答计错。练习成绩不换算官方分数。'),
          ] else
            Text(
              retry
                  ? '本次重练不计时，保留原卷记录。'
                  : '到时自动交卷，提前退出不保存。每段系统语音可听两遍。交卷后替换本卷上次记录。',
            ),
          for (final id in ids) question(id),
          if (!retry) ...[
            Text(
              '写作 · ${task.title}',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            Text(task.editorPrompt),
            TextField(
              controller: writing,
              readOnly: done,
              minLines: 5,
              maxLines: null,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                hintText: '用英语作答',
              ),
            ),
            Text('已写 $count 词 · ${task.brief}'),
            if (done) ...[
              if (count < task.targetWords)
                Text('距离参考字数还差 ${task.targetWords - count} 词。试着补充一个具体细节。'),
              if (widget.level.id == CambridgeLevelId.fce && count > 190)
                const Text('超过 190 词，试着删除重复论点。'),
              const Text('自评：逐条核对题目要求，检查段落衔接、时态与拼写。可回写作专项继续修改。'),
              Text('参考开头 · ${_examples[widget.level.id]![widget.index]}'),
            ],
            const SizedBox(height: 20),
            Text('口语 · 限时内开口练习', style: Theme.of(context).textTheme.titleLarge),
            Text(widget.level.speakingTasks[widget.index].brief),
            CheckboxListTile(
              value: spoken,
              onChanged: done ? null : (v) => setState(() => spoken = v!),
              title: const Text('已开口作答（不录音）'),
            ),
            if (done) const Text('自评：是否说清观点、举例说明并回应同伴？再说一遍，减少长停顿。'),
          ],
          const SizedBox(height: 18),
          FilledButton(
            onPressed: done ? () => Navigator.pop(context) : submit,
            child: Text(done ? '返回学习' : '交卷并查看解析'),
          ),
          const SizedBox(height: 40),
        ],
      ),
    );
  }

  Widget question(int id) {
    final q = paper.items[id];
    final used = plays[id] ?? 0;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${id + 1} · ${q.listening ? "听力" : "阅读与语言运用"}',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            Text(q.prompt, style: Theme.of(context).textTheme.titleMedium),
            if (q.listening && !done)
              OutlinedButton.icon(
                onPressed: playing || used >= 2 ? null : () => play(id),
                icon: const Icon(Icons.volume_up),
                label: Text('播放 · 剩余 ${2 - used} 次'),
              ),
            for (int i = 0; i < q.options.length; i++)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  done && i == q.key
                      ? Icons.check_circle
                      : answers[id] == i
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                ),
                title: Text(q.options[i]),
                selected: answers[id] == i,
                onTap: done ? null : () => setState(() => answers[id] = i),
              ),
            if (done) ...[
              if (q.listening) Text('原文 · ${q.audio}'),
              Text(
                '${answers[id] == null
                    ? "未答"
                    : answers[id] == q.key
                    ? "正确"
                    : "答错"} · ${q.options[q.key]}\n${q.reason}',
                style: TextStyle(color: Theme.of(context).colorScheme.primary),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
