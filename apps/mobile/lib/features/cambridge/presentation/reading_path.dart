import 'dart:async';
import 'package:flutter/material.dart';
import '../domain/cambridge_catalog.dart';
import '../domain/listening_content.dart';
import '../domain/reading_content.dart';
import '../domain/reading_store.dart';
import '../domain/skill_path.dart';
import 'cambridge_audio.dart';
part 'listening_month.dart';
part 'skill_path_screen.dart';

typedef AskReadingTutor = Future<String> Function(String prompt);
const Color _ink = Color(0xff115e58);

Widget _title(String s) => Padding(
  padding: const EdgeInsets.only(top: 10, bottom: 6),
  child: Text(
    s,
    style: const TextStyle(
      fontSize: 18,
      fontWeight: FontWeight.bold,
      height: 1.45,
    ),
  ),
);
Widget _box(List<Widget> children, {bool accent = false}) => Container(
  margin: const EdgeInsets.symmetric(vertical: 7),
  padding: const EdgeInsets.all(16),
  decoration: BoxDecoration(
    color: accent ? const Color(0xffe2f5ee) : Colors.white,
    borderRadius: BorderRadius.circular(18),
  ),
  child: Material(
    type: MaterialType.transparency,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  ),
);
Widget _action(String label, VoidCallback? tap) => Padding(
  padding: const EdgeInsets.only(top: 8),
  child: FilledButton(
    style: FilledButton.styleFrom(
      backgroundColor: _ink,
      minimumSize: const Size(0, 48),
    ),
    onPressed: tap,
    child: Text(label),
  ),
);
Widget _page(String label, List<Widget> children, {String? page}) => Scaffold(
  backgroundColor: const Color(0xfff3f6f6),
  appBar: AppBar(title: Text(label)),
  body: SafeArea(
    child: ListView(
      key: ValueKey<String?>(page),
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 32),
      children: children,
    ),
  ),
);
String _letter(int i) => i < 0 ? '跳过' : 'ABCD'[i];
String _choice(ReadItem item, int? i) => i == null
    ? '未答'
    : i < 0
    ? '跳过'
    : '${_letter(i)} · ${item.options[i]}';
Future<void> _open(BuildContext c, Widget w) =>
    Navigator.push<void>(c, MaterialPageRoute<void>(builder: (_) => w));

class ReadingEntry extends StatefulWidget {
  const ReadingEntry(
    this.store,
    this.ask, {
    super.key,
    this.audio,
    this.mediaBase = '',
    this.allowDeviceCheck = const bool.fromEnvironment(
      'CAMBRIDGE_DEVICE_CHECK',
    ),
  });
  final bool allowDeviceCheck;
  final ListeningAudioFactory? audio;
  ListeningAudioFactory get createAudio =>
      audio ?? () => CambridgeAudio(mediaBase);
  bool get hasSkills => audio != null || mediaBase.isNotEmpty;
  final String mediaBase;
  final ReadingStore store;
  final AskReadingTutor ask;
  @override
  State<ReadingEntry> createState() => _EntryState();
}

