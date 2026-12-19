part of 'reading_path.dart';

/// One audio owner per page. Leaving a question or backgrounding the app
/// cancels playback, including an in-flight network load.
mixin _AudioOwner<T extends StatefulWidget> on State<T> {
  ListeningAudioFactory get factory;
  late final ListeningAudio audio = factory();
  bool visible = true;
  late final AppLifecycleListener lifecycle;
  @override
  void initState() {
    super.initState();
    lifecycle = AppLifecycleListener(
      onStateChange: (AppLifecycleState state) {
        visible = state == AppLifecycleState.resumed;
        if (!visible) unawaited(audio.stop());
      },
    );
  }

  @override
  void dispose() {
    lifecycle.dispose();
    audio.dispose();
    super.dispose();
  }
}

class _Clip extends StatefulWidget {
  const _Clip(
    this.audio,
    this.q, {
    super.key,
    this.reveal = false,
    this.onHeard,
    this.trial,
  });
  final ListeningAudio audio;
  final Dialogue q;
  final bool reveal;
  final Future<void> Function()? onHeard;
  final ListeningStore? trial;
  @override
  State<_Clip> createState() => _ClipState();
}

class _ClipState extends State<_Clip> {
  bool busy = false;
  String status = '';
  @override
  void dispose() {
    if (busy) unawaited(widget.audio.stop());
    super.dispose();
  }

  Future<void> play(bool cue) async {
    if (busy) return;
    setState(() {
      busy = true;
      status = cue ? '正在精听关键句…' : '正在播放整段…';
    });
    try {
      if (widget.trial != null && !cue) {
        await widget.trial!.soundCheck(widget.audio);
      } else {
        await widget.audio.play(widget.q, cue: cue);
      }
      if (!mounted) return;
      if (!cue) await widget.onHeard?.call();
      status = cue ? '关键句已播完' : '整段已播完';
    } catch (_) {
      status = '音频未播完，请检查网络后重试。';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final Dialogue q = widget.q;
    return _box(<Widget>[
      Row(
        children: <Widget>[
          const Icon(Icons.graphic_eq_rounded, color: _ink),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              widget.trial == null
                  ? '双人对话 · ${(q.durationMs / 1000).ceil()} 秒'
                  : '试音 · 请确认能听清两个人的声音',
            ),
          ),
        ],
      ),
      Wrap(
        spacing: 8,
        children: <Widget>[
          FilledButton.tonalIcon(
            onPressed: busy ? null : () => play(false),
            icon: const Icon(Icons.play_arrow),
            label: Text(widget.trial != null ? '播放试音' : '播放整段'),
          ),
          if (widget.reveal)
            OutlinedButton.icon(
              onPressed: busy ? null : () => play(true),
              icon: const Icon(Icons.hearing),
              label: Text('关键句 · ${(q.cueMs / 1000).toStringAsFixed(1)} 秒起'),
            ),
        ],
      ),
      if (status.isNotEmpty) Text(status),
      if (widget.reveal) ...<Widget>[
        Text(q.text.split('\n').first),
        Text(
          q.evidence,
          style: const TextStyle(
            fontWeight: FontWeight.bold,
            color: _ink,
            height: 1.55,
          ),
        ),
        Text(q.why),
      ],
    ], accent: true);
  }
}

class _ListenExercise extends StatefulWidget {
  const _ListenExercise(
    this.s,
    this.id,
    this.q,
    this.audio,
    this.next, {
    super.key,
  });
  final ReadingStore s;
  final String id;
  final Dialogue q;
  final ListeningAudio audio;
  final VoidCallback next;
  @override
  State<_ListenExercise> createState() => _ExerciseState();
}

class _ExerciseState extends State<_ListenExercise> {
  bool heard = false;
  bool busy = false;
  int? pick;
  final Stopwatch watch = Stopwatch()..start();
  @override
  Widget build(BuildContext context) {
    final Dialogue q = widget.q;
    final ReadingAnswer? a = widget.s.first(widget.id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _Clip(
          widget.audio,
          q,
          reveal: a != null,
          onHeard: () async {
            if (mounted) setState(() => heard = true);
          },
        ),
        _box(<Widget>[
          _Choices(
            q.blind,
            a?.choice ?? pick,
            a != null || !heard || busy
                ? null
                : (int value) => setState(() => pick = value),
          ),
          if (a == null) ...<Widget>[
            if (!heard) const Text('先完整听一遍，再选择答案。'),
            _action(
              '提交听力首答',
              pick == null || busy
                  ? null
                  : () async {
                      setState(() => busy = true);
                      await widget.s.select(
                        widget.id,
                        q,
                        pick!,
                        seconds: watch.elapsed.inSeconds,
                      );
                      if (mounted) setState(() => busy = false);
                    },
            ),
          ] else ...<Widget>[
            _title('${a.label} · 答案 ${_choice(q, q.answer)}'),
            if (!a.right) const Text('开小灶 · 先听整段，分别说出旧安排和实际安排，再点关键句核对。'),
            _action('继续学习', widget.next),
          ],
        ]),
      ],
    );
  }
}

