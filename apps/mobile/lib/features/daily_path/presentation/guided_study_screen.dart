import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../data/guided_plan_store.dart';
import '../domain/guided_plan.dart';

/// Modules supply teaching material, grading and navigation. The planner only
/// receives aggregate evidence and never treats opening a route as completion.
class StudyUnit implements LearningActivity {
  const StudyUnit(
    this.id,
    this.topic,
    this.title,
    this.tip,
    this.launch, {
    this.isDue,
  });
  final bool Function(GuidedPlanStore)? isDue;
  @override
  final String id;
  @override
  final String topic;
  final String title;
  final String tip;
  final Future<PartScore?> Function(BuildContext, GuidedPlanStore) launch;
}

class StudyMenu {
  const StudyMenu(
    this.units,
    this.memory, {
    this.note = '',
    this.initialWeak,
    this.extraActivities,
    this.elective,
    this.course = const <StudyUnit>[],
  });
  final List<StudyUnit> units;
  final StudyUnit memory;
  final String note;
  final String? initialWeak;
  final Widget? extraActivities;
  final StudyUnit? elective;
  final List<StudyUnit> course;
  List<StudyUnit> get available => <StudyUnit>[
    ...units,
    if (elective != null) elective!,
    ...course,
  ];
}

class GuidedStudyScreen extends StatefulWidget {
  const GuidedStudyScreen({
    super.key,
    required this.account,
    required this.track,
    required this.label,
    required this.goals,
    required this.menu,
    required this.ask,
    this.goal,
    this.date,
  });
  final String account;
  final String track;
  final String label;
  final List<String> goals;
  final String? goal;
  final String? date;
  final Future<StudyMenu> Function(SharedPreferences) menu;
  final Future<String> Function(String) ask;
  @override
  State<GuidedStudyScreen> createState() => _PlannerState();
}