class _EntryState extends State<ReadingEntry> with WidgetsBindingObserver {
  // The level page can stay mounted while the planner pushes the same path.
  static final ValueNotifier<int> changes = ValueNotifier<int>(0);
  void refresh() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    changes.addListener(refresh);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    changes.removeListener(refresh);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) setState(() {});
  }

  Future<void> go(Widget page) async {
    await _open(context, page);
    changes.value++;
  }

  @override
  Widget build(BuildContext context) {
    final ReadingStore s = widget.store;
    final SkillProgress p = SkillProgress(s);
    final ListeningStore listening = ListeningStore(s);
    final ReadingSitting? sitting = listening.current;
    final bool hearing = sitting != null && !sitting.done;
    final bool retest = listening.history.any(listening.followDue);
    final bool listenMonth = s.clock().month.isEven;
    final Widget sound = ListTile(
      leading: const Icon(Icons.headphones, color: _ink),
      trailing: const Icon(Icons.chevron_right),
      title: const Text('听力月 · 个人挑战'),
      subtitle: Text(
        hearing
            ? sitting.remaining(s.clock()) == 0
                  ? '已到时 · 查看报告'
                  : '继续听力 · 计时中'
            : retest
            ? '换场景再听 · 已到期'
            : sitting != null
            ? '查看报告 · 关键句精听'
            : listening.freshForm == null
            ? '暂无新卷 · 回顾往期'
            : '${listenMonth ? "本月推荐 · " : ""}试音后开考 · ${listening.pack.minutes} 分钟',
      ),
      onTap: () => go(_ListeningMonth(listening, widget.createAudio)),
    );
    final ReadingSitting? r = s.current;
    final int due = s.dueNow.length;
    final int n = petMinis.indexed
        .where(((int, PetMini) p) => s.first('m${p.$1}.fresh') != null)
        .length;
    final int pending = r == null || !r.done
        ? 0
        : r.priorities
              .where((int i) => s.first('boost.${r.month}.$i') == null)
              .length;
    final ListTile month = ListTile(
      leading: const Icon(Icons.timer_outlined, color: _ink),
      trailing: const Icon(Icons.chevron_right),
      title: const Text('月度阅读 · 个人挑战'),
      subtitle: Text(
        r == null
            ? s.freshForm == null
                  ? '暂无新卷 · 可回顾往期'
                  : '先试做 · 4 题约 ${s.pack.minutes} 分钟'
            : !r.done
            ? r.remaining(s.clock()) == 0
                  ? '已到时 · 查看报告'
                  : '继续作答 · 计时中'
            : pending > 0
            ? '查看报告 · $pending 项补弱待完成'
            : '查看报告 · 已完成补弱',
      ),
      onTap: () => go(_MonthPage(s, widget.ask)),
    );
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 8),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: <Widget>[
          if (widget.allowDeviceCheck &&
              widget.hasSkills &&
              !(s.prefs.getBool(_closedCheck) ?? false))
            TextButton.icon(
              icon: const Icon(Icons.science_outlined),
              label: const Text('真机验收 · 独立记录'),
              onPressed: () => go(_DeviceCheck(widget)),
            ),
          if (r != null && !r.done) month,
          if (widget.hasSkills) ...<Widget>[
            if (hearing || retest) sound,
            ListTile(
              leading: const Icon(Icons.route_outlined, color: _ink),
              trailing: const Icon(Icons.chevron_right),
              title: Text('${s.level.name.toUpperCase()} 专项 · ${p.title}'),
              subtitle: Text(
                p.dueNow
                    ? '今日复测 · ${p.weekly ? "七日" : "次日"}新题'
                    : p.finished
                    ? p.due == null
                          ? '查看学习记录'
                          : '${p.store.dateLabel(p.due!)} 复测'
                    : p.stage > 0
                    ? '继续第 ${p.stage + 1} 步 · ${topicHints[p.level.index]}'
                    : topicHints[p.level.index],
              ),
              onTap: () => go(
                _TopicPage(p, widget.createAudio, widget.mediaBase, widget.ask),
              ),
            ),
            if (!hearing && !retest && listenMonth) sound,
          ],
          if (s.level == CambridgeLevelId.pet)
            ListTile(
              leading: const Icon(Icons.auto_stories_outlined, color: _ink),
              trailing: const Icon(Icons.chevron_right),
              title: const Text('PET 阅读 · 为朋友安排活动'),
              subtitle: Text(
                due > 0
                    ? '今日先复测 · $due 项到期'
                    : s.diagnosed || s.skipped
                    ? '短课 $n / 6 · 查看学习计划'
                    : '6 题短诊断 · 找到起点',
              ),
              onTap: () => go(_PetPath(s, widget.ask)),
            ),
          if (r == null || r.done) month,
          if (widget.hasSkills && !hearing && !retest && !listenMonth) sound,
        ],
      ),
    );
  }
}

// Explicitly enabled only for a device-check build. The actual course and
// listening routes share production media, with a separate local ledger.
const String _closedCheck = 'cambridge.deviceCheck.closed.v1';

class _DeviceCheck extends StatefulWidget {
  const _DeviceCheck(this.source);
  final ReadingEntry source;
  @override
  State<_DeviceCheck> createState() => _DeviceCheckState();
}

