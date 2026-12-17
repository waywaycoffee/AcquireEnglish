part of 'ai_tutor_photo_chat_screen.dart';

Future<PhotoAlbum> _album(String account) async =>
    PhotoAlbum(await getApplicationSupportDirectory(), account);

class _AlbumView extends ConsumerStatefulWidget {
  const _AlbumView(this.account);
  final String account;
  @override
  ConsumerState<_AlbumView> createState() => _AlbumState();
}

class _AlbumState extends ConsumerState<_AlbumView> {
  late Future<List<AlbumShot>> data = load();
  Future<List<AlbumShot>> load() async => (await _album(widget.account)).list();
  @override
  Widget build(BuildContext context) {
    final same = ref.watch(studyAccountProvider) == widget.account;
    return Scaffold(
      appBar: AppBar(title: const Text('实景回忆册')),
      body: !same
          ? const Center(child: Text('账号已切换'))
          : FutureBuilder<List<AlbumShot>>(
              future: data,
              builder: (ctx, s) {
                if (s.hasError) return const Center(child: Text('无法读取本机照片'));
                if (!s.hasData)
                  return const Center(child: CircularProgressIndicator());
                final rows = s.data!;
                if (rows.isEmpty)
                  return const Center(child: Text('拍照后进入「实景英语」，点书签保存到本机'));
                final records = ref.watch(dailyReviewProvider).records;
                final library = ref.watch(chunkLibraryProvider);
                final now = ref.watch(reviewClockProvider)();
                final due = {
                  for (final r in records.values)
                    if (!r.isNew &&
                        !r.card.due.isAfter(now) &&
                        r.key.startsWith('phrase:'))
                      r.key.substring(7),
                };
                final ranked = [
                  for (final row in rows)
                    (
                      shot: row,
                      matched: photoMatches(
                        library,
                        row.labels.map((l) => l.word).toList(),
                      ).where((c) => due.contains(c.cardId)).length,
                    ),
                ];
                ranked.sort(
                  (a, b) => b.matched.compareTo(a.matched) != 0
                      ? b.matched.compareTo(a.matched)
                      : b.shot.path.compareTo(a.shot.path),
                );
                return ListView(
                  children: [
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('仅保存在这台设备 · 优先显示有到期表达的照片'),
                    ),
                    for (final r in ranked)
                      ListTile(
                        leading: Image.file(
                          File(r.shot.path),
                          width: 60,
                          height: 60,
                          fit: BoxFit.cover,
                        ),
                        title: Text(
                          r.shot.labels.take(4).map((l) => l.word).join(' · '),
                        ),
                        subtitle: Text(
                          r.matched > 0 ? '有 ${r.matched} 个表达到期' : '重新看图练习',
                        ),
                        onTap: () => Navigator.pop(context, r.shot),
                        trailing: IconButton(
                          tooltip: '删除本机副本',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () async {
                            final yes = await showDialog<bool>(
                              context: context,
                              builder: (d) => AlertDialog(
                                title: const Text('删除这张练习照片？'),
                                content: const Text('原图和复习进度会保留。'),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(d, false),
                                    child: const Text('取消'),
                                  ),
                                  TextButton(
                                    onPressed: () => Navigator.pop(d, true),
                                    child: const Text('删除'),
                                  ),
                                ],
                              ),
                            );
                            if (yes == true && mounted) {
                              try {
                                await (await _album(
                                  widget.account,
                                )).remove(r.shot);
                                if (mounted) setState(() => data = load());
                              } catch (_) {
                                if (mounted)
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(content: Text('删除失败，请重试')),
                                  );
                              }
                            }
                          },
                        ),
                      ),
                  ],
                );
              },
            ),
    );
  }
}

enum _Play {
  listen('听音找物'),
  action('动作挑战'),
  correct('帮 Mia 纠错'),
  move('拖动物品'),
  compare('找不同'),
  hunt('家庭寻宝');

  const _Play(this.title);
  final String title;
}

class PhotoSceneLab extends ConsumerStatefulWidget {
  const PhotoSceneLab({
    super.key,
    required this.path,
    required this.labels,
    required this.account,
    this.archived = false,
  });
  final String path, account;
  final List<SceneWordLabel> labels;
  final bool archived;
  @override
  ConsumerState<PhotoSceneLab> createState() => _LabState();
}