class _PlannerState extends State<GuidedStudyScreen>
    with WidgetsBindingObserver {
  GuidedStudyScreen get entry => widget;
  late GuidedPlanStore store;
  late GuidedPlan plan;
  late StudyMenu menu;
  bool ready = false;
  bool busy = false;
  bool failed = false;
  String info = '';
  Timer? clock;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    load();
    clock = Timer.periodic(const Duration(seconds: 30), (_) => refreshDay());
  }

  @override
  void dispose() {
    clock?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) refreshDay();
  }

  void refreshDay() {
    if (ready && !busy && plan.roll(DateTime.now())) {
      info = '';
      plan.schedule(menu.units, elective: menu.elective);
      setState(() {});
      unawaited(save());
    }
  }

  Future<void> load() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      store = GuidedPlanStore(
        prefs,
        account: widget.account,
        track: entry.track,
      );
      menu = await entry.menu(prefs);
      if (!mounted) return;
      if (menu.units.isEmpty) throw const FormatException();
      plan = store.read();
      if (plan.goal.isEmpty) {
        plan.goal = entry.goal?.isNotEmpty ?? false
            ? entry.goal!
            : entry.goals.first;
        plan.targetDate = entry.date;
      }
      plan.schedule(menu.units, elective: menu.elective);
      if (plan.results.isEmpty &&
          menu.initialWeak != null &&
          plan.advice.isEmpty) {
        plan.focus = menu.initialWeak;
      }
      await save();
      if (mounted) setState(() => ready = true);
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  Future<void> save() async {
    if (!await store.save(plan) && mounted) {
      setState(() => info = '本机保存失败，请检查存储空间。');
    }
  }

  StudyUnit? find(String? id) =>
      menu.available.where((StudyUnit u) => u.id == id).firstOrNull;
  StudyUnit get lesson => find(plan.focus) ?? menu.units.first;
  StudyUnit? get dueLesson => plan.completed.contains('review')
      ? null
      : menu.course
            .where((StudyUnit s) => s.isDue?.call(store) == true)
            .firstOrNull;
  StudyUnit get review =>
      dueLesson ??
      find(plan.review) ??
      plan
          .candidates(menu.units)
          .where((StudyUnit u) => u.id != lesson.id)
          .firstOrNull ??
      menu.units.last;
  CoachingMode get mode {
    final PartScore? score = plan.results[review.id];
    if (score != null) return score.mode;
    if (plan.results.values.any(
      (PartScore s) => s.mode == CoachingMode.extend,
    )) {
      return CoachingMode.extend;
    }

    return CoachingMode.diagnose;
  }

  Future<void> configure() async {
    int minutes = plan.minutes;
    String? date = plan.targetDate;
    String goal = plan.goal;
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => StatefulBuilder(
        builder: (BuildContext ctx, StateSetter update) => AlertDialog(
          title: const Text('调整学习计划'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text('学习目标'),
                Wrap(
                  spacing: 8,
                  children: <Widget>[
                    for (final String g in <String>{...entry.goals, goal})
                      ChoiceChip(
                        label: Text(g),
                        selected: g == goal,
                        onSelected: (_) => update(() => goal = g),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                const Text('每天可用时间'),
                Wrap(
                  spacing: 6,
                  children: <Widget>[
                    for (final int m in <int>[10, 20, 30])
                      ChoiceChip(
                        label: Text('$m 分'),
                        selected: m == minutes,
                        onSelected: (_) => update(() => minutes = m),
                      ),
                  ],
                ),
                TextButton.icon(
                  icon: const Icon(Icons.event_outlined),
                  label: Text(date ?? '选择目标日期（可选）'),
                  onPressed: () async {
                    final DateTime now = DateUtils.dateOnly(DateTime.now());
                    final DateTime? picked = await showDatePicker(
                      context: ctx,
                      firstDate: now,
                      lastDate: DateTime(now.year + 6),
                      initialDate: now,
                    );
                    if (picked != null && ctx.mounted) {
                      update(() => date = planDay(picked));
                    }
                  },
                ),
                if (date != null)
                  TextButton(
                    onPressed: () => update(() => date = null),
                    child: const Text('暂不设日期'),
                  ),
                const Text('仅调整本学习计划，已完成任务保留。'),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || ok != true) return;
    setState(() {
      plan.minutes = minutes;
      plan.targetDate = date;
      plan.goal = goal;
      plan.advice = '';

      info = '';
      if (plan.words.length >= plan.wordGoal) plan.completed.add('words');
    });
    await save();
  }

  Future<void> optimize() async {
    refreshDay();
    final List<StudyUnit> options = plan.candidates(menu.units);
    if (plan.completed.contains('learn') || options.isEmpty) return;
    final List<StudyUnit> pool = <StudyUnit>[
      lesson,
      ...options
          .where(
            (StudyUnit u) =>
                u.id != lesson.id && !plan.results.containsKey(u.id),
          )
          .take(5),
    ];
    final StudyUnit? weak = dueLesson ?? find(plan.review);
    final PartScore? score = plan.results[weak?.id];
    final String today = plan.day;
    setState(() {
      busy = true;
      info = '';
    });
    try {
      final String response = await widget
          .ask(
            <String>[
              '为${entry.label}制定今日练习，目标${plan.goal}，共${plan.minutes}分钟，距目标日${plan.daysLeft(DateTime.now()) ?? "未定"}天。',
              if (weak != null && score != null)
                '补弱：${weak.title}，上次${score.right}/${score.tried}。',
              '阶段：${plan.phase(DateTime.now())}，已完成${plan.doneCount}项，先补弱再给新材料。',
              '从以下候选中选择一个编号。给出具体做法、复习和时间安排，不承诺分数。',
              for (final (int i, StudyUnit u) in pool.indexed)
                '${i + 1}. ${u.title}',
              '仅返回 JSON 对象 {"choice":1,"advice":"100字以内的中文建议"}',
            ].join('\n'),
          )
          .timeout(const Duration(seconds: 25));
      if (!mounted || planDay(DateTime.now()) != today) return;
      final ({String advice, int choice})? parsed = parseTutorPlan(
        response,
        pool.length,
      );
      if (parsed == null) throw const FormatException();
      plan.focus = pool[parsed.choice].id;

      plan.advice = parsed.advice;
      await save();
    } catch (_) {
      info = 'AI 暂不可用，请确认已登录和网络正常。已保留原计划。';
    } finally {
      if (mounted) {
        setState(() => busy = false);
        refreshDay();
      }
    }
  }

  Future<void> run(String task, StudyUnit unit) async {
    if (busy || plan.completed.contains(task)) return;
    if (plan.day != planDay(DateTime.now())) {
      refreshDay();
      return;
    }
    final bool guide =
        task == 'review' && dueLesson == null && mode != CoachingMode.extend ||
        task == 'learn';
    if (guide && unit.tip.isNotEmpty) {
      final bool? ok = await showDialog<bool>(
        context: context,
        builder: (BuildContext ctx) => AlertDialog(
          title: Text(task == 'review' ? mode.title : '先学一个方法'),
          content: SingleChildScrollView(
            child: Text(
              '${unit.title}\n\n${unit.tip}',
              style: const TextStyle(height: 1.6),
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('稍后'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('开始练习'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    setState(() {
      busy = true;
      info = '';
    });
    final PartScore? before = plan.results[unit.id];
    final String started = plan.day;
    try {
      final PartScore? result = await unit.launch(context, store);
      if (!mounted) return;
      plan = store.read();
      if (plan.day != started) {
        if (result != null) plan.record(unit.id, result);
        info = '已跨日，保留练习结果并重新安排今天的任务。';
      } else if (result != null && result.tried > 0) {
        plan.finishTask(task, unit.id, result);

        info =
            '${unit.title} · 答对 ${result.right}/${result.tried}。'
            '${before != null ? "上次 ${before.right}/${before.tried}。" : ""}'
            '${result.tried < result.total
                ? "完成整组后计入今日任务。"
                : result.mode == CoachingMode.extend
                ? "下次换题检验。"
                : "回看解析，找出漏掉的条件。"}';
      }
      plan.schedule(menu.units, elective: menu.elective);
      await save();
    } catch (_) {
      info = '练习暂不可用，请稍后重试。';
    } finally {
      if (mounted) {
        setState(() => busy = false);
        refreshDay();
      }
    }
  }

  Widget row(
    String key,
    String title,
    StudyUnit unit,
    IconData icon,
    int minutes,
  ) {
    final bool done = plan.completed.contains(key);
    final PartScore? score = plan.taskResults[key] ?? plan.results[unit.id];
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        leading: Icon(
          done ? Icons.check_circle : icon,
          color: const Color(0xff16806f),
        ),
        title: Text(
          '$title · $minutes 分钟',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Text(
          <String>[
            unit.title,
            if (key == 'words' && unit.id == 'spelling')
              '已拼写 ${plan.words.length} / ${plan.wordGoal} 词',
            if (score != null)
              '${done ? "本次" : "最近"}答对 ${score.right}/${score.tried}${score.tried < score.total ? " · 另有 ${score.total - score.tried} 题未答" : ""}',
            if (!done && key == 'learn' && score != null) '已练材料 · 再巩固',
          ].join('\n'),
        ),
        trailing: done ? const Text('完成') : const Icon(Icons.chevron_right),
        onTap: busy || done ? null : () => run(key, unit),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('${entry.label} · AI 备考规划师')),
      body: failed
          ? Center(
              child: TextButton(
                onPressed: () {
                  setState(() => failed = false);
                  load();
                },
                child: const Text('加载失败，点此重试'),
              ),
            )
          : !ready
          ? const Center(child: CircularProgressIndicator())
          : content(),
    );
  }

  Widget content() {
    final int? days = plan.daysLeft(DateTime.now());
    final int m = plan.minutes;
    final int count = plan.doneCount;
    final StudyUnit? weak = dueLesson ?? find(plan.review);
    final String hint = dueLesson != null
        ? '今天复习 ${dueLesson!.title}，用两道新题检验。'
        : plan.completed.contains('review')
        ? '复习已完成，看看本次反馈。'
        : weak == null
        ? '先做短测，再按实际答题情况安排巩固。'
        : '先复习${weak.title}，再换题检验。';
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: const Color(0xff123f43),
              borderRadius: BorderRadius.circular(22),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '${plan.goal}  ·  每天 $m 分钟',
                  style: const TextStyle(color: Colors.white70),
                ),
                const SizedBox(height: 8),
                Text(
                  count == 3 ? '今日任务已完成' : '今天还剩 ${3 - count} 项',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 14),
                LinearProgressIndicator(
                  value: count / 3,
                  minHeight: 7,
                  borderRadius: BorderRadius.circular(6),
                  color: const Color(0xff8ce4c2),
                  backgroundColor: Colors.white24,
                ),
                const SizedBox(height: 10),
                Text(
                  days == null
                      ? '未设置目标日期'
                      : days < 0
                      ? '目标日期已过，请调整计划'
                      : days == 0
                      ? '今天是目标日'
                      : '距目标日 $days 天 · ${plan.targetDate}',
                  style: const TextStyle(color: Colors.white),
                ),
              ],
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: busy ? null : configure,
              icon: const Icon(Icons.tune),
              label: const Text('调整目标与时间'),
            ),
          ),
          Text(
            plan.advice.isEmpty
                ? '${plan.phase(DateTime.now())} · 本地规划'
                : '今日建议 · AI 规划',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Text(
            count == 3
                ? '今天的练习已记录。明天会根据答题表现重新安排。'
                : plan.advice.isEmpty
                ? hint
                : plan.advice,
          ),
          if (!plan.completed.contains('learn'))
            OutlinedButton.icon(
              onPressed: busy ? null : optimize,
              icon: const Icon(Icons.auto_awesome),
              label: const Text('让 AI 调整今日重点'),
            ),
          if (busy) const LinearProgressIndicator(),
          if (info.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(info),
            ),
          if (menu.course.isNotEmpty)
            FilledButton.icon(
              onPressed: busy ? null : () => run('course', menu.course.first),
              icon: const Icon(Icons.ondemand_video),
              label: Text('Complete 第 1 单元 · 原课与复习 · ${menu.course.length} 讲'),
            ),
          if (menu.extraActivities case final Widget activities?) activities,
          if (menu.note.isNotEmpty) Text(menu.note),
          const SizedBox(height: 8),
          row(
            'review',
            dueLesson != null
                ? '原课到期复习'
                : mode == CoachingMode.reteach
                ? '开小灶 · 重讲再练'
                : '开小灶 · ${mode.title}',
            review,
            Icons.local_fire_department_outlined,
            m * 3 ~/ 10,
          ),
          if (menu.elective case final StudyUnit unit?)
            if (!plan.completed.contains('learn') &&
                review.id != unit.id &&
                lesson.id != unit.id)
              OutlinedButton.icon(
                onPressed: busy ? null : () => run('learn', unit),
                icon: const Icon(Icons.ondemand_video),
                label: Text('用网盘原课替代主题练习 · ${unit.title}'),
              ),
          row('learn', '主题练习', lesson, Icons.auto_stories_outlined, m ~/ 2),
          row('words', '记忆巩固', menu.memory, Icons.style_outlined, m ~/ 5),
          const SizedBox(height: 12),
          const Text(
            '用时为建议值。按实际作答调整，不换算官方分数。计划保存在本机，点击 AI 调整时仅发送目标、题型与汇总表现。',
            style: TextStyle(fontSize: 12),
          ),
        ],
      ),
    );
  }
}