class _DeviceCheckState extends State<_DeviceCheck> {
  final String scope =
      'cambridge.deviceCheck.${DateTime.now().microsecondsSinceEpoch}';
  late CambridgeLevelId level = widget.source.store.level;
  int days = 0;
  final Set<String> keys = <String>{};
  bool closed = false;
  ReadingStore get ledger => ReadingStore(
    widget.source.store.prefs,
    scope,
    level,
    clock: () => DateTime.now().add(Duration(days: days)),
  );
  Future<void> clearChecks() async {
    final ReadingStore source = widget.source.store;
    for (final String key in keys) {
      if (key.startsWith('$scope.')) await source.prefs.remove(key);
    }
  }

  @override
  void dispose() {
    if (!closed) unawaited(clearChecks());
    super.dispose();
  }

  Future<void> exit() async {
    final ReadingStore source = widget.source.store;
    await clearChecks();
    if (keys.any(source.prefs.containsKey)) return;
    await source.prefs.setBool(_closedCheck, true);
    closed = true;
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final ReadingStore check = ledger;
    keys.add(check.key);
    keys.add(ListeningStore(check).key);
    return _page('真机验收 · 独立记录', <Widget>[
      const Text('只写入临时记录，返回时清除。日期偏移只用于本次复测。'),
      Wrap(
        spacing: 6,
        children: <Widget>[
          for (final CambridgeLevelId id in CambridgeLevelId.values)
            ChoiceChip(
              label: Text('验收 ${id.name.toUpperCase()}'),
              selected: level == id,
              onSelected: (_) => setState(() {
                level = id;
                days = 0;
              }),
            ),
        ],
      ),
      Row(
        children: <Widget>[
          Text('第 ${days + 1} 天'),
          TextButton(
            onPressed: () => setState(() => days++),
            child: const Text('模拟次日'),
          ),
          TextButton(onPressed: exit, child: const Text('结束并清除验收')),
        ],
      ),
      ReadingEntry(
        check,
        widget.source.ask,
        audio: widget.source.audio,
        mediaBase: widget.source.mediaBase,
        allowDeviceCheck: false,
        key: ValueKey<String>('${level.name}.$days'),
      ),
    ]);
  }
}

class _PetPath extends StatefulWidget {
  const _PetPath(this.s, this.ask);
  final ReadingStore s;
  final AskReadingTutor ask;
  @override
  State<_PetPath> createState() => _PathState();
}