class _LabState extends ConsumerState<PhotoSceneLab> {
  int index = 0, level = 0, round = 0;
  bool saving = false, saved = false;
  _Play? game;
  final teacher = MiaSpeech();

  Map<String, String> loadClips() {
    final result = <String, String>{};
    final needed = <String>{
      ...words,
      for (final w in words) ...w.split(RegExp(r'[ -]+')),
    };
    for (final book in ref.read(syllabusBooksProvider).all) {
      for (final w in book.words) {
        final key = w.word.toLowerCase().trim();
        if (!needed.contains(key)) continue;
        final url = w.audioUs.isEmpty ? w.audioUk : w.audioUs;
        if (url.startsWith('https://') || url.startsWith('http://')) {
          result[key] = url;
          needed.remove(key);
          if (needed.isEmpty) return result;
        }
      }
    }
    return result;
  }

  final player = WordPronunciationService();
  int ticket = 0;
  bool loading = false, reading = false;
  final used = <String, String>{};
  void cancelVoice() {
    ticket++;
    loading = false;
    reading = false;
    teacher.stop();
    unawaited(player.stop());
  }

  String feedback = '';
  bool won = false;
  bool hint = false;
  bool get safe => !cautiousPhoto(words);
  late final words = widget.labels
      .map((l) => l.word.toLowerCase())
      .toSet()
      .toList();
  late final labels = [
    for (final w in words)
      widget.labels.firstWhere((l) => l.word.toLowerCase() == w),
  ];
  String get word => words[index];
  int get target => (index + round) % words.length;
  String get goal => words[target];
  late final photo = File(widget.path);
  @override
  void dispose() {
    cancelVoice();
    super.dispose();
  }

