import 'package:flutter/material.dart';

import '../../daily_path/data/guided_plan_store.dart';
import '../../daily_path/domain/guided_plan.dart';
import '../domain/cambridge_catalog.dart';
import '../domain/cambridge_mock.dart';
import '../domain/cambridge_unit.dart';
import '../domain/unit_progress.dart';
import 'cambridge_short_lesson.dart';

typedef OpenOriginal =
    Future<PartScore?> Function(
      BuildContext,
      CourseStep,
      ValueChanged<List<int>>,
    );

class CambridgeUnitScreen extends StatefulWidget {
  const CambridgeUnitScreen({
    required this.level,
    required this.store,
    required this.openVideo,
    super.key,
  });
  final CambridgeLevelId level;
  final GuidedPlanStore store;
  final OpenOriginal openVideo;
  @override
  State<CambridgeUnitScreen> createState() => _UnitState();
}

class _UnitState extends State<CambridgeUnitScreen> {
  late final List<CourseStep> steps = firstUnit(widget.level);
  GuidedPlanStore get store => widget.store;
  String key(CourseStep s) => UnitProgress.key(store.key, s.id);
  String get examKey => '${store.key}.unit1.exam';
  late final List<UnitProgress> records = steps
      .map((CourseStep s) => UnitProgress.read(store.prefs.getString(key(s))))
      .toList();
  DateTime get today => DateTime.now();
  bool busy = false;
  int selected = 0;
  final ScrollController scroll = ScrollController();
  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  int get completed => records.where((UnitProgress r) => r.complete).length;
  @override
  void initState() {
    super.initState();
    final int due = records.indexWhere((UnitProgress r) => r.isDue(today));
    final int next = records.indexWhere((UnitProgress r) => !r.complete);
    selected = due >= 0
        ? due
        : next >= 0
        ? next
        : 0;
  }