class _PathState extends State<_PetPath> {
  ReadingStore get s => widget.s;
  bool diagnosing = false;
  Future<void> lesson(int i) async {
    await _open(context, _MiniLesson(s, widget.ask, i));
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final (int, ReadItem)? next = diagnostic.indexed
        .where(((int, ReadItem) p) => s.first('d${p.$1}') == null)
        .firstOrNull;
    if (diagnosing && next != null) {
      final (int i, ReadItem q) = next;
      return _page('短诊断 · ${i + 1} / 6', <Widget>[
        LinearProgressIndicator(value: i / 6),
        _Practice(
          s,
          'd$i',
          q,
          key: ValueKey<int>(i),
          advance: i == 5 ? '查看学习起点' : '下一题',
          onNext: () => setState(() {}),
        ),
      ], page: 'd$i');
    }
    final int? start = s.suggested;
    final List<int> due = s.dueNow;
    return _page('为朋友安排活动', <Widget>[
      _box(<Widget>[
        _title('PET 阅读匹配 · 6 节短课'),
        const Text('找出一个人需要什么，再逐条核对活动条件。新题在课后、次日和第 7 天出现。只记录本机练习，不估算考试分数。'),
        if (!s.diagnosed) ...<Widget>[
          _action(
            next?.$1 == 0 ? '开始 6 题短诊断' : '继续短诊断',
            () => setState(() => diagnosing = true),
          ),
          if (!s.skipped)
            TextButton(
              onPressed: () async {
                await s.skip();
                if (mounted) setState(() {});
              },
              child: const Text('跳过诊断，自己选课'),
            ),
        ] else ...<Widget>[
          _title('诊断首答 · 独立答对'),
          for (final (int i, String name) in petSkills.indexed)
            Text(
              '$name　${<int>[i, i + 3].where((int j) => s.first("d$j")!.independent).length} / 2',
            ),
          const Text('跳过和不确定都不计入独立答对。跳过不推断为薄弱点。'),
        ],
      ], accent: true),
      if (start != null && (s.diagnosed || s.skipped || due.isNotEmpty))
        _action(
          '${due.isEmpty ? "建议先练" : "今日复测"} · ${petMinis[start].title}',
          () => lesson(start),
        ),
      for (final (int i, PetMini m) in petMinis.indexed)
        Card(
          child: ListTile(
            leading: CircleAvatar(child: Text('${i + 1}')),
            title: Text(m.title),
            subtitle: Text('${petSkills[m.skill]} · ${status(i)}'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => lesson(i),
          ),
        ),
      const Text('两天在不同新材料上无提示首答正确，才显示近期稳定。若七日题答错，回到补弱。'),
    ]);
  }

  String status(int i) {
    final int? d = s.due(i);
    final String step = s.stage(i);
    if (d != null) {
      return '${d <= s.today ? "已到期" : s.dateLabel(d)} · ${step == "next" ? "次日" : "七日"}复测${s.stable(i) ? " · 近期稳定" : ""}';
    }
    return step == 'done'
        ? s.stable(i)
              ? '近期稳定'
              : '待补弱 · 回看错因'
        : step == 'model'
        ? '开始短课'
        : '继续短课';
  }
}

class _MiniLesson extends StatefulWidget {
  const _MiniLesson(this.s, this.ask, this.i);
  final ReadingStore s;
  final AskReadingTutor ask;
  final int i;
  @override
  State<_MiniLesson> createState() => _LessonState();
}

class _LessonState extends State<_MiniLesson> {
  late final ReadingStore s = widget.s;
  late final int i = widget.i;
  late final PetMini m = petMinis[i];
  late String step = s.stage(i);
  Widget explanation() => _box(<Widget>[
    _title('不看原文，说说为什么'),
    const Text('挑一个不合适的选项。用英文说清楚人物的要求，以及选项中哪条信息与它冲突。'),
    _Reason(s, 'm$i.reason', m.model, widget.ask),
    ExpansionTile(
      title: const Text('写完再核对'),
      children: <Widget>[
        Text(m.model.why),
        if (i == 0)
          const Text(
            'The studio is free, but Mia wants to take photos outdoors.',
          ),
        const Text('自查一下，是否既写了要求，也说清了冲突？'),
      ],
    ),
  ]);
  @override
  Widget build(BuildContext context) {
    final int? d = s.due(i);
    final bool waiting = d != null && d > s.today;
    if (step == 'reason') {
      return _page(m.title, <Widget>[
        explanation(),
        _action('试试改变条件', () => setState(() => step = 'change')),
      ], page: step);
    }
    final ReadItem change = ReadItem(
      m.skill,
      '${m.model.text}\n\n条件变化 · ${m.changed}',
      m.model.ask,
      m.model.options,
      m.changedAnswer,
      '条件变了，重新核对。现在匹配的是 ${m.model.options[m.changedAnswer]}。',
    );
    final Map<String, ReadItem> items = <String, ReadItem>{
      'model': m.model,
      'change': change,
      'fresh': m.fresh,
      'next': m.next,
      'week': m.week,
    };
    const Map<String, String> names = <String, String>{
      'model': '试一试',
      'change': '改变一个条件',
      'fresh': '独立新题',
      'next': '次日复测',
      'week': '七日复测',
    };
    final String id = 'm$i.$step';
    if (step == 'done' || waiting && s.first(id) == null) {
      return _page(m.title, <Widget>[
        _box(<Widget>[
          _title(
            d == null
                ? s.stable(i)
                      ? '近期稳定'
                      : '继续补弱'
                : '下次复测 · ${s.dateLabel(d)}',
          ),
          Text(m.tip),
          if (d != null) const Text('到期后解锁一份新材料。复习旧题不会改变首答。'),
          if (d == null && !s.stable(i))
            Text('还没在两个不同日期连续独立答对。可以再练同能力的「${petMinis[i ^ 1].title}」。'),
        ], accent: true),
        for (final MapEntry<String, ReadItem> entry in items.entries)
          if (s.first('m$i.${entry.key}') case final ReadingAnswer a?)
            _box(<Widget>[
              _title('${names[entry.key]} · ${a.label}'),
              Text(entry.value.text),
              Text('首答　${_choice(entry.value, a.choice)}'),
              Text(entry.value.why),
            ]),
        if (s.note('m$i.reason').isNotEmpty) explanation(),
        _action('回到学习计划', () => Navigator.pop(context)),
      ]);
    }
    return _page(m.title, <Widget>[
      _title('${petSkills[m.skill]}　·　${names[step]}'),
      if (step == 'change')
        _box(<Widget>[Text(m.tip), const Text('其他条件保持不变。')], accent: true),
      _Practice(
        s,
        id,
        items[step]!,
        key: ValueKey<String>(id),
        hint: step == 'model' ? m.tip : null,

        advance: switch (step) {
          'model' => '合上原文，解释理由',
          'change' => '挑战独立新题',
          _ => '查看复测计划',
        },
        onNext: () =>
            setState(() => step = step == 'model' ? 'reason' : s.stage(i)),
      ),
    ], page: id);
  }
}

class _Choices extends StatelessWidget {
  const _Choices(this.q, this.selected, this.choose);
  final ReadItem q;
  final int? selected;
  final ValueChanged<int>? choose;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      Text(q.text, style: const TextStyle(fontSize: 17, height: 1.55)),
      _title(q.ask),
      for (final (int i, String str) in q.options.indexed)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: OutlinedButton(
            onPressed: choose == null ? null : () => choose!(i),
            style: OutlinedButton.styleFrom(
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              backgroundColor: selected == i ? const Color(0xffd7eee9) : null,
            ),
            child: Text(
              '${_letter(i)}   $str',
              style: TextStyle(
                color: selected == i ? _ink : Colors.black87,
                fontWeight: selected == i ? FontWeight.bold : null,
              ),
            ),
          ),
        ),
    ],
  );
}

