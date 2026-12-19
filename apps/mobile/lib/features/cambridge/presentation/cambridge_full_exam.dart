part of 'cambridge_papers_screen.dart';

extension _MockActions on _PapersState {
  String mockKey(ExamSet exam, String account) =>
      'cambridge.full.v1.${Uri.encodeComponent(account)}.${exam.papers.first.id}';
  MockRun? saved(ExamSet exam, String account) =>
      MockRun.read(exam, prefs.getString(mockKey(exam, account)));
  Future<void> launch(ExamSet exam, {bool restart = false}) async {
    final account = ref.read(studyAccountProvider);
    final key = mockKey(exam, account);
    final previous = saved(exam, account);
    if (previous == null || restart) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(exam.name),
          content: Text(
            '${exam.papers.map((p) => "${p.title} · ${p.minutes} 分钟").join("\n")}\n\n交卷或到时自动进入下一卷，退出仍计时。听力按配套音轨顺序播放一轮，不可拖动。全部交卷后查看答案。请先确认网络、耳机及麦克风可用。${restart ? "\n重考会替换本套答卷和批注。" : ""}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('开始计时'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted || account != ref.read(studyAccountProvider))
        return;
    }
    final run = previous == null || restart
        ? MockRun(exam, DateTime.now().millisecondsSinceEpoch)
        : previous;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => CambridgeFullExam(
          run,
          base,
          prefs,
          key,
          _planStore(prefs, widget.level, account),
        ),
      ),
    );
    refreshMocks();
  }

  Widget mockButton(ExamSet exam) {
    final run = saved(exam, ref.read(studyAccountProvider));
    return ListTile(
      leading: const Icon(Icons.timer_outlined),
      title: Text(
        run == null
            ? '整套模考'
            : run.done
            ? '模考报告 · 错题本'
            : '继续模考',
      ),
      subtitle: Text(
        run?.done == true
            ? '客观题 ${run!.right} / ${run.total}'
            : '${exam.papers.length} 卷 · 共 ${exam.papers.fold<int>(0, (s, p) => s + p.minutes)} 分钟 · 连续计时',
      ),
      trailing: run?.done == true
          ? IconButton(
              tooltip: '整套重考',
              onPressed: () => launch(exam, restart: true),
              icon: const Icon(Icons.restart_alt),
            )
          : const Icon(Icons.chevron_right),
      onTap: () => launch(exam),
    );
  }

  Widget trainingCard(String account) {
    final now = DateTime.now();
    final runs =
        sets.map((s) => saved(s, account)).whereType<MockRun>().toList()
          ..sort((a, b) => b.started.compareTo(a.started));
    final recent = runs.where((r) => r.done).take(3).toList();
    final active = runs.where((r) => !r.done).firstOrNull;
    final next =
        active?.exam ??
        sets.firstWhere(
          (e) => !runs.any((r) => r.exam == e),
          orElse: () => runs.last.exam,
        );
    final plan = _planStore(prefs, widget.level, account).read();
    final left = plan.daysLeft(now);
    final weekly = now.weekday == DateTime.sunday;
    final monthly = now.day == 1;
    final mistakes = <(PracticePaper, int, double)>[];
    for (final run in recent) {
      final wrong = run.errors;
      for (final (i, p) in run.exam.papers.indexed) {
        for (final (j, s) in p.sections.indexed) {
          final last = plan.results['${p.id}:$j'];
          if (s.objective && last != null && last.right == s.keys.length)
            continue;
          final mark = run.marks['${p.id}:${s.start}'];
          if (!s.objective &&
              mark != null &&
              mark.total < mark.bands.length * 4) {
            mistakes.add((p, j, 1 - mark.total / (mark.bands.length * 5)));
          }
          final rate =
              wrong.where((e) => e.$1 == i && e.$2 == j).length / s.keys.length;
          if (rate > 0) mistakes.add((p, j, rate));
        }
      }
    }
    mistakes.sort((a, b) => b.$3.compareTo(a.$3));
    final weak = mistakes.firstOrNull;
    final focus = weak == null ? next.papers.first : weak.$1;
    final part = weak?.$2 ?? 0;
    final paperIndex = int.parse(focus.id.split('.').last);
    final drill = weekly && recent.length > 1
        ? recent
              .firstWhere((r) => !r.exam.papers.contains(focus))
              .exam
              .papers[paperIndex]
        : focus;
    return Card(
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '整套模考 · ${plan.phase(now)}',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (left != null && left >= 0)
              Text('距考试 $left 天 · 今日计划 ${plan.minutes} 分钟'),
            if (recent.isEmpty)
              const Text('先做一套摸底，按错题安排专项复习。')
            else ...[
              Text(
                '最近 ${recent.length} 套中，${recent.where((r) => r.skills.every((s) => s.meets)).length} 套客观分项均达参考线',
              ),
              Text(
                recent.map((r) => '${r.right}/${r.total}').join('  ·  ') +
                    '  （从新到旧，每套取最近一次）',
              ),
              if (weak != null)
                Text('优先补弱 · ${focus.title} · ${focus.sections[part].title}'),
            ],
            const Text('每周日专项测验 · 每月 1 日整套模考'),
            Wrap(
              spacing: 8,
              children: [
                FilledButton(
                  onPressed: () => launch(
                    next,
                    restart: active == null && runs.length == sets.length,
                  ),
                  child: Text(
                    active != null
                        ? '继续模考'
                        : monthly
                        ? '本月模考'
                        : recent.isEmpty
                        ? '开始摸底'
                        : '下一套模考',
                  ),
                ),
                if (weak != null || (weekly && active == null))
                  OutlinedButton(
                    onPressed: () => open(drill, drill: part),
                    child: Text(weekly ? '本周专项测验' : '重练薄弱题型'),
                  ),
                if (recent.isNotEmpty)
                  TextButton(
                    onPressed: () => launch(recent.first.exam),
                    child: const Text('最近报告'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class CambridgeFullExam extends StatefulWidget {
  const CambridgeFullExam(
    this.run,
    this.base,
    this.prefs,
    this.storage,
    this.store, {
    super.key,
  });
  final MockRun run;
  final String base, storage;
  final SharedPreferences prefs;
  final GuidedPlanStore store;
  @override
  State<CambridgeFullExam> createState() => _FullExamState();
}

class _FullExamState extends State<CambridgeFullExam> {
  MockRun get run => widget.run;
  bool failed = false;
  @override
  void initState() {
    super.initState();
    final before = run.current;
    run.expire(DateTime.now().millisecondsSinceEpoch);
    if (before != run.current) record(before);
    save();
  }

  Future<void> save() async {
    try {
      if (await widget.prefs.setString(widget.storage, run.encode())) return;
    } catch (_) {}
    if (mounted) setState(() => failed = true);
  }

  Future<void> record(int from) async {
    final plan = widget.store.read();
    for (var n = from; n < run.current; n++) {
      final p = run.exam.papers[n];
      for (final (j, s) in p.sections.indexed) {
        plan.record('${p.id}:$j', evaluatePart(s, run.rows[n]));
      }
    }
    if (!await widget.store.save(plan) && mounted)
      setState(() => failed = true);
  }

  void advance(int index) {
    if (!mounted || index != run.current) return;
    final route = ModalRoute.of(context)!;
    if (!route.isActive) return;
    if (!route.isCurrent) Navigator.of(context).popUntil((r) => r == route);
    final now = DateTime.now().millisecondsSinceEpoch;
    setState(() {
      if (now >= run.deadline) {
        run.expire(now);
      } else {
        run.advance(now);
      }
    });
    save();
    record(index);
  }

  Future<void> review(int i, {int section = 0, bool drill = false}) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => _Attempt(
          paper: run.exam.papers[i],
          base: widget.base,
          prefs: widget.prefs,
          store: widget.store,
          previous: drill ? null : PaperResult(run.rows[i], run.deadline, true),
          drill: drill ? section : null,
          initialPart: section,
          reviewRun: drill ? null : run,
          onSave: save,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final i = run.current;
    if (!run.done)
      return _Attempt(
        key: ValueKey(i),
        paper: run.paper,
        base: widget.base,
        prefs: widget.prefs,
        store: widget.store,
        previous: PaperResult(run.rows[i], run.deadline, false),
        live: run,
        onAdvance: () => advance(i),
        onSave: save,
        saveFailed: failed,
      );
    final errors = run.errors;
    return Scaffold(
      appBar: AppBar(title: const Text('模考成绩单')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (failed)
            TextButton(
              onPressed: () {
                setState(() => failed = false);
                save();
              },
              child: const Text('本机保存失败 · 重试答卷保存'),
            ),
          Text(run.exam.name, style: Theme.of(context).textTheme.titleLarge),
          Text(
            '客观题 ${run.total - errors.length} / ${run.total}',
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          Text(
            '未答 ${run.rows.expand((r) => r).where((a) => a.trim().isEmpty).length} 题（含主观题）',
          ),
          for (final s in run.skills)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                s.meets ? Icons.check_circle_outline : Icons.flag_outlined,
              ),
              title: Text('${s.skill} · 参考区间 ${s.range}'),
              subtitle: Text('原始分 ${s.raw} · 参考线 ${s.anchors[1]} 分'),
            ),
          const Text('参考剑桥练习卷换算表。旧卷可能有差异，改写题按整题计分。AI 训练分单列，不预测正式考试结果。'),
          const Divider(),
          Text('分卷复盘与智能批改', style: Theme.of(context).textTheme.titleMedium),
          for (final (n, p) in run.exam.papers.indexed) ...[
            ListTile(
              title: Text(p.title),
              subtitle: Text(
                p.objectiveCount == 0
                    ? '查看作答'
                    : '答对 ${p.objectiveCount - p.errors(run.rows[n]).length}/${p.objectiveCount}',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => review(n),
            ),
            for (final (j, s) in p.sections.indexed)
              if (!s.objective)
                ListTile(
                  title: Text(s.title),
                  subtitle: Text(
                    run.rows[n][s.start].trim().isEmpty
                        ? '未作答'
                        : run.marks['${p.id}:${s.start}'] == null
                        ? '查看回答并申请 AI 批改'
                        : '训练分 ${run.marks["${p.id}:${s.start}"]!.total} / ${run.marks["${p.id}:${s.start}"]!.bands.length * 5}',
                  ),
                  onTap: () => review(n, section: j),
                ),
          ],
          const Divider(),
          Text(
            '错题本 · ${errors.length} 题（含漏答）',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          for (final (n, p) in run.exam.papers.indexed)
            for (final (j, s) in p.sections.indexed)
              if (errors.any((e) => e.$1 == n && e.$2 == j))
                Card(
                  child: ExpansionTile(
                    title: Text('${p.title} · ${s.title}'),
                    subtitle: Text(s.tip),
                    children: [
                      for (final e in errors.where(
                        (e) => e.$1 == n && e.$2 == j,
                      ))
                        ListTile(
                          title: Text(
                            '第 ${e.$3 + 1} 题 · ${run.rows[n][e.$3].trim().isEmpty ? "未答" : run.rows[n][e.$3]}',
                          ),
                          subtitle: Text('参考答案 ${s.keys[e.$3 - s.start]}'),
                          onTap: () => review(n, section: j),
                        ),
                      TextButton(
                        onPressed: () => review(n, section: j, drill: true),
                        child: const Text('重练本组'),
                      ),
                    ],
                  ),
                ),
        ],
      ),
    );
  }
}
