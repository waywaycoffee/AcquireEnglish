part of 'cambridge_papers_screen.dart';

class _Attempt extends StatefulWidget {
  const _Attempt({
    super.key,
    this.initialPart = 0,
    this.live,
    this.reviewRun,
    this.onAdvance,
    this.onSave,
    this.saveFailed = false,
    required this.paper,
    required this.base,
    required this.prefs,
    required this.store,
    this.onChecked,
    this.previous,
    this.drill,
  });
  final int initialPart;
  final MockRun? live, reviewRun;
  final VoidCallback? onAdvance, onSave;
  final bool saveFailed;
  final PracticePaper paper;
  final String base;
  final SharedPreferences prefs;
  final GuidedPlanStore store;
  final ValueChanged<PartScore>? onChecked;
  final PaperResult? previous;
  final int? drill;
  @override
  State<_Attempt> createState() => _AttemptState();
}

class _AttemptState extends State<_Attempt> {
  PracticePaper get paper => widget.paper;
  late final answers =
      widget.previous?.answers ?? List<String>.filled(paper.count, '');
  late final deadline =
      widget.previous?.deadline ?? now + paper.minutes * 60000;
  late bool done = widget.previous?.done ?? false;
  late int section = widget.drill ?? widget.initialPart;
  late int seconds = ((deadline - now) / 1000).ceil();
  int get now => DateTime.now().millisecondsSinceEpoch;
  Timer? ticker, debounce;
  final scroll = ScrollController();
  bool failed = false;
  bool get drill => widget.drill != null;
  @override
  void initState() {
    super.initState();
    if (!done && !drill) {
      if (seconds <= 0 && widget.live != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) finish();
        });
        return;
      }
      if (seconds <= 0) done = true;
      persist();
      if (!done)
        ticker = Timer.periodic(const Duration(seconds: 1), (_) {
          seconds = ((deadline - now) / 1000).ceil();
          if (seconds <= 0) {
            finish();
          } else {
            setState(() {});
          }
        });
    }
  }

  Future<void> persist() async {
    debounce?.cancel();
    if (drill) return;
    if (widget.live != null) {
      widget.onSave!();
      return;
    }
    try {
      final ok = await widget.prefs.setString(
        paper.storageKey,
        PaperResult(answers, deadline, done).encode(),
      );
      if (done && ok) await recordPractice();
      if (!ok && mounted) setState(() => failed = true);
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  void answer(int i, String value) {
    if (done || !mounted) return;
    if (!drill && now >= deadline) {
      finish();
      return;
    }
    setState(() => answers[i] = value);
    debounce?.cancel();
    debounce = Timer(const Duration(milliseconds: 300), persist);
  }

  @override
  void dispose() {
    ticker?.cancel();
    if (debounce?.isActive == true) persist();
    scroll.dispose();
    super.dispose();
  }

  void go(int n) {
    FocusScope.of(context).unfocus();
    if (scroll.hasClients) scroll.jumpTo(0);
    setState(() => section = n);
  }

  Future<void> recordPractice() async {
    final plan = widget.store.read();
    for (final (i, part) in paper.sections.indexed) {
      if (drill && i != section) continue;
      final score = evaluatePart(part, answers);
      plan.record('${paper.id}:$i', score);
    }
    final ok = await widget.store.save(plan);
    if (!ok && mounted) setState(() => failed = true);
  }

  void finish() {
    if (done) return;
    ticker?.cancel();
    if (widget.live != null) {
      debounce?.cancel();
      widget.onAdvance!();
      return;
    }
    setState(() => done = true);
    if (drill) {
      if (widget.onChecked != null) {
        widget.onChecked!(evaluatePart(paper.sections[section], answers));
      } else {
        unawaited(recordPractice());
      }
    } else {
      persist();
    }
    go(widget.drill ?? 0);
  }

  Future<void> submit() async {
    if (drill) {
      final part = paper.sections[section];
      if (widget.onChecked != null &&
          answers
              .skip(part.start)
              .take(part.keys.length)
              .any((a) => a.trim().isEmpty)) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('还有题目未作答，完成本组后再核对。')));
        return;
      }
      finish();
      return;
    }
    final left = answers.where((a) => a.trim().isEmpty).length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('确认交卷？'),
        content: Text(
          '还有 $left 题未答。未答客观题计错。${widget.live == null ? "" : "交卷后不能返回修改。"}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('继续作答'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('交卷'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) finish();
  }

  Widget imagePage(String path) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: _SheetImage(key: ValueKey(path), url: widget.base + path),
  );
  Widget question(PaperSection s, int i) {
    final q = s.start + i;
    final value = answers[q];
    final item = s.questions.isEmpty ? null : s.questions[i];
    final clip = item?.clip;
    final words = RegExp(
      r"[a-zA-Z]+(?:['-][a-zA-Z]+)*",
    ).allMatches(value).length;
    return Card(
      key: ValueKey('q$q-$done'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '第 ${q + 1} 题',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (item != null) ...[
              if (item.stem.isNotEmpty) Text(item.stem),
              for (final (n, option) in item.options.indexed)
                Text('${"ABCDEFGH"[n]} · $option'),
            ],
            if (s.mode > 0)
              Wrap(
                spacing: 8,
                children: [
                  for (final letter
                      in 'ABCDEFGH'.substring(0, s.mode).split(''))
                    ChoiceChip(
                      label: Text(letter),
                      selected: value == letter,
                      onSelected: done
                          ? null
                          : (yes) => answer(q, yes ? letter : ''),
                    ),
                ],
              )
            else ...[
              if (s.mode < 0) Text(s.keys[i]),
              if (s.mode == -2 && !done)
                _VoiceAnswer(
                  key: ValueKey(q),
                  onText: (text) {
                    _voiceRevision++;
                    answer(
                      q,
                      [value, text].where((t) => t.isNotEmpty).join(" "),
                    );
                  },
                ),
              if (s.mode == -2 && !done) const Text('可直接手填，也可录音后转写。转写完成再切换部分。'),
              TextFormField(
                key: ValueKey(
                  s.mode == -2 ? 'transcript-$q-${_voiceRevision}' : 'input$q',
                ),
                initialValue: value,
                readOnly: done,
                minLines: s.mode < 0 ? 4 : 1,
                maxLines: s.mode < 0 ? null : 1,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  hintText: s.mode < 0 ? '输入英文作答' : '填入答案',
                  border: const OutlineInputBorder(),
                ),
                onChanged: (text) => answer(q, text),
              ),
              if (s.mode < 0) Text('$words 词'),
            ],
            if (done && s.objective)
              Text(
                '${s.accepts(i, value)
                    ? "正确"
                    : value.isEmpty
                    ? "未答"
                    : "答错"} · 参考答案 ${s.keys[i].split("/").first}',
                style: TextStyle(
                  color: s.accepts(i, value)
                      ? Colors.teal
                      : Theme.of(context).colorScheme.error,
                ),
              ),
            if (done && s.mode <= 0 && s.objective && s.keys[i].contains('/'))
              ExpansionTile(
                title: const Text('其他可接受写法'),
                children: [
                  SelectableText(s.keys[i].split('/').skip(1).join(' · ')),
                ],
              ),
            if (done && item != null) ...[
              if (item.explanation.isNotEmpty) Text('解析 · ${item.explanation}'),
              if (item.evidence.isNotEmpty) Text('原文依据 · ${item.evidence}'),
              if (item.distractors.isNotEmpty)
                Text('干扰项 · ${item.distractors}'),
              if (clip != null && clip.$1 < paper.audio.length)
                TextButton.icon(
                  onPressed: () => audioKey.currentState?.playClip(clip),
                  icon: const Icon(Icons.hearing),
                  label: const Text('重听对应片段'),
                ),
            ],
            if (done &&
                !s.objective &&
                value.trim().isNotEmpty &&
                widget.reviewRun != null)
              _Rubric(
                text: value,
                prompt: [s.keys[i], if (item != null) item.stem].join(' '),
                oral: s.mode == -2,
                level: paper.id.substring(0, 3),
                run: widget.reviewRun!,
                id: '${paper.id}:$q',
                onSave: widget.onSave!,
              ),
            if (done && !s.objective && value.trim().isNotEmpty)
              _Feedback(
                text: value,
                prompt: s.keys[i],
                oral: s.mode == -2,
                level: paper.id.substring(0, 3),
              ),
          ],
        ),
      ),
    );
  }

  final audioKey = GlobalKey<_AudioState>();
  int _voiceRevision = 0;
  @override
  Widget build(BuildContext context) {
    final sections = paper.sections;
    final s = sections[section];
    final wrong = paper.errors(answers);
    final total = drill
        ? (s.objective ? s.keys.length : 0)
        : paper.objectiveCount;
    final errors = drill
        ? wrong.where((i) => i >= s.start && i < s.start + s.keys.length).length
        : wrong.length;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          '${paper.title} · ${done
              ? "复盘"
              : drill
              ? "专项"
              : "计时"}',
        ),
        actions: [
          if (!done && !drill)
            Center(
              child: Text(
                '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, "0")}',
              ),
            ),
          if (!done)
            TextButton(onPressed: submit, child: Text(drill ? '核对' : '交卷')),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (widget.live != null)
              Text(
                '整套模考 · 第 ${widget.live!.current + 1} / ${widget.live!.rows.length} 卷 · 退出仍计时',
              ),
            if (failed || widget.saveFailed) const Text('本机保存失败，请在当前页完成。'),
            if (done && total > 0)
              Text('客观题 ${total - errors} / $total · 填空按已收录写法整题判分'),
            if (!drill)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final (n, p) in sections.indexed)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: ChoiceChip(
                          selected: n == section,
                          onSelected: (_) => go(n),
                          label: Text(
                            'P${n + 1} · ${done && p.objective ? p.keys.length - wrong.where((q) => q >= p.start && q < p.start + p.keys.length).length : answers.skip(p.start).take(p.keys.length).where((a) => a.trim().isNotEmpty).length}/${p.keys.length}',
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            if (paper.audio.isNotEmpty)
              _AudioBar(
                key: audioKey,
                live: widget.live,
                onSave: widget.onSave,
                urls: [for (final track in paper.audio) widget.base + track],
                initial: drill && paper.audio.length == sections.length
                    ? section
                    : 0,
              ),
            Expanded(
              child: ListView(
                controller: scroll,
                padding: const EdgeInsets.all(12),
                children: [
                  Text(s.title, style: Theme.of(context).textTheme.titleLarge),
                  if (widget.live == null) Text(s.tip),
                  if (s.passage.isNotEmpty) SelectableText(s.passage),
                  if (s.pages.isNotEmpty) const Text('点图放大 · 可双指缩放'),
                  for (final page in s.pages) imagePage(page),
                  for (int i = 0; i < s.keys.length; i++) question(s, i),
                  if (done && paper.script.isNotEmpty)
                    ExpansionTile(
                      title: const Text('查看听力原文'),
                      children: paper.script.map(imagePage).toList(),
                    ),
                  if (!drill && section + 1 < sections.length)
                    FilledButton(
                      onPressed: () => go(section + 1),
                      child: const Text('下一部分'),
                    )
                  else if (done)
                    FilledButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(
                        widget.reviewRun == null ? '返回备考中心' : '返回成绩单',
                      ),
                    )
                  else
                    FilledButton(
                      onPressed: submit,
                      child: Text(drill ? '核对答案' : '提交本卷'),
                    ),
                  const SizedBox(height: 35),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SheetImage extends StatefulWidget {
  const _SheetImage({super.key, required this.url});
  final String url;
  @override
  State<_SheetImage> createState() => _ImageState();
}

class _ImageState extends State<_SheetImage> {
  int retry = 0;
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: () => showDialog<void>(
      context: context,
      builder: (ctx) => Dialog.fullscreen(
        child: SafeArea(
          child: Stack(
            children: [
              Positioned.fill(
                child: InteractiveViewer(
                  maxScale: 6,
                  child: Image.network(widget.url, fit: BoxFit.contain),
                ),
              ),
              const Positioned(top: 4, right: 4, child: CloseButton()),
            ],
          ),
        ),
      ),
    ),
    child: Image.network(
      widget.url,
      key: ValueKey(retry),
      fit: BoxFit.fitWidth,
      loadingBuilder: (_, child, p) =>
          p == null ? child : const LinearProgressIndicator(),
      errorBuilder: (_, error, stack) => TextButton(
        onPressed: () => setState(() => retry++),
        child: const Text('题页加载失败 · 重试'),
      ),
    ),
  );
}

class _AudioBar extends StatefulWidget {
  final MockRun? live;
  final VoidCallback? onSave;
  const _AudioBar({
    super.key,
    this.live,
    this.onSave,
    required this.urls,
    required this.initial,
  });
  final List<String> urls;
  final int initial;
  @override
  State<_AudioBar> createState() => _AudioState();
}

class _AudioState extends State<_AudioBar> {
  late int track = widget.live?.track ?? widget.initial;
  bool clipMode = false;
  bool get locked => widget.live != null;
  @override
  void initState() {
    super.initState();
    if (locked && track < widget.urls.length)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) play();
      });
  }

  Future<void> playClip((int, int, int) clip) async {
    if (locked || busy) return;
    track = clip.$1;
    await play(change: true, clip: clip);
  }

  Player? player;
  bool playing = false, busy = false;
  String? error;
  Future<void> play({bool change = false, (int, int, int)? clip}) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final fresh = player == null;
      final p = player ??= Player();
      if (fresh) {
        final live = widget.live;
        final paperIndex = live?.current;
        if (live != null) {
          final index = live.current;
          p.stream.position.listen((v) {
            if (!mounted ||
                index != live.current ||
                busy ||
                v.inMilliseconds <= live.position)
              return;
            final last = live.position;
            live.position = v.inMilliseconds;
            if (last ~/ 2000 != live.position ~/ 2000) widget.onSave!();
          });
        }
        p.stream.playing.listen((v) {
          if (mounted) setState(() => playing = v);
        });
        p.stream.error.listen((e) {
          if (mounted) setState(() => error = '音频加载失败，请重试');
        });
        p.stream.completed.listen((v) {
          if (!v || !mounted || clipMode || error != null) return;
          if (live != null) {
            if (live.current != paperIndex || track >= widget.urls.length)
              return;
            live.position = 0;
            live.track = track + 1;
            widget.onSave!();
            if (live.track == widget.urls.length) {
              setState(() => track = live.track);
              return;
            }
          }
          if (track + 1 < widget.urls.length) {
            track++;
            play(change: true);
          }
        });
      }
      if (fresh || change || p.state.completed) {
        clipMode = clip != null;
        await p.open(
          Media(
            widget.urls[track],
            start: clip != null
                ? Duration(milliseconds: clip.$2)
                : locked
                ? Duration(milliseconds: widget.live!.position)
                : null,
            end: clip == null ? null : Duration(milliseconds: clip.$3),
          ),
        );
      } else {
        await p.playOrPause();
      }
    } catch (_) {
      error = '播放失败，请重试';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => locked
      ? Row(
          children: [
            const Icon(Icons.headphones),
            Expanded(
              child: Text(
                error ??
                    (track >= widget.urls.length
                        ? '听力播放完毕'
                        : '顺序播放 · ${track + 1}/${widget.urls.length}'),
              ),
            ),
            if (!busy &&
                track < widget.urls.length &&
                (!playing || error != null))
              TextButton(
                onPressed: () => play(change: true),
                child: const Text('继续播放'),
              ),
          ],
        )
      : Row(
          children: [
            IconButton(
              onPressed: busy ? null : () => play(change: error != null),
              icon: Icon(playing ? Icons.pause : Icons.play_arrow),
            ),
            if (widget.urls.length > 1)
              DropdownButton<int>(
                value: track,
                items: [
                  for (int i = 0; i < widget.urls.length; i++)
                    DropdownMenuItem(value: i, child: Text('音轨 ${i + 1}')),
                ],
                onChanged: busy
                    ? null
                    : (n) {
                        if (n != null) {
                          track = n;
                          play(change: true);
                        }
                      },
              ),
            Expanded(
              child: error != null
                  ? Text(error!)
                  : player == null
                  ? const Text('播放配套录音')
                  : StreamBuilder<Duration>(
                      stream: player!.stream.position,
                      builder: (context, snapshot) {
                        final length = player!.state.duration.inSeconds;
                        final pos = snapshot.data?.inSeconds ?? 0;
                        return Slider(
                          value: pos.clamp(0, length).toDouble(),
                          max: length.toDouble(),
                          onChanged: (v) =>
                              player!.seek(Duration(seconds: v.round())),
                        );
                      },
                    ),
            ),
          ],
        );
}
