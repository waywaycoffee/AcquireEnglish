part of 'reading_path.dart';

class _TopicPage extends StatefulWidget {
  const _TopicPage(this.progress, this.factory, this.base, this.ask);
  final SkillProgress progress;
  final ListeningAudioFactory factory;
  final String base;
  final AskReadingTutor ask;
  @override
  State<_TopicPage> createState() => _TopicState();
}

class _TopicState extends State<_TopicPage> with _AudioOwner<_TopicPage> {
  SkillProgress get p => widget.progress;
  @override
  ListeningAudioFactory get factory => widget.factory;
  bool busy = false;
  int get n => p.level == CambridgeLevelId.fce
      ? 6
      : p.level == CambridgeLevelId.pet
      ? 4
      : 5;
  int get step => p.stage;
  Future<void> next(int current) async {
    if (busy || current != step) return;
    setState(() => busy = true);
    try {
      await audio.stop();
      if (p.finished) {
        await p.review();
      } else if (current == n - 1) {
        await p.finish();
      } else {
        await p.advance(current);
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget quiz(int index) {
    final int i = step;
    final String id = '${p.key}.q$index';
    return _Practice(
      p.store,
      id,
      p.items[index],
      key: ValueKey<String>(id),
      advance: p.finished ? '记录复测' : '继续学习',
      onNext: () => next(i),
    );
  }

  Widget listen(int clip) {
    final int i = step;
    return _ListenExercise(
      p.store,
      '${p.key}.sound$clip',
      dialogues[p.level]![clip],
      audio,
      () => next(i),
      key: ValueKey<int>(clip),
    );
  }

  Widget gap(int i) {
    final int current = step;
    return _Rewrite(p, i, () => next(current), key: ValueKey<int>(i));
  }

  Widget speak(String id, String prompt, String example) {
    final int i = step;
    return _box(<Widget>[
      _title('先口头表达，再写下你说的话'),
      Text(prompt),
      _Retell(p.store, '${p.key}.$id', key: ValueKey<String>(id)),
      const Text('只记录内容，不评发音。'),
      ExpansionTile(
        title: const Text('说完查看示例'),
        children: <Widget>[Text(example)],
      ),
      _action('我已完成口头表达', busy ? null : () => next(i)),
    ]);
  }

  Widget letter(WritingPrompt q) {
    final int i = step;
    return _Compose(p, q, widget.ask, () => next(i));
  }

  List<Widget> learning() {
    if (p.finished) {
      return <Widget>[
        _title(p.weekly ? '七日复测 · 换一个情境' : '次日复测 · 独立作答'),
        if (p.level == CambridgeLevelId.fce)
          gap(p.weekly ? 3 : 2)
        else if (p.level == CambridgeLevelId.ket &&
            p.store.first('${p.key}.q${p.weekly ? 3 : 2}') != null)
          listen(p.weekly ? 12 : 11)
        else if (p.level == CambridgeLevelId.ket)
          _Practice(
            p.store,
            '${p.key}.q${p.weekly ? 3 : 2}',
            p.items[p.weekly ? 3 : 2],
            advance: '换场景再听',
            onNext: () => setState(() {}),
          )
        else
          quiz(p.weekly ? 3 : 2),
      ];
    }
    switch (p.level) {
      case CambridgeLevelId.ket:
        return switch (step) {
          0 => <Widget>[
            _title('看通知 · 谁需要做什么？'),
            const Text('留意 only、before 和 except 各自限制的对象。'),
            quiz(0),
          ],
          1 => <Widget>[_title('听改期 · 对照前后两个时间'), listen(9)],
          2 => <Widget>[
            _title('写给朋友的确认消息'),
            ExpansionTile(
              title: const Text('核对通知和改期信息'),
              children: <Widget>[
                const Text(ketNotice),
                Text(dialogues[p.level]![9].evidence),
              ],
            ),
            letter(clubMessage),
          ],
          3 => <Widget>[_title('新场馆 · 找出限制对象'), quiz(1)],
          _ => <Widget>[_title('新场馆 · 听清实际开场时间'), listen(10)],
        };
      case CambridgeLevelId.pet:
        return switch (step) {
          0 => <Widget>[_title('对照两段推荐 · 三个条件都满足吗？'), quiz(0)],
          1 => <Widget>[
            _box(<Widget>[const Text(petProfile), const Text(petAdvice)]),
            speak(
              'spoken',
              'Why would you recommend one class and reject the other? What if Nora already knew how to make pots?',
              'Clay Corner includes a tutor and all the materials. Open Studio costs less but expects experience. If Nora already had clay and knew what to do, she could consider it.',
            ),
          ],
          2 => <Widget>[
            const ExpansionTile(
              title: Text('回看 Nora 的要求与两段推荐'),
              children: <Widget>[Text(petProfile), Text(petAdvice)],
            ),
            letter(activityMail),
          ],
          _ => <Widget>[_title('新人物 · 换一组活动'), quiz(1)],
        };
      case CambridgeLevelId.fce:
        return switch (step) {
          0 => <Widget>[_title('读两种通勤观点'), quiz(0)],
          1 => <Widget>[
            _title('整理搭配'),
            const Text(
              'door to door · 从出发地到目的地　\nrush hour · 高峰时间　\nput somebody off · 让人打消念头',
            ),
            quiz(1),
          ],
          2 => <Widget>[const _MorphIntro(), _WordForm(p, () => next(2))],
          3 => <Widget>[gap(0)],
          4 => <Widget>[gap(1)],
          _ => <Widget>[
            _title('比较两幅照片 · 城市通勤'),
            for (final (int i, String hash) in const <String>[
              'aca6b1d6811be6ebef42595d685a5938485817cc6105e836bb15675a7ddb956a',
              '435470cdc4b54474e063cc5bff05e775cc6ae3693de12df899b5b06188c2c353',
            ].indexed)
              _Photo(
                '${widget.base}$hash.jpg',
                i == 0
                    ? 'A · 哥本哈根的自行车 · Daderot / CC0'
                    : 'B · 新宿站等车的人们 · Redd Angelo / CC0',
              ),
            speak(
              'spoken',
              'Compare the two photographs. Why might commuters prefer each option? Which would you choose on a rainy day, and why?',
              'Both show ways to get around a city. Cyclists can leave whenever they choose, whereas train passengers depend on a timetable. In heavy rain I would take the train, even if I had to wait.',
            ),
          ],
        };
    }
  }

  List<Widget> summary() {
    final bool ket = p.level == CambridgeLevelId.ket;
    final int? day = p.due;
    return <Widget>[
      _box(<Widget>[
        _title(day == null ? '七日复测已记录' : '下次复测 · ${p.store.dateLabel(day)}'),
        const Text('新材料到期后开放。复习保留首答，表达任务与客观题分开记录。'),
        if (p.level != CambridgeLevelId.fce)
          for (final (int i, ReadItem q) in p.items.indexed)
            if (p.store.first('${p.key}.q$i') case final ReadingAnswer a?)
              ExpansionTile(
                title: Text('${a.label} · ${q.ask}'),
                children: <Widget>[
                  Text(q.text),
                  Text('首答　${_choice(q, a.choice)}'),
                  Text('依据　${q.why}'),
                ],
              ),
        if (ket)
          for (final int i in <int>[9, 10, 11, 12])
            if (p.store.first('${p.key}.sound$i') case final ReadingAnswer a?)
              ExpansionTile(
                title: Text('听力 · ${a.label}'),
                children: <Widget>[
                  _Clip(audio, dialogues[p.level]![i], reveal: true),
                ],
              ),
        if (p.level == CambridgeLevelId.fce) ...<Widget>[
          Text('词形变化首答　${p.value("morph")}'),
          for (final (int i, Transformation t) in transformations.indexed)
            if (p.value('first$i').isNotEmpty)
              ExpansionTile(
                title: Text('${t.keyword} · ${p.value("first$i")}'),
                children: <Widget>[
                  Text(t.check(p.value('first$i')).reason),
                  Text('参考　${t.accept.join(" / ")}'),
                  if (p.value('teacher$i').isNotEmpty)
                    Text('老师核对记录　${p.value("teacher$i")}'),
                ],
              ),
        ] else ...<Widget>[
          _title('写作 · 对照两稿'),
          Text('初稿\n${p.value("original")}'),
          Text('修订稿\n${p.value("revision")}'),
          Text(p.value('feedback')),
        ],
        if (p.value('spoken').isNotEmpty) Text('表达记录　${p.value("spoken")}'),
      ], accent: true),
      _action('返回学习计划', () => Navigator.pop(context)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final bool review = p.dueNow;
    return _page(p.title, <Widget>[
      if (!p.finished) ...<Widget>[
        Text('${p.level.name.toUpperCase()} · 第 ${step + 1} / $n 步'),
        LinearProgressIndicator(value: (step + 1) / n),
      ],
      if (p.pending.isNotEmpty) _TeacherQueue(p, () => setState(() {})),
      if (!p.finished || review) ...learning() else ...summary(),
    ], page: '$step.${p.finished}.${p.weekly}.$review');
  }
}

class _Photo extends StatefulWidget {
  const _Photo(this.url, this.caption);
  final String url;
  final String caption;
  @override
  State<_Photo> createState() => _PhotoState();
}

class _PhotoState extends State<_Photo> {
  int attempt = 0;
  @override
  Widget build(BuildContext context) => _box(<Widget>[
    Image.network(
      widget.url,
      key: ValueKey<int>(attempt),
      cacheWidth: 900,
      fit: BoxFit.contain,
      semanticLabel: widget.caption,
      errorBuilder: (_, Object e, StackTrace? st) => TextButton(
        onPressed: () => setState(() => attempt++),
        child: const Text('加载照片失败，点此重试'),
      ),
    ),
    Text(widget.caption, style: const TextStyle(fontSize: 12)),
  ]);
}

class _Compose extends StatefulWidget {
  const _Compose(this.p, this.q, this.ask, this.next);
  final SkillProgress p;
  final WritingPrompt q;
  final AskReadingTutor ask;
  final VoidCallback next;
  @override
  State<_Compose> createState() => _ComposeState();
}

class _ComposeState extends State<_Compose> {
  SkillProgress get p => widget.p;
  WritingPrompt get q => widget.q;
  late final TextEditingController draft = TextEditingController(
    text: p.value('draft'),
  );
  late final TextEditingController edit = TextEditingController(
    text: p.value('revision'),
  );
  late final List<int> checked = p
      .value('checks')
      .split(',')
      .map(int.tryParse)
      .whereType<int>()
      .toList();
  bool sending = false;
  @override
  void dispose() {
    draft.dispose();
    edit.dispose();
    super.dispose();
  }

  Future<void> first() async {
    if (draft.text.trim().isEmpty || p.value('original').isNotEmpty) return;
    final String text = draft.text.trim();
    final List<String> missing = q.missing(text, checked);
    await p.save('gaps', missing.join('、'));
    await p.save('original', text);
    await p.save('revision', text);
    if (mounted) setState(() => edit.text = text);
  }

  Future<void> ask() async {
    final String text = edit.text.trim();
    if (sending || text.isEmpty) return;
    setState(() => sending = true);
    String reply;
    try {
      reply =
          (await widget
                  .ask(
                    '请只评估这封练习邮件，不打分。用中文逐项核对要求，引用对应英文，指出漏答、理由和一处改写建议。材料：${q.email ? "$petProfile $petAdvice" : ketNotice + dialogues[CambridgeLevelId.ket]![9].evidence} 提示：${q.brief} 草稿：$text',
                  )
                  .timeout(const Duration(seconds: 18)))
              .trim();
      if (reply.isEmpty) throw const FormatException();
    } catch (_) {
      reply = '点评暂不可用，两稿已保留。可以重试。';
    }
    if (p.value('revision').trim() == text) await p.save('feedback', reply);
    if (mounted) setState(() => sending = false);
  }

  @override
  Widget build(BuildContext context) {
    final bool revise = p.value('original').isNotEmpty;
    final String text = revise ? edit.text : draft.text;
    final List<String> missing = q.missing(text, checked);
    final bool changed =
        text.trim() != p.value('original') && text.trim().isNotEmpty;
    return _box(<Widget>[
      _title(
        revise
            ? '核对与修订'
            : q.email
            ? '给 Nora 回信'
            : '写确认消息',
      ),
      Text(q.brief),
      if (revise) ...<Widget>[
        Text('初稿\n${p.value("original")}'),
        Text(
          p.value('gaps').isEmpty ? '初稿已自查全部提示。' : '初稿待补　${p.value("gaps")}',
        ),
        const Text('修改一句，检查是否把信息交代清楚。'),
      ],
      TextField(
        key: ValueKey<bool>(revise),
        controller: revise ? edit : draft,
        enabled: !sending,
        minLines: 4,
        maxLines: 10,
        maxLength: 1800,
        decoration: InputDecoration(labelText: revise ? '修订稿' : '初稿'),
        onChanged: (String v) {
          unawaited(p.save(revise ? 'revision' : 'draft', v));
          if (revise) unawaited(p.save('feedback', ''));
          setState(() {});
        },
      ),
      Text(
        '已写 ${RegExp("[a-zA-Z]+(?:[’'-][a-zA-Z]+)*").allMatches(text).length} 词 · 仅供参考',
      ),
      _title('逐项自查 · 勾选已写到的内容'),
      for (final (int i, String item) in q.points.indexed)
        CheckboxListTile(
          value: checked.contains(i),
          contentPadding: EdgeInsets.zero,
          title: Text(item),
          onChanged: (bool? v) {
            setState(() {
              if (v ?? false) {
                checked.add(i);
              } else {
                checked.remove(i);
              }
            });
            unawaited(p.save('checks', checked.join(',')));
          },
        ),
      if (!revise)
        _action('保存初稿，检查漏答', text.trim().isEmpty ? null : first)
      else ...<Widget>[
        Text(missing.isEmpty ? '已自查全部提示。' : '还有 ${missing.join("、")} 未核对。'),
        if (q.email)
          Text(
            q.reasonPresent(text)
                ? '已找到可能的理由连接词，请核实理由是否贴合 Nora 的要求。'
                : '未找到常见理由连接词，请确认是否写清原因。',
          ),
        ExpansionTile(
          title: const Text('参考回复'),
          children: <Widget>[Text(q.example)],
        ),
        const Text('两稿保存在本机。点 AI 点评会发送材料和当前修订稿，不计客观分。'),
        TextButton(
          onPressed: sending || text.trim().isEmpty ? null : ask,
          child: Text(sending ? '正在核对…' : 'AI 点评修订稿'),
        ),
        if (p.value('feedback').isNotEmpty) Text(p.value('feedback')),
        _action(
          '保存修订，挑战新题',
          changed && missing.isEmpty && !sending ? widget.next : null,
        ),
      ],
    ]);
  }
}

class _MorphIntro extends StatelessWidget {
  const _MorphIntro();
  @override
  Widget build(BuildContext context) => _title('词形变化 · 根据句法选择词性');
}

class _WordForm extends StatefulWidget {
  const _WordForm(this.p, this.next);
  final SkillProgress p;
  final VoidCallback next;
  @override
  State<_WordForm> createState() => _FormState();
}

class _FormState extends State<_WordForm> {
  late String text = widget.p.value('morphDraft');
  String message = '';
  @override
  Widget build(BuildContext context) => _box(<Widget>[
    const Text(
      'The ___ of the rail service has improved since last year.\n\nRELIABLE',
    ),
    TextFormField(
      initialValue: text,
      decoration: const InputDecoration(labelText: '填入一个词'),
      onChanged: (String v) {
        setState(() => text = v);
        unawaited(widget.p.save('morphDraft', v));
      },
    ),
    if (message.isNotEmpty) Text(message),
    _action(
      '核对词形',
      text.trim().isEmpty
          ? null
          : () async {
              if (widget.p.value('morph').isEmpty) {
                await widget.p.save('morph', text.trim());
              }
              if (mounted) {
                setState(
                  () => message = normalizeGap(text) == 'reliability'
                      ? '正确 · 这里需要名词 reliability。'
                      : '再看 The 和 of 之间，需要名词。把 -able 换成 -ability。',
                );
              }
            },
    ),
    if (message.isNotEmpty && normalizeGap(text) == 'reliability')
      _action('开始关键词改写', widget.next),
  ]);
}

class _Rewrite extends StatefulWidget {
  const _Rewrite(this.p, this.i, this.next, {super.key});
  final SkillProgress p;
  final int i;
  final VoidCallback next;
  @override
  State<_Rewrite> createState() => _GapState();
}

class _GapState extends State<_Rewrite> {
  SkillProgress get p => widget.p;
  int get i => widget.i;
  late final Transformation t = transformations[i];
  late String value = p.value('gap$i');
  late String reason = p.value('reason$i');
  late Verdict? checked = p.value('accepted$i').isEmpty
      ? null
      : t.check(p.value('accepted$i'));
  bool busy = false;
  @override
  Widget build(BuildContext context) {
    final bool recorded = checked != null && checked!.mark != Mark.retry;
    return _box(<Widget>[
      _title('Part 4 · 关键词改写'),
      const Text('保持原意和关键词原形，只填横线内 2–5 个词。'),
      _title(t.original),
      Chip(label: Text(t.keyword)),
      Text(t.target, style: const TextStyle(fontSize: 18, height: 1.5)),
      TextFormField(
        initialValue: value,
        maxLength: 90,
        enabled: !busy && !recorded,
        decoration: const InputDecoration(labelText: '填入缺失部分'),
        onChanged: (String v) {
          setState(() {
            value = v;
            checked = null;
          });
          unawaited(p.save('gap$i', v));
        },
      ),
      if (checked != null) Text(checked!.reason),
      if (!recorded)
        _action(
          '核对改写',
          busy || value.trim().isEmpty
              ? null
              : () async {
                  setState(() => busy = true);
                  await p.recordGap(i, value);
                  final Verdict check = t.check(value);
                  if (check.mark != Mark.retry) {
                    await p.save('accepted$i', value);
                  }
                  if (mounted) {
                    setState(() {
                      busy = false;
                      checked = check;
                    });
                  }
                },
        )
      else ...<Widget>[
        Text('首答　${p.value("first$i")}'),
        Text('参考　${t.accept.join(" / ")}'),
        if (i == 0)
          TextFormField(
            initialValue: reason,
            maxLines: 2,
            maxLength: 220,
            decoration: const InputDecoration(labelText: '为什么这里要用 for？'),
            onChanged: (String v) {
              setState(() => reason = v);
              unawaited(p.save('reason$i', v));
            },
          ),
        _action('继续学习', i == 0 && reason.trim().isEmpty ? null : widget.next),
      ],
    ]);
  }
}

class _TeacherQueue extends StatelessWidget {
  const _TeacherQueue(this.p, this.refresh);
  final SkillProgress p;
  final VoidCallback refresh;
  @override
  Widget build(BuildContext context) => _box(<Widget>[
    _title('待复核 · ${p.pending.length} 条'),
    const Text('本机保留原答，请老师当面核对。复核备注不更改首答。'),
    for (final int i in p.pending)
      ExpansionTile(
        title: Text(transformations[i].original),
        children: <Widget>[
          Text(transformations[i].target),
          Text('待复核答案　${p.value("accepted$i")}'),
          Text('参考　${transformations[i].accept.join(" / ")}'),
          TextFormField(
            maxLength: 300,
            decoration: const InputDecoration(labelText: '记录老师意见，按完成保存'),
            onFieldSubmitted: (String v) async {
              if (v.trim().isEmpty) return;
              await p.save('teacher$i', v.trim());
              refresh();
            },
          ),
        ],
      ),
  ], accent: true);
}