class _Practice extends StatefulWidget {
  const _Practice(
    this.s,
    this.id,
    this.q, {
    super.key,
    this.onNext,
    this.advance,
    this.hint,
  });
  final ReadingStore s;
  final String id;
  final ReadItem q;
  final String? advance;
  final String? hint;
  final VoidCallback? onNext;

  @override
  State<_Practice> createState() => _PracticeState();
}

class _PracticeState extends State<_Practice> {
  int? pick;
  bool unsure = false;
  bool busy = false;
  final Stopwatch watch = Stopwatch()..start();
  final Set<String> evidence = <String>{};
  bool checked = false;
  Future<void> submit(int c) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await widget.s.select(
        widget.id,
        widget.q,
        c,
        evidence: evidence.toList(),
        seconds: watch.elapsed.inSeconds,
        unsure: unsure,
        help: widget.s.note('hint.${widget.id}').isNotEmpty,
      );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ReadingStore s = widget.s;
    final String id = widget.id;
    final ReadItem q = widget.q;
    final ReadingAnswer? a = s.first(id);
    final bool helped = s.note('hint.$id').isNotEmpty;
    return _box(<Widget>[
      _Choices(
        q,
        a?.choice ?? pick,
        a != null || busy ? null : (int value) => setState(() => pick = value),
      ),
      if (a == null) ...<Widget>[
        if (widget.hint != null)
          if (helped)
            Text(widget.hint!)
          else
            TextButton(
              onPressed: () async {
                await s.saveNote('hint.$id', '1');
                if (mounted) setState(() {});
              },
              child: const Text('给我一点提示'),
            ),
        if (id.endsWith('.fresh') || id.endsWith('.model')) ...<Widget>[
          const Text('选出你核对过的条件（可多选）'),
          Wrap(
            spacing: 6,
            children: <Widget>[
              for (final String cue in const <String>[
                '日期与时段',
                '地点与活动',
                '费用与资格',
              ])
                FilterChip(
                  label: Text(cue),
                  selected: evidence.contains(cue),
                  onSelected: (bool v) => setState(() {
                    if (v) {
                      evidence.add(cue);
                    } else {
                      evidence.remove(cue);
                    }
                  }),
                ),
            ],
          ),
        ],
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: unsure,
          onChanged: (bool? value) => setState(() => unsure = value ?? false),
          title: const Text('我不太确定'),
        ),
        _action('提交首答', pick == null || busy ? null : () => submit(pick!)),
        TextButton(
          onPressed: busy ? null : () => submit(-1),
          child: const Text('跳过这题'),
        ),
      ] else ...<Widget>[
        _title('${a.label} · ${a.elapsed} 秒'),
        if (a.evidence.isNotEmpty) Text('你核对了 ${a.evidence.join("、")}'),
        if (!a.right &&
            a.choice >= 0 &&
            id.endsWith('.model') &&
            !checked) ...<Widget>[
          Text(
            id == 'm0.model'
                ? (a.choice == 1 ? 'Studio 在室内还是室外？' : 'River 是周六还是周日？')
                : '再核对一下，${petSkills[q.skill]}的条件是否都满足了？',
          ),
          _action('核对答案', () => setState(() => checked = true)),
        ] else ...<Widget>[
          Text('答案　${_choice(q, q.answer)}'),
          Text(q.why, style: const TextStyle(height: 1.6)),

          if (widget.advance != null) _action(widget.advance!, widget.onNext),
        ],
      ],
    ]);
  }
}