  void message(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  void start(_Play? mode, {bool next = false}) {
    cancelVoice();
    setState(() {
      game = mode;
      round = next ? round + 1 : 0;
      won = false;
      hint = false;
      feedback = '';
    });
    if (mode == _Play.listen) unawaited(listen());
  }

  Future<void> listen() async {
    cancelVoice();
    final n = ticket;
    final label = goal;
    bool current() => mounted && ticket == n && game == _Play.listen;
    setState(() {
      loading = true;
      if (!won) feedback = '';
    });
    try {
      await playPhotoLabel(
        label,
        clips: {...loadClips(), ...used},
        current: current,
        cached: (key) =>
            GameSpeech.audio(ref.read(aliyunSpeechServiceProvider), key, null),
        play: (key, url) async {
          if (!current()) return;
          teacher.prepare(key);
          await player.playRecordingOnly(
            key,
            recordedUrl: url,
            onAudioDuration: (duration) {
              if (current()) teacher.duration(duration);
            },
            onAudioPosition: (position) {
              if (!current()) return;
              teacher.position(position);
              if (!reading && position > Duration.zero)
                setState(() => reading = true);
            },
          );
          if (current()) used[key] = url;
        },
      );
    } catch (_) {
      if (current() && !won)
        setState(() {
          hint = true;
          feedback = '录音暂不可用，可重试或看词找物';
        });
    } finally {
      if (current()) {
        teacher.stop();
        setState(() {
          loading = false;
          reading = false;
        });
      }
    }
  }

  void answer(bool ok) {
    if (won) return;
    if (ok && game == _Play.listen) cancelVoice();
    setState(() {
      won = ok;
      feedback = ok ? 'Great job! · 挑战成功' : '再观察一下，换一个试试';
    });
    if (ok && !MediaQuery.disableAnimationsOf(context))
      HapticFeedback.lightImpact();
  }

  Future<void> save() async {
    setState(() => saving = true);
    try {
      final album = await _album(widget.account);
      if ((await album.list()).length >= 20) {
        if (mounted) message('本机已存 20 张，请先在回忆册删除旧照片');
        return;
      }
      await album.save(widget.path, labels);
      if (mounted) {
        saved = true;
        message('已保存到本机回忆册');
      }
    } catch (_) {
      if (mounted) message('保存失败，请检查本机空间');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> talk(ChunkSense c) async {
    final selected = labels[index].word.toLowerCase();
    final ordered = <String>{selected, ...words}.take(3).toList();
    final plan = PhotoLesson(
      widget.path,
      ordered,
      () => [],
      sense: nextSceneExample(c, widget.account),
      level: level,
      hazard: !safe,
    );
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ReadingCompanionScreen(
          materialId: 'photo-${DateTime.now().millisecondsSinceEpoch}',
          source: '实景英语',
          chunkText: ordered.join(', '),
          conversation: true,
          photoLesson: plan,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(studyAccountProvider) != widget.account)
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('账号已切换，请重新打开')),
      );
    final lib = ref.watch(chunkLibraryProvider);
    final records = ref.watch(dailyReviewProvider).records;
    final now = ref.watch(reviewClockProvider)();
    final due = {
      for (final r in records.values)
        if (!r.isNew && !r.card.due.isAfter(now) && r.key.startsWith('phrase:'))
          r.key.substring(7),
    };
    final matches = safe ? photoMatches(lib, [word], due: due) : <ChunkSense>[];
    final front = lib.byCard['phrase-chunk-v1-front'];
    if (safe && words.length > 1 && front != null)
      matches.insert(due.contains(front.cardId) ? 0 : matches.length, front);
    final theme = Theme.of(context);
    final available = lib.lessons
        .where((c) => c.id.startsWith('ext.factory.') && c.skill != null)
        .toList();
    final mode = game;
    return Scaffold(
      appBar: AppBar(
        title: Text(mode?.title ?? '实景英语'),
        leading: BackButton(
          onPressed: () => mode == null ? Navigator.pop(context) : start(null),
        ),
        actions: [
          if (available.isNotEmpty && safe && mode == null)
            IconButton(
              tooltip: '更多场景表达',
              icon: const Icon(Icons.menu_book_outlined),
              onPressed: () => Navigator.push<void>(
                context,
                MaterialPageRoute<void>(builder: (_) => _MoreScenes(available)),
              ),
            ),
          if (!widget.archived)
            IconButton(
              tooltip: '保存缩略图到本机回忆册',
              onPressed: saved || saving ? null : save,
              icon: Icon(saved ? Icons.bookmark : Icons.bookmark_add_outlined),
            ),
        ],
      ),
      body: SafeArea(
        child: PopScope(
          canPop: mode == null,
          onPopInvokedWithResult: (pop, _) {
            if (!pop) start(null);
          },
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                child: _PhotoCoachStage(
                  face: CompanionDhFace(
                    speech: teacher,
                    persona: digitalHumanById('mia'),
                    motion: won
                        ? CoachMotion.celebrating
                        : reading
                        ? CoachMotion.speaking
                        : feedback.isEmpty
                        ? CoachMotion.listening
                        : CoachMotion.encouraging,
                    viseme: CoachViseme.closed,
                    motionEnabled: !MediaQuery.disableAnimationsOf(context),
                  ),
                  name: 'Mia',
                  title: won
                      ? 'Great job!'
                      : mode != null
                      ? switch (mode) {
                          _Play.listen => 'Listen and find!',
                          _Play.correct => 'Am I right?',
                          _Play.action => 'Your turn!',
                          _Play.move => 'Move it!',
                          _Play.compare => 'What changed?',
                          _Play.hunt => 'Let’s explore!',
                        }
                      : matches.isEmpty
                      ? 'Look and listen.'
                      : practiceLine(matches.first, word),
                  caption: mode != null
                      ? (won
                            ? '做得好！'
                            : feedback.isEmpty
                            ? '一起试试吧！'
                            : '别着急，试试看')
                      : matches.isEmpty
                      ? '保持距离，只观察'
                      : '点这里，和我练三轮  ›',
                  onTap: mode == null && matches.isNotEmpty
                      ? () => talk(matches.first)
                      : null,
                ),
              ),
              Expanded(
                child: ListView(
                  key: ValueKey(mode),
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 36),
                  children: [
                    if (mode == null) ...[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(22),
                        child: Image.file(
                          photo,
                          height: MediaQuery.sizeOf(context).height * .22,
                          fit: BoxFit.contain,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text('认识物品 · 点标签换表达', style: theme.textTheme.titleMedium),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (int i = 0; i < words.length; i++)
                            ChoiceChip(
                              selected: index == i,
                              label: Text(
                                '${words[i]} ${labels[i].chinese.length > 10 ? '' : labels[i].chinese}'
                                    .trim(),
                              ),
                              onSelected: (_) => setState(() => index = i),
                            ),
                        ],
                      ),
                      if (!safe) const Text('请保持距离，只看图认词，不靠近或触碰。'),
                      const Divider(),
                      Text('互动挑战', style: theme.textTheme.titleMedium),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final m in _Play.values)
                            if (safe || m == _Play.listen || m == _Play.correct)
                              ActionChip(
                                avatar: Icon(
                                  [
                                    Icons.headphones,
                                    Icons.touch_app_outlined,
                                    Icons.record_voice_over_outlined,
                                    Icons.open_with,
                                    Icons.difference_outlined,
                                    Icons.travel_explore,
                                  ][_Play.values.indexOf(m)],
                                  size: 18,
                                ),
                                label: Text(m.title),
                                onPressed: () => start(m),
                              ),
                        ],
                      ),
                      if (matches.isNotEmpty) ...[
                        const Divider(),
                        Text(
                          '学表达 · ${matches.length} 种用法',
                          style: theme.textTheme.titleMedium,
                        ),
                        Wrap(
                          spacing: 6,
                          children: [
                            for (var i = 0; i < 4; i++)
                              ChoiceChip(
                                label: Text(
                                  ['L0 听懂', 'L1 跟读', 'L2 替换', 'L3 对话'][i],
                                ),
                                selected: level == i,
                                onSelected: (_) => setState(() => level = i),
                              ),
                          ],
                        ),
                        for (final c in matches)
                          Card(
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${due.contains(c.cardId) ? "到期 · " : ""}${c.phrase}  ·  ${c.meaning}',
                                    style: theme.textTheme.titleMedium,
                                  ),
                                  Text(
                                    practiceLine(c, word),
                                    style: theme.textTheme.titleLarge,
                                  ),
                                  if (c.skill != null &&
                                      c.skill!.phases.length > level)
                                    Text(c.skill!.phases[level].hint),
                                  Wrap(
                                    spacing: 8,
                                    children: [
                                      FilledButton.tonal(
                                        onPressed: () => openSceneCard(
                                          context,
                                          [c],
                                          sentence: practiceLine(c, word),
                                          origin: '实景英语 · $word',
                                        ),
                                        child: Text(
                                          due.contains(c.cardId)
                                              ? '到期复习'
                                              : '换例句 · 加入复习',
                                        ),
                                      ),
                                      TextButton(
                                        onPressed: () => talk(c),
                                        child: const Text('和 Mia 练三轮'),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                      if (!widget.archived)
                        TextButton.icon(
                          onPressed: saving || saved ? null : save,
                          icon: const Icon(Icons.bookmark_add_outlined),
                          label: Text(saved ? '已保存到本机' : '保存练习照片和标签到本机'),
                        ),
                    ] else ...[
                      if (mode == _Play.listen &&
                          labels.any((l) => l.source != 'local'))
                        LayoutBuilder(
                          builder: (_, bounds) {
                            final placed = layoutSceneWordLabels(
                              labels: labels
                                  .where((l) => l.source != 'local')
                                  .toList(),
                              canvasSize: Size(bounds.maxWidth, 230),
                              measure: (_) => const Size(48, 48),
                              gap: 4,
                              padding: const EdgeInsetsLike(4, 4, 4, 4),
                            );
                            return SizedBox(
                              height: 230,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  Image.file(photo, fit: BoxFit.cover),
                                  for (final item in placed)
                                    Positioned.fromRect(
                                      rect: item.rect,
                                      child: IconButton.filled(
                                        tooltip: item.label.word,
                                        onPressed: () => answer(
                                          item.label.word.toLowerCase() == goal,
                                        ),
                                        icon: Text(
                                          '${labels.indexOf(item.label) + 1}',
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            );
                          },
                        )
                      else if (mode != _Play.move && mode != _Play.compare)
                        ClipRRect(
                          borderRadius: BorderRadius.circular(18),
                          child: Image.file(
                            photo,
                            height: 184,
                            fit: BoxFit.contain,
                          ),
                        ),
                      ...play(mode),
                      if (feedback.isNotEmpty)
                        Semantics(
                          liveRegion: true,
                          child: AnimatedSwitcher(
                            duration: MediaQuery.disableAnimationsOf(context)
                                ? Duration.zero
                                : const Duration(milliseconds: 200),
                            child: Text(
                              feedback,
                              key: ValueKey(feedback),
                              style: theme.textTheme.titleMedium,
                            ),
                          ),
                        ),
                      if (won)
                        FilledButton(
                          onPressed: () => start(mode, next: true),
                          child: const Text('再来一轮'),
                        ),
                      TextButton(
                        onPressed: () => start(null),
                        child: const Text('返回实景英语'),
                      ),
                      const Text('自由练习不会修改复习进度', textAlign: TextAlign.center),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> play(_Play m) {
    final options = [...words];
    if (options.length == 1) options.add(goal == 'apple' ? 'book' : 'apple');
    final shown = round.isEven ? options[(target + 1) % options.length] : goal;
    final lift = photoMatches(defaultLibrary, [
      goal,
    ]).any((c) => c.id == 'pick.lift');
    final action = lift ? 'Pick up the $goal.' : 'Look for the $goal.';
    switch (m) {
      case _Play.listen:
        return [
          TextButton.icon(
            onPressed: listen,
            icon: const Icon(Icons.volume_up),
            label: Text(
              reading
                  ? '正在播放…'
                  : loading
                  ? '正在准备录音…'
                  : '再听一次，找到对应的标签',
            ),
          ),
          if (hint) Text('Find the $goal.', textAlign: TextAlign.center),
          Wrap(
            spacing: 8,
            alignment: WrapAlignment.center,
            children: [
              for (final w in options)
                FilledButton.tonal(
                  onPressed: () => answer(w == goal),
                  child: Text(
                    labels.any((l) => l.source != 'local') && words.contains(w)
                        ? '${words.indexOf(w) + 1} · $w'
                        : w,
                  ),
                ),
            ],
          ),
          if (!hint)
            TextButton(
              onPressed: () => setState(() => hint = true),
              child: const Text('显示文字提示'),
            ),
        ];
      case _Play.action:
        return [
          Text(
            action,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const Text('把正确的单词卡拖进框里，或点卡片完成', textAlign: TextAlign.center),
          DragTarget<String>(
            onAcceptWithDetails: (d) => answer(d.data == goal),
            builder: (_, items, __) => Card(
              color: items.isEmpty
                  ? null
                  : Theme.of(context).colorScheme.primaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(25),
                child: Icon(
                  won
                      ? Icons.check_circle
                      : lift
                      ? Icons.pan_tool
                      : Icons.search,
                  size: 48,
                ),
              ),
            ),
          ),
          Wrap(
            spacing: 8,
            alignment: WrapAlignment.center,
            children: [
              for (final w in options)
                Draggable<String>(
                  data: w,
                  feedback: Material(child: Chip(label: Text(w))),
                  child: ActionChip(
                    label: Text(w),
                    onPressed: () => answer(w == goal),
                  ),
                ),
            ],
          ),
        ];
      case _Play.correct:
        return [
          Text('目标标签 · $goal', textAlign: TextAlign.center),
          Text(
            'Mia 说 “$shown”',
            style: Theme.of(context).textTheme.titleLarge,
            textAlign: TextAlign.center,
          ),
          const Text('她读对标签了吗？', textAlign: TextAlign.center),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 12,
            children: [
              for (final yes in [true, false])
                FilledButton.tonal(
                  onPressed: () => answer(yes == (shown == goal)),
                  child: Text(yes ? '对了' : '我来纠正'),
                ),
            ],
          ),
          if (won) Text('It’s the $goal.', textAlign: TextAlign.center),
        ];
      case _Play.hunt:
        return [
          const Text('和家长一起，找一个身边安全的小物品。只需拍照，不用拿起。'),
          for (final w in ['book', 'ball', 'cup', 'shoe', 'toy', 'apple'])
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: Text('Find a $w.'.replaceFirst('a apple', 'an apple')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.pop(context, w),
            ),
        ];
      case _Play.move:
      case _Play.compare:
        return [
          _CutPuzzle(
            key: ValueKey((round, m)),
            path: widget.path,
            word: goal,
            compare: m == _Play.compare,
            onAnswer: answer,
            done: won,
          ),
        ];
    }
  }
}

class _CutPuzzle extends StatefulWidget {
  const _CutPuzzle({
    super.key,
    required this.path,
    required this.word,
    required this.compare,
    required this.onAnswer,
    required this.done,
  });
  final String path, word;
  final bool compare, done;
  final ValueChanged<bool> onAnswer;
  @override
  State<_CutPuzzle> createState() => _CutState();
}

class _CutState extends State<_CutPuzzle> {
  PhotoCut? cut;
  int tolerance = 74;
  bool busy = false;
  String? error;
  Offset? seed;
  bool ready = false;
  Future<void> segment(Offset p) async {
    if (busy) return;
    setState(() {
      busy = true;
      seed = p;
      error = null;
      cut = null;
    });
    final path = widget.path, t = tolerance;
    try {
      final result = await segmentPhoto(path, p.dx, p.dy, t);
      if (!mounted) return;
      setState(() {
        cut = result;
        if (result == null) error = '轮廓不清楚，换一个位置或调整范围';
      });
    } catch (failure) {
      if (mounted)
        setState(() => error = '无法读取照片，请换张照片（${failure.runtimeType}）');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget surface(Widget image, ValueChanged<Offset> tap) => GestureDetector(
    onTapUp: (e) {
      final box = surfaceKey.currentContext?.findRenderObject() as RenderBox?;
      if (box != null)
        tap(
          Offset(
            e.localPosition.dx / box.size.width,
            e.localPosition.dy / box.size.height,
          ),
        );
    },
    child: SizedBox(key: surfaceKey, width: double.infinity, child: image),
  );
  final surfaceKey = GlobalKey();
  @override
  Widget build(BuildContext context) {
    final c = cut;
    final original = Image.file(File(widget.path), fit: BoxFit.fitWidth);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!ready || c == null) ...[
          Text(
            '先点照片里的 ${widget.word}，截取相近颜色的区域',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          surface(original, segment),
          if (busy) const LinearProgressIndicator(),
          if (error != null) Text(error!),
          Row(
            children: [
              const Text('颜色范围'),
              Expanded(
                child: Slider(
                  value: tolerance.toDouble(),
                  min: 20,
                  max: 175,
                  onChanged: busy
                      ? null
                      : (v) => setState(() => tolerance = v.round()),
                  onChangeEnd: (_) {
                    if (seed != null) segment(seed!);
                  },
                ),
              ),
            ],
          ),
          if (c != null) ...[
            Image.memory(c.piece, height: 85),
            FilledButton(
              onPressed: () => setState(() => ready = true),
              child: Text(widget.compare ? '轮廓合适，交给家长找不同' : '用这个轮廓开始拖动'),
            ),
          ],
        ] else if (widget.compare) ...[
          const Text('对比上下两张图，点下图颜色变化的地方。'),
          original,
          const SizedBox(height: 8),
          surface(
            Image.memory(c.changed, fit: BoxFit.fitWidth),
            (p) => widget.onAnswer(c.contains(p.dx, p.dy)),
          ),
        ] else ...[
          Text(
            'Move the ${widget.word} into the box.',
            textAlign: TextAlign.center,
          ),
          DragTarget<String>(
            onAcceptWithDetails: (_) => widget.onAnswer(true),
            builder: (_, items, __) => Container(
              height: 155,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(18),
              ),
              child: widget.done
                  ? Image.memory(c.piece, height: 115)
                  : Icon(
                      items.isEmpty
                          ? Icons.inventory_2_outlined
                          : Icons.download,
                      size: 54,
                    ),
            ),
          ),
          const SizedBox(height: 26),
          if (!widget.done)
            Center(
              child: Draggable<String>(
                data: widget.word,
                feedback: Image.memory(c.piece, width: 110, height: 110),
                childWhenDragging: const SizedBox(height: 110),
                child: InkWell(
                  onTap: () => widget.onAnswer(true),
                  child: Image.memory(
                    c.piece,
                    width: 110,
                    height: 110,
                    semanticLabel: '点按或拖动 ${widget.word}',
                  ),
                ),
              ),
            ),
        ],
        if (ready && !widget.done)
          TextButton(
            onPressed: () => setState(() => ready = false),
            child: const Text('重新选取轮廓'),
          ),
      ],
    );
  }
}

/// Remains above the scrolling lesson even when the child switches games.
class _PhotoCoachStage extends StatelessWidget {
  const _PhotoCoachStage({
    required this.face,
    required this.name,
    required this.title,
    required this.caption,
    this.onTap,
  });
  final Widget face;
  final String name, title, caption;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = dark ? const Color(0xffedfffa) : const Color(0xff103e40);
    final accent = dark ? const Color(0xff83f5df) : const Color(0xff006959);
    return LayoutBuilder(
      builder: (context, b) {
        final h = (MediaQuery.sizeOf(context).height * .245)
            .clamp(92.0, 212.0)
            .clamp(0.0, b.maxHeight);
        return Container(
          height: h,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: dark
                  ? const [Color(0xff133b41), Color(0xff21304a)]
                  : const [Color(0xffc1f3e5), Color(0xffeef6ff)],
            ),
          ),
          child: Row(
            children: [
              SizedBox(
                width: (b.maxWidth * .46).clamp(0.0, h * 1.15),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Center(
                      child: AspectRatio(
                        aspectRatio: 1,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white.withValues(
                              alpha: dark ? .08 : .49,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Semantics(
                      label: '$name 伴学老师',
                      image: true,
                      child: RepaintBoundary(
                        child: FittedBox(
                          fit: BoxFit.contain,
                          alignment: Alignment.bottomCenter,
                          child: SizedBox.square(dimension: 210, child: face),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(6, 10, 14, 10),
                  child: InkWell(
                    onTap: onTap,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (h > 130)
                          Text(
                            '$name  ·  实景课堂',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: accent,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        const SizedBox(height: 4),
                        Flexible(
                          child: AnimatedSwitcher(
                            duration: MediaQuery.disableAnimationsOf(context)
                                ? Duration.zero
                                : const Duration(milliseconds: 180),
                            child: Text(
                              title,
                              key: ValueKey(title),
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: ink,
                                fontSize: 20,
                                height: 1.18,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                        if (h > 105) ...[
                          const SizedBox(height: 7),
                          Flexible(
                            child: Text(
                              caption,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: accent,
                                fontSize: 13,
                                height: 1.28,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _MoreScenes extends StatefulWidget {
  const _MoreScenes(this.senses);
  final List<ChunkSense> senses;
  @override
  State<_MoreScenes> createState() => _MoreScenesState();
}

class _MoreScenesState extends State<_MoreScenes> {
  String query = '';
  @override
  Widget build(BuildContext context) {
    final hits = widget.senses
        .where(
          (s) =>
              query.isEmpty ||
              s.phrase.contains(query) ||
              s.meaning.contains(query) ||
              s.skill!.examples.any(
                (e) =>
                    e.english.toLowerCase().contains(query) ||
                    e.zh.contains(query),
              ),
        )
        .toList();
    return Scaffold(
      appBar: AppBar(title: Text('场景表达 · ${widget.senses.length}')),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: TextField(
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: '搜物品、短语或中文释义',
                  border: OutlineInputBorder(),
                ),
                onChanged: (q) =>
                    setState(() => query = q.toLowerCase().trim()),
              ),
            ),
            if (hits.isEmpty) const Text('没有匹配的表达，换个词试试'),
            Expanded(
              child: ListView.builder(
                itemCount: hits.length,
                itemBuilder: (_, i) {
                  final c = hits[i];
                  return ListTile(
                    title: Text('${c.phrase} · ${c.meaning}'),
                    subtitle: Text(c.example),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => openSceneCard(context, [c], origin: '实景英语'),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