class _ListeningMonth extends StatefulWidget {
  const _ListeningMonth(this.s, this.factory);
  final ListeningStore s;
  final ListeningAudioFactory factory;
  @override
  State<_ListeningMonth> createState() => _ListeningMonthState();
}

class _ListeningMonthState extends State<_ListeningMonth>
    with _AudioOwner<_ListeningMonth> {
  ListeningStore get s => widget.s;
  @override
  ListeningAudioFactory get factory => widget.factory;
  late final Timer timer;
  int index = 0;
  bool saving = false;
  bool preparing = false;
  String message = '';
  String? history;
  @override
  void initState() {
    super.initState();
    final ReadingSitting? r = s.active;
    if (r != null) {
      index = r.answers.indexOf(null).clamp(0, r.items.length - 1);
    }
    timer = Timer.periodic(const Duration(seconds: 1), (_) => tick());
    tick();
  }

  void tick() {
    if (!mounted || saving) return;
    final ReadingSitting? r = s.active;
    if (r == null) return;
    if (r.remaining(s.clock()) == 0) {
      unawaited(save(r, submit: true));
    } else {
      setState(() {});
    }
  }

  @override
  void dispose() {
    timer.cancel();
    super.dispose();
  }

  Future<void> begin() async {
    if (preparing || !s.checked) return;
    setState(() {
      preparing = true;
      message = '正在核对本卷三段音频，检查期间不计时…';
    });
    try {
      final ReadingSitting? r = await s.begin(
        audio,
        () => mounted && visible,
        confirm: () async {
          final bool? ok = await showDialog<bool>(
            context: context,
            builder: (BuildContext ctx) => AlertDialog(
              title: const Text('3 段音频已就绪'),
              content: Text(
                '${s.level.name.toUpperCase()} · ${s.month} · 个人听力模拟\n确认后使用本月机会，连续计时 ${s.pack.minutes} 分钟。现在开始预计于本地时间 ${s.clock().add(Duration(minutes: s.pack.minutes)).toString().substring(5, 16)} 到时。',
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('暂不开考'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('确认开始计时'),
                ),
              ],
            ),
          );
          return ok ?? false;
        },
      );
      if (r == null) {
        message = '未开考，本月机会保留。';
        return;
      }
      index = 0;
      history = r.month;
      message = '';
    } catch (_) {
      message = '音频准备失败，本月机会未使用。请联网重试。';
    } finally {
      if (mounted) setState(() => preparing = false);
    }
  }

  Future<void> save(
    ReadingSitting r, {
    int? choice,
    bool submit = false,
    bool unsure = false,
  }) async {
    if (saving) return;
    setState(() => saving = true);
    try {
      final ReadingSitting done = await s.settle(
        r.month,
        index: index,
        choice: choice,
        submit: submit,
        unsure: unsure,
      );
      if (done.done) {
        history = r.month;
        await audio.stop();
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> confirm(ReadingSitting r) async {
    final bool? yes = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('交卷并查看精听报告？'),
        content: Text('未答 ${r.blanks} 题，跳过 ${r.skips} 题。精听与复述不会改动首答。'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('再检查一下'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认交卷'),
          ),
        ],
      ),
    );
    if (mounted && (yes ?? false)) await save(r, submit: true);
  }

  @override
  Widget build(BuildContext context) {
    final ReadingSitting? r = s.active ?? s.read(history ?? s.month);
    if (r != null) return r.done ? report(r) : paper(r);
    return _page('听力月 · 个人挑战', <Widget>[
      _box(<Widget>[
        Text('${s.level.name.toUpperCase()}　·　${s.month}　·　本机个人模拟'),
        _title('3 段对话　·　${s.pack.minutes} 分钟'),
        Text(s.pack.skills.join('　/　')),
        const SizedBox(height: 8),
        const Text('每级每月一份新卷，按本机时间连续计时。退出仍计时，答案逐题保存。可反复听整段，交卷后解锁原文和关键句。'),
      ]),
      if (!preparing)
        _Clip(
          audio,
          s.clips.first,
          trial: s,
          reveal: s.checked,
          onHeard: () async {
            if (mounted) setState(() {});
          },
        ),
      if (s.checked && !preparing) const Text('可先点关键句练习精听。整卷检查通过后还需确认一次才开始计时。'),
      if (message.isNotEmpty) Text(message),
      if (s.freshForm != null)
        _action('听清了，检查整卷音频', !s.checked || preparing ? null : begin)
      else
        const Text('本级暂无未听过的新卷，可以回顾往期报告或练习试音。'),
      ...archive(null),
    ]);
  }

  List<Widget> archive(String? except) => <Widget>[
    for (final ReadingSitting old in s.history)
      if (old.month != except && old.done)
        Card(
          child: ListTile(
            leading: Icon(s.followDue(old) ? Icons.alarm : Icons.headphones),
            title: Text('${old.month} · 听力报告'),
            subtitle: Text(
              s.followDue(old) ? '到期 · 换场景再听' : '答对 ${old.score} / 3',
            ),
            onTap: preparing
                ? null
                : () {
                    unawaited(audio.stop());
                    setState(() => history = old.month);
                  },
          ),
        ),
  ];
  Widget paper(ReadingSitting r) {
    final int seconds = r.remaining(s.clock());
    final bool disabled = saving || seconds == 0;
    final int page = index;
    final Dialogue q = r.items[page] as Dialogue;
    final int? choice = r.choice(page);
    final bool heard = s.heard(r, page);
    return _page(
      '听力 · ${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, "0")}',
      <Widget>[
        LinearProgressIndicator(value: seconds / (60 * s.pack.minutes)),
        _title('第 ${page + 1} / 3 题　·　逐题保存'),
        Wrap(
          spacing: 8,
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
                onSelected: disabled ? null : (_) => setState(() => index = i),
              ),
          ],
        ),
        _Clip(
          audio,
          q,
          key: ValueKey<String>(q.sha),
          onHeard: () async {
            if (!mounted || page != index || s.read(r.month)!.done) return;
            await s.markHeard(r, page);
            if (mounted) setState(() {});
          },
        ),
        _box(<Widget>[
          if (!heard) const Text('完整听完这段对话后解锁选项。'),
          _Choices(
            q.blind,
            choice,
            disabled || !heard
                ? null
                : (int v) => save(r, choice: v, unsure: r.unsure(page)),
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('不太确定'),
            value: r.unsure(page),
            onChanged: disabled || choice == null || choice < 0
                ? null
                : (bool? v) => save(r, choice: choice, unsure: v ?? false),
          ),
          TextButton(
            onPressed: disabled ? null : () => save(r, choice: -1),
            child: const Text('标为跳过'),
          ),
          if (page < 2)
            _action('下一段', disabled ? null : () => setState(() => index++)),
          OutlinedButton(
            onPressed: disabled ? null : () => confirm(r),
            child: const Text('交卷'),
          ),
        ]),
      ],
      page: '${r.month}.$page',
    );
  }

  Widget report(ReadingSitting r) {
    final bool due = s.followDue(r);
    final String key = 'follow.${r.month}';
    return _page('${r.month} · 听力报告', <Widget>[
      _box(<Widget>[
        Text(
          '${r.submitted == r.end ? "到时结算" : "已交卷"}　·　${r.reviewOnly ? "已见材料，仅供练习" : "个人模拟"}',
        ),
        _title('答对 ${r.score} / 3 · 用时 ${r.seconds} 秒'),
        Text(
          '未答 ${r.blanks}　跳过 ${r.skips}　不确定 ${r.items.indexed.where(((int, ReadItem) p) => r.unsure(p.$1)).length}',
        ),
        Text(
          r.score == 3
              ? '继续巩固 · ${s.pack.skills[r.priorities.first]}'
              : '先补弱 · ${s.pack.skills[r.priorities.first]}',
        ),
      ], accent: true),
      if (due || s.first(key) != null)
        _action(due ? '到期复测 · 换场景再听' : '查看次日复测', () async {
          await audio.stop();
          if (!mounted) return;
          await _open(
            context,
            _page('换场景再听', <Widget>[
              _ListenExercise(
                s,
                key,
                s.follow(r),
                audio,
                () => Navigator.pop(context),
              ),
            ]),
          );
          if (mounted) setState(() {});
        })
      else
        Text('次日复测 · ${s.dateLabel(s.followDate(r))} 解锁新对话'),
      for (final (int i, ReadItem item) in r.items.indexed)
        _box(<Widget>[
          _title(
            '${i + 1} · ${s.pack.skills[item.skill]}　${r.correct(i) ? "答对" : "待巩固"}',
          ),
          Text(item.ask),
          Text('首答　${_choice(item, r.choice(i))}'),
          Text('答案　${_choice(item, item.answer)}'),
          _Clip(
            audio,
            item as Dialogue,
            key: ValueKey<String>(item.sha),
            reveal: true,
          ),
          _Retell(
            s,
            'retell.${r.month}.$i',
            key: ValueKey<String>('${r.month}.$i'),
          ),
        ]),
      if (r.month != s.month)
        _action('返回本月', () => setState(() => history = null)),
      ...archive(r.month),
    ], page: 'report.${r.month}');
  }
}

class _Retell extends StatelessWidget {
  const _Retell(this.s, this.id, {super.key});
  final ReadingStore s;
  final String id;
  @override
  Widget build(BuildContext context) => TextFormField(
    initialValue: s.note(id),
    maxLines: 3,
    maxLength: 240,
    decoration: const InputDecoration(
      labelText: '复述最终决定、原因或态度',
      helperText: '先说再写 · 仅保存在本机，不评发音',
    ),
    onChanged: (String v) => unawaited(s.saveNote(id, v)),
  );
}