class _Reason extends StatefulWidget {
  const _Reason(this.s, this.id, this.item, this.ask, {super.key});
  final ReadingStore s;
  final String id;
  final ReadItem item;
  final AskReadingTutor ask;
  @override
  State<_Reason> createState() => _ReasonState();
}

class _ReasonState extends State<_Reason> {
  late final TextEditingController draft = TextEditingController(
    text: widget.s.note(widget.id),
  );
  bool sending = false;
  @override
  void dispose() {
    draft.dispose();
    super.dispose();
  }

  Future<void> send() async {
    if (sending || draft.text.trim().isEmpty) return;
    setState(() => sending = true);
    final ReadingStore s = widget.s;
    final String id = widget.id;
    final ReadItem q = widget.item;
    final String original = draft.text;
    String reply;
    try {
      reply =
          (await widget
                  .ask(
                    '仅评价以下英语阅读依据是否贴合材料。检查条件和冲突证据，给出一句英文改写，不打分。材料：${q.text} 问题：${q.ask} 所有选项：${q.options.join(' / ')} 正确选项：${q.options[q.answer]}。学生依据：${draft.text}',
                  )
                  .timeout(const Duration(seconds: 15)))
              .trim();
      if (reply.isEmpty) throw const FormatException();
    } catch (_) {
      reply = '';
    }
    if (s.note(id) != original) return;
    await s.saveNote(
      'reply.$id',
      reply.isEmpty ? '待反馈 · 草稿已保留，联网后可重试。' : reply,
    );
    if (mounted) setState(() => sending = false);
  }

  @override
  Widget build(BuildContext context) {
    final String r = widget.s.note('reply.${widget.id}');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _title('用一句英语说出依据'),
        TextField(
          controller: draft,
          enabled: !sending,
          maxLength: 240,
          minLines: 1,
          maxLines: 4,
          decoration: const InputDecoration(hintText: 'I chose this because …'),
          onChanged: (String v) {
            unawaited(widget.s.saveNote(widget.id, v));
            unawaited(widget.s.saveNote('reply.${widget.id}', ''));
            setState(() {});
          },
        ),
        const Text('选做 · 草稿保存在本机。点下方按钮才会发送这道题和你的依据，不影响成绩。'),
        if (r.isNotEmpty) Text(r),
        TextButton.icon(
          onPressed: sending || draft.text.trim().isEmpty ? null : send,
          icon: const Icon(Icons.chat_bubble_outline),
          label: Text(
            sending
                ? '正在获取反馈'
                : r.startsWith('待反馈')
                ? '重试反馈'
                : '请 AI 点评依据',
          ),
        ),
      ],
    );
  }
}

class _MonthPage extends StatefulWidget {
  const _MonthPage(this.s, this.ask);
  final ReadingStore s;
  final AskReadingTutor ask;
  @override
  State<_MonthPage> createState() => _MonthState();
}