  Future<void> guard(Future<void> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action();
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('本次操作未能完成，请检查连接和本机存储。')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save(
    CourseStep s,
    UnitProgress r, {
    String? task,
    PartScore? score,
  }) async {
    if (!await store.prefs.setString(key(s), r.encode()))
      throw StateError('progress');
    if (task != null && score != null) {
      final GuidedPlan p = store.read();
      if (!p.completed.contains(task)) {
        p.finishTask(task, s.id, score);
      } else {
        p.record(s.id, score);
      }
      if (!await store.save(p)) throw StateError('plan');
    }
  }

  Future<PartScore?> quiz(
    String title,
    List<MockItem> questions, {
    ValueChanged<List<int>>? errors,
  }) => Navigator.push<PartScore>(
    context,
    MaterialPageRoute<PartScore>(
      builder: (_) =>
          CambridgeShortLesson(MockPaper(title, questions), onMissed: errors),
    ),
  );

  Future<void> video(CourseStep s, UnitProgress r) async {
    List<int> errors = <int>[];
    final PartScore? score = await widget.openVideo(
      context,
      s,
      (List<int> v) => errors = v,
    );
    if (score == null || !mounted) return;
    if (r.first == null) {
      r.submit(score, errors, today);
      await save(s, r, task: 'learn', score: score);
    } else {
      notice('这次答对 ${score.right}/3，保留首练成绩。');
    }
  }

  void notice(String text) {
    if (mounted)
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> coach(CourseStep s, UnitProgress r) async {
    final PartScore? score = await quiz('开小灶', <MockItem>[s.repair]);
    if (score == null || !mounted) return;
    r.corrected = score.right == 1;
    await save(s, r);
    notice(r.corrected ? '已完成补弱，下一步试着自己表达。' : '再看一次上方的方法，然后重试。');
  }

  Future<void> review(CourseStep s, UnitProgress r) async {
    final bool due = r.isDue(today);
    final PartScore? score = await quiz('换题复习', s.review);
    if (score == null || !mounted) return;
    if (!due || !r.review(score, today)) {
      notice('提前练习答对 ${score.right}/2，保留原复习计划。');
      return;
    }
    await save(s, r, task: 'review', score: score);
    notice(score.right == 2 ? '复习通过。' : '回看解析并补弱，明天再复习。');
  }

  Future<void> output(CourseStep s, UnitProgress r) async {
    final ValueNotifier<String> input = ValueNotifier<String>(r.output);
    final int minWords = s.id == 'complete.ket.03'
        ? 25
        : s.id == 'complete.pet.06'
        ? 80
        : 5;
    final String? text = await showDialog<String>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('独立表达'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(s.prompt),
              TextFormField(
                initialValue: r.output,
                onChanged: (String v) => input.value = v,
                minLines: 4,
                maxLines: 8,
                maxLength: 1600,
                decoration: const InputDecoration(hintText: '在这里写下你的英文回答…'),
              ),
              const Text('仅保存在本机。提交后对照示例自评。'),
            ],
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          ValueListenableBuilder<String>(
            valueListenable: input,
            builder: (BuildContext c, String v, Widget? child) {
              final int n = RegExp(
                r"[A-Za-z]+(?:['-][A-Za-z]+)*",
              ).allMatches(v).length;
              return FilledButton(
                onPressed: n < minWords
                    ? null
                    : () => Navigator.pop(ctx, v.trim()),
                child: Text(n < minWords ? '还差 ${minWords - n} 词' : '保存回答'),
              );
            },
          ),
        ],
      ),
    );
    input.dispose();
    if (text == null || !mounted) return;
    r.output = text;
    await save(s, r);
  }

  Future<void> finish() async {
    List<int> errors = <int>[];
    final PartScore? score = await quiz(
      '单元检测',
      steps.map((CourseStep s) => s.exam).toList(),
      errors: (List<int> v) => errors = v,
    );
    if (score == null || !mounted) return;
    if (!await store.prefs.setStringList(examKey, <String>[
      for (final int i in errors) steps[i].id,
    ]))
      throw StateError('exam');
    for (final int i in errors) {
      final UnitProgress r = records[i];
      r.due = UnitProgress.tomorrow(today);
      await save(steps[i], r);
    }
  }

  @override
  Widget build(BuildContext context) {
    final CourseStep s = steps[selected];
    final UnitProgress r = records[selected];
    final List<String>? missed = store.prefs.getStringList(examKey);
    final int due = records.where((UnitProgress x) => x.isDue(today)).length;
    final TextTheme text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.level.name.toUpperCase()} · Complete 第 1 单元'),
      ),
      body: SafeArea(
        child: ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 40),
          children: <Widget>[
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: const Color(0xff104c4a),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    steps.length == 3 ? '家人与日常生活' : '日常安排与朋友交流',
                    style: text.titleLarge?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 12),
                  LinearProgressIndicator(
                    value: completed / steps.length,
                    color: const Color(0xffabdbaa),
                    backgroundColor: Colors.white24,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '已完成 $completed / ${steps.length} 讲　·　今天待复习 $due 讲',
                    style: const TextStyle(color: Colors.white),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              children: <Widget>[
                for (final (int i, UnitProgress item) in records.indexed)
                  ChoiceChip(
                    selected: selected == i,
                    onSelected: busy
                        ? null
                        : (_) => setState(() => selected = i),
                    showCheckmark: false,
                    label: Text(
                      '${i + 1} ${item.isDue(today)
                          ? "复习"
                          : item.needsCoach
                          ? "补弱"
                          : item.complete
                          ? "✓"
                          : "讲"}',
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text('${selected + 1}. ${s.title}', style: text.titleLarge),
            const SizedBox(height: 6),
            Text(s.goal),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: busy ? null : () => guard(() => video(s, r)),
              icon: const Icon(Icons.play_circle_outline),
              label: Text(
                '${r.first == null ? "学习原课" : "回看原课"} · ${s.seconds ~/ 60} 分钟',
              ),
            ),
            if (r.first == null) const Text('可分段学习。完成三道随堂题后查看反馈和表达任务。'),
            if (r.first != null) ...<Widget>[
              const Divider(height: 28),
              Text(
                '首次练习 ${r.first}/3　${r.corrected
                    ? "已补弱"
                    : r.needsCoach
                    ? "建议开小灶"
                    : "换题检验"}',
                style: text.titleMedium,
              ),
              for (final int i in r.missed)
                Text('第 ${i + 1} 题 · ${s.video.quiz.items[i].reason}'),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text('开小灶', style: text.titleMedium),
                      Text(s.tip),
                      OutlinedButton(
                        onPressed: busy ? null : () => guard(() => coach(s, r)),
                        child: const Text('练一道变式题'),
                      ),
                    ],
                  ),
                ),
              ),
              if (r.lastReview != null) Text('最近复习 ${r.lastReview}/2'),
              if (r.due != null)
                OutlinedButton.icon(
                  onPressed: busy ? null : () => guard(() => review(s, r)),
                  icon: const Icon(Icons.history),
                  label: Text(
                    r.isDue(today) ? '今日复习 · 2 题' : '提前练习 · ${r.due} 到期',
                  ),
                ),
              const SizedBox(height: 8),
              Text(s.prompt),
              TextButton(
                onPressed: busy ? null : () => guard(() => output(s, r)),
                child: Text(r.output.isEmpty ? '开始表达' : '修改回答'),
              ),
              if (r.output.isNotEmpty) ...<Widget>[
                Text('我的回答\n${r.output}'),
                const SizedBox(height: 6),
                Text('表达示例（节选）\n${s.example}'),
                const Text('自查是否回应了每一项要求，并检查动词、大小写和标点。'),
              ],
              if (r.complete && selected + 1 < steps.length)
                FilledButton(
                  onPressed: busy
                      ? null
                      : () {
                          setState(() => selected++);
                          scroll.jumpTo(0);
                        },
                  child: const Text('下一讲'),
                ),
            ],
            const Divider(height: 32),
            Text('单元检测', style: text.titleMedium),
            if (completed < steps.length) const Text('每讲完成原课随堂题、必要补弱和独立表达后开启。'),
            if (missed != null)
              Text(
                '最近答对 ${steps.length - missed.length}/${steps.length}。 ${missed.isEmpty ? "全部答对。" : "明日复习 · " + steps.where((CourseStep x) => missed.contains(x.id)).map((CourseStep x) => x.title).join("、")}',
              ),
            OutlinedButton(
              onPressed: busy || completed < steps.length
                  ? null
                  : () => guard(finish),
              child: Text('开始检测 · ${steps.length} 题'),
            ),
          ],
        ),
      ),
    );
  }
}