class _MonthState extends State<_MonthPage> with WidgetsBindingObserver {
  ReadingStore get s => widget.s;
  String? viewing;
  late final Timer timer;
  int page = 0;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final ReadingSitting? r = s.active;
    if (r != null) page = r.answers.indexOf(null).clamp(0, r.items.length - 1);
    timer = Timer.periodic(const Duration(seconds: 1), (_) => tick());
    tick();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) tick();
  }

  void tick() {
    if (!mounted || busy) return;
    final ReadingSitting? r = s.active;
    if (r != null && r.remaining(s.clock()) == 0) {
      unawaited(save(r, submit: true));
    } else if (r != null) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    timer.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> save(
    ReadingSitting r, {
    int? choice,
    bool unsure = false,
    bool submit = false,
  }) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final ReadingSitting result = await s.settle(
        r.month,
        index: page,
        choice: choice,
        unsure: unsure,
        submit: submit,
      );
      if (result.done) viewing = r.month;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> confirm(ReadingSitting r) async {
    final bool? result = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('确定交卷？'),
        content: Text('还有 ${r.blanks} 题未答、${r.skips} 题跳过。交卷后保留本次结果，补练不改分。'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('继续检查'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认交卷'),
          ),
        ],
      ),
    );
    if (mounted && (result ?? false)) await save(r, submit: true);
  }

  Future<void> practice(String label, String id, ReadItem q) async {
    await _open(
      context,
      _page(label, <Widget>[
        _Practice(
          s,
          id,
          q,
          advance: '完成并返回',
          onNext: () => Navigator.pop(context),
        ),
      ]),
    );
    if (mounted) setState(() {});
  }

  Future<void> begin() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final ReadingSitting? r = await s.start();
      page = 0;
      viewing = r?.month;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ReadingSitting? r = s.active ?? s.read(viewing ?? s.month);
    if (r != null) return r.done ? report(r) : exam(r);
    final ReadingPack pack = s.pack;
    final bool fresh = s.freshForm != null;
    return _page('月度阅读 · 个人挑战', <Widget>[
      _box(<Widget>[
        Text('${s.month}　·　${s.level.name.toUpperCase()}　·　阅读'),
        _title(fresh ? '4 道原创题 · ${pack.minutes} 分钟' : '本级暂时没有未见新卷'),
        Text(pack.skills.join('　/　')),
        const SizedBox(height: 12),
        const Text(
          '个人模拟，按本机时间计时，不排名。试做不占机会。确认后本月本级使用一份卷，离开页面继续计时。逐题存到本机，超时按最后有效答案结算，跨月仍归开考月。',
        ),
        if (fresh)
          Text(
            '现在开始预计于本地时间 ${s.clock().add(Duration(minutes: pack.minutes)).toString().substring(5, 16)} 到时。',
          ),
        if (!fresh) const Text('可做普通练习或回顾往期，不重复计入月度成绩。'),
        OutlinedButton(
          onPressed: () => practice(
            fresh ? '试做 · 不计分' : '普通练习 · 不计分',
            s.trialKey,
            pack.trial,
          ),
          child: Text(
            s.first(s.trialKey) != null
                ? '查看试做解析'
                : fresh
                ? '先试做 1 题'
                : '普通练习 · 不计分',
          ),
        ),
        if (fresh) _action('确认开始计时', busy ? null : begin),
      ], accent: true),
      ...archive(null),
    ]);
  }

  List<Widget> archive(String? current) => <Widget>[
    for (final ReadingSitting h in s.history)
      if (h.done && h.month != current)
        Card(
          child: ListTile(
            title: Text('${h.month} · ${h.reviewOnly ? '普通练习' : '阅读报告'}'),
            subtitle: Text('答对 ${h.score} / ${h.items.length}'),
            trailing: const Icon(Icons.arrow_forward),
            onTap: () => setState(() => viewing = h.month),
          ),
        ),
  ];
  Widget exam(ReadingSitting r) {
    final int seconds = r.remaining(s.clock());
    final int? chosen = r.choice(page);
    final bool disabled = busy || seconds == 0;
    return _page('个人挑战 · 剩余 ${_duration(seconds)}', <Widget>[
      LinearProgressIndicator(value: seconds / (60 * s.pack.minutes)),
      _title('第 ${page + 1} / ${r.items.length} 题　·　逐题自动保存'),
      Wrap(
        spacing: 6,
        children: <Widget>[
          for (final (int i, _) in r.items.indexed)
            ChoiceChip(
              label: Text(
                '${i + 1}${r.choice(i) == null
                    ? ""
                    : r.choice(i) == -1
                    ? " 跳过"
                    : r.unsure(i)
                    ? " ?"
                    : " ✓"}',
              ),
              selected: page == i,
              onSelected: disabled ? null : (_) => setState(() => page = i),
            ),
        ],
      ),
      _box(<Widget>[
        _Choices(
          r.items[page],
          chosen,
          disabled
              ? null
              : (int v) => save(r, choice: v, unsure: r.unsure(page)),
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('我不太确定'),
          value: r.unsure(page),
          onChanged: disabled || chosen == null || chosen < 0
              ? null
              : (bool? v) => save(r, choice: chosen, unsure: v ?? false),
        ),
        TextButton(
          onPressed: disabled ? null : () => save(r, choice: -1),
          child: const Text('标为跳过'),
        ),
        if (page + 1 < r.items.length)
          _action('下一题', disabled ? null : () => setState(() => page++)),
        OutlinedButton(
          onPressed: disabled ? null : () => confirm(r),
          child: const Text('交卷'),
        ),
        if (r.reviewOnly)
          const Text('已看过原文，本次仅作普通练习。')
        else
          TextButton(
            onPressed: disabled
                ? null
                : () async {
                    final bool? ok = await showDialog<bool>(
                      context: context,
                      builder: (BuildContext ctx) => AlertDialog(
                        title: const Text('这份材料以前见过？'),
                        content: const Text('本次改为普通练习，保留作答、不计月度成绩。本月不再换卷。'),
                        actions: <Widget>[
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: const Text('取消'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: const Text('确认见过'),
                          ),
                        ],
                      ),
                    );
                    if ((ok ?? false) && mounted) {
                      await s.seenDuring(r.month);
                      if (mounted) setState(() {});
                    }
                  },
            child: const Text('我看过这篇原文'),
          ),
      ]),
    ], page: '${r.month}.$page');
  }

  String _duration(int sec) =>
      '${sec ~/ 60}:${(sec % 60).toString().padLeft(2, "0")}';
  Widget report(ReadingSitting r) {
    final List<int> strengths = r.priorities;
    final int focus = r.items.indexWhere(
      (ReadItem q) => q.skill == strengths.first,
    );
    return _page('${r.month} · 阅读报告', <Widget>[
      _box(<Widget>[
        Text(
          '${r.reviewOnly ? "普通练习 · 已见材料不计月度成绩" : "个人模拟 · 客观题"}　·　${r.submitted == r.end ? "已到时" : "已交卷"}',
        ),
        _title(
          '答对 ${r.score} / ${r.items.length}　·　用时 ${_duration(r.seconds)}',
        ),
        Text(
          '未答 ${r.blanks}　跳过 ${r.skips}　不确定 ${r.items.indexed.where(((int, ReadItem) p) => r.unsure(p.$1)).length}',
        ),
        for (final (int skill, String name) in s.pack.skills.indexed)
          Text(
            '$name　${r.items.indexed.where(((int, ReadItem) p) => p.$2.skill == skill && r.correct(p.$1)).length} / ${r.items.where((ReadItem q) => q.skill == skill).length}',
          ),
      ], accent: true),
      _title(r.score == r.items.length ? '两项巩固任务' : '两项补弱任务'),
      const Text('先练错题、空题或不确定的能力。练习独立记录，不改变本次成绩。'),
      for (final int skill in strengths)
        Card(
          child: ListTile(
            leading: Icon(
              s.first('boost.${r.month}.$skill') == null
                  ? Icons.flag_outlined
                  : Icons.check_circle,
              color: _ink,
            ),
            title: Text(s.pack.skills[skill]),
            subtitle: Text(
              s.first('boost.${r.month}.$skill')?.label ?? '练一道同能力题',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => practice(
              '开小灶 · ${s.pack.skills[skill]}',
              'boost.${r.month}.$skill',
              s.pack.boost[skill],
            ),
          ),
        ),
      _title('逐题核对'),
      for (final (int i, ReadItem q) in r.items.indexed)
        _box(<Widget>[
          Text(
            '第 ${i + 1} 题　·　${s.pack.skills[q.skill]}${r.unsure(i) ? " · 不确定" : ""}',
          ),
          _title(q.ask),
          Text(q.text),
          const Divider(),
          Text('作答　${_choice(q, r.choice(i))}'),
          Text('答案　${_choice(q, q.answer)}'),
          Text(q.why),
          if (focus == i)
            _Reason(
              s,
              'monthly.${r.month}',
              q,
              widget.ask,
              key: ValueKey<String>(r.month),
            ),
        ]),
      if (r.month != s.month)
        _action('返回本月', () => setState(() => viewing = null)),
      ...archive(r.month),
    ], page: 'report.${r.month}');
  }
}
