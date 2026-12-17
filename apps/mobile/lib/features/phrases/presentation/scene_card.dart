part of 'chunk_studio.dart';

Future<void> openSceneCard(
  BuildContext context,
  List<ChunkSense> choices, {
  String sentence = '',
  String origin = '场景语块',
  String? book,
  String? episode,
  String? time,
  int? page,
}) async {
  if (choices.isEmpty) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) => FractionallySizedBox(
      heightFactor: .62,
      child: _Scenes(
        choices.toSet().toList(),
        sentence,
        origin,
        book,
        page,
        episode,
        time,
      ),
    ),
  );
}

List<Map<String, Object?>> _history(String key) {
  if (!Hive.isBoxOpen('prefs')) return [];
  try {
    return (jsonDecode(Hive.box<String>('prefs').get(key) ?? '[]') as List)
        .whereType<Map<String, Object?>>()
        .toList();
  } catch (_) {
    return [];
  }
}

String _sceneKey(String id, String account) =>
    studyStorageKey('scene.v1.$id', account);

ChunkSense nextSceneExample(ChunkSense c, String account) {
  final history = _history(_sceneKey(c.id, account));
  return c.at(history.firstOrNull?['next'] as int? ?? 0);
}

class _Scenes extends ConsumerStatefulWidget {
  const _Scenes(
    this.items,
    this.sentence,
    this.origin,
    this.book,
    this.page,
    this.episode,
    this.time,
  );
  final List<ChunkSense> items;
  final String sentence, origin;
  final String? book, episode, time;
  final int? page;
  @override
  ConsumerState<_Scenes> createState() => _ScenesState();
}

class _ScenesState extends ConsumerState<_Scenes> {
  ChunkSense? current;
  late final account = ref.read(studyAccountProvider);
  bool busy = false;
  @override
  void initState() {
    super.initState();
    if (widget.items.length == 1) select(widget.items.first);
  }

  void select(ChunkSense c) {
    final key = _sceneKey(c.id, account);
    final history = _history(key);
    current = nextSceneExample(c, account);
    remember(history);
  }

  void remember(List<Map<String, Object?>> history) {
    if (!Hive.isBoxOpen('prefs') || ref.read(studyAccountProvider) != account)
      return;
    final c = current!;
    final box = Hive.box<String>('prefs');
    final sentence = widget.sentence;
    final entry = {
      'origin': widget.origin,
      'text': sentence,
      'book': widget.book,
      'page': widget.page,
      'episode': widget.episode,
      'time': widget.time,
    };
    if (sentence.isNotEmpty) {
      history.removeWhere(
        (e) =>
            e['text'] == sentence &&
            e['episode'] == widget.episode &&
            e['time'] == widget.time &&
            e['book'] == widget.book &&
            e['page'] == widget.page,
      );
      history.insert(0, entry);
    }
    if (history.isEmpty) history.add(entry);
    history.first['next'] = c.selected + 1;
    box.put(_sceneKey(c.id, account), jsonEncode(history.take(3).toList()));
    box.put(_sceneKey('recent', account), c.cardId);
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(studyAccountProvider) != account)
      return const Center(child: Text('账号已切换，请重新打开'));
    final c = current;
    final theme = Theme.of(context);
    final saved = ref
        .watch(phraseBookProvider)
        .any((e) => !e.archived && e.id == c?.cardId);
    final skill = c?.skill;
    final history = c == null
        ? <Map<String, Object?>>[]
        : _history(_sceneKey(c.id, account));
    final familyKey = studyStorageKey('family_observation.${c?.id}', account);
    final observations = _history(familyKey);
    return SafeArea(
      top: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  c == null ? '这里是哪种意思？' : '${c.phrase} · ${c.meaning}',
                  style: theme.textTheme.titleLarge,
                ),
              ),
              CloseButton(),
            ],
          ),
          if (widget.sentence.isNotEmpty)
            Text(widget.sentence, style: theme.textTheme.titleMedium),
          if (c == null)
            for (final item in widget.items)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${item.phrase} · ${item.meaning}'),
                subtitle: Text(item.example),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => setState(() => select(item)),
              ),
          if (c != null) ...[
            if (widget.items.length > 1)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => setState(() => current = null),
                  child: const Text('重新选意思'),
                ),
              ),
            if (c.id.startsWith('pick.'))
              Text(switch (c.id) {
                'pick.collect' => '对比  drop off · 送到',
                'pick.lift' => '对比  put down · 放下',
                _ => '近义  learn · 学会',
              }, style: TextStyle(color: theme.colorScheme.primary)),
            if (saved) _SceneReview(c),
            if (c.id == 'pick.lift') _BallRound(lesson: c),
            Wrap(
              spacing: 8,
              children: [
                FilledButton.tonalIcon(
                  icon: Icon(saved ? Icons.check : Icons.add),
                  label: Text(saved ? '已加入 · 撤销' : '加入复习'),
                  onPressed: busy
                      ? null
                      : () async {
                          setState(() => busy = true);
                          try {
                            final book = ref.read(phraseBookProvider.notifier);
                            if (saved) {
                              book.archivePhrase(c.cardId);
                            } else {
                              await book.studySense(c, source: widget.origin);
                            }
                          } finally {
                            if (mounted) setState(() => busy = false);
                          }
                        },
                ),
                TextButton(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          _Lesson([c], 0, widget.origin, free: true),
                    ),
                  ),
                  child: const Text('练一练'),
                ),
                if (skill != null && skill.guide.isNotEmpty)
                  TextButton(
                    onPressed: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => Consumer(
                            builder: (ctx, r, _) =>
                                r.watch(studyAccountProvider) != account
                                ? Scaffold(
                                    appBar: AppBar(title: const Text('账号已切换')),
                                  )
                                : FamilySession(
                                    skill,
                                    familyKey,
                                    (line) => _talk(ctx, r, c, line),
                                  ),
                          ),
                        ),
                      );
                      if (mounted) setState(() {});
                    },
                    child: Text('亲子互动 · ${observations.length} 条记录'),
                  ),
              ],
            ),
            if (skill != null)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '换个场景  ${c.selected + 1} / ${skill.examples.length}',
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => setState(() {
                      current = c.at(c.selected + 1);
                      remember(history);
                    }),
                    icon: const Icon(Icons.refresh),
                    label: const Text('换一句'),
                  ),
                ],
              ),
            ChunkStage(
              lesson: c,
              text: c.example,
              reaction: CoachMotion.idle,
              showSetup: skill == null,
            ),
            if (c.active != null)
              Padding(
                padding: const EdgeInsets.all(10),
                child: Text(
                  c.active!.zh,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium,
                ),
              ),
            if (skill != null && skill.guide.isNotEmpty)
              Text('在家试试 · ${skill.guide.first}\n${skill.phases.first.action}'),
            if (observations.isNotEmpty)
              Text(
                '最近一次 · ${observations.first['understood'] == true ? '听懂了' : '继续听听'} · ${observations.first['repeated'] == true ? '已跟读' : '可用动作回应'}',
              ),
            for (final e in history)
              if (e['text'] != '')
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(e['origin'] as String),
                  subtitle: Text(e['text'] as String),
                  trailing: e['episode'] != null
                      ? const Icon(Icons.play_circle_outline)
                      : e['book'] == null
                      ? null
                      : const Icon(Icons.menu_book),
                  onTap: e['episode'] != null
                      ? () {
                          final router = GoRouter.of(context);
                          Navigator.pop(context);
                          router.push(
                            Uri(
                              pathSegments: [
                                '',
                                'episodes',
                                e['episode'] as String,
                              ],
                              queryParameters: {
                                if (e['time'] != null)
                                  'startTime': e['time'] as String,
                              },
                            ).toString(),
                          );
                        }
                      : e['book'] == null
                      ? null
                      : () => Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => TapPictureBookReaderScreen(
                              bookId: e['book'] as String,
                              startPage: e['page'] as int?,
                            ),
                          ),
                        ),
                ),
          ],
        ],
      ),
    );
  }
}

class SceneWordStrip extends ConsumerWidget {
  const SceneWordStrip({super.key, required this.word});
  final String word;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rows = ref.watch(chunkLibraryProvider).byWord[word.toLowerCase()];
    if (rows == null) return const SizedBox.shrink();
    return Wrap(
      spacing: 6,
      children: [
        for (final c in rows.take(3))
          ActionChip(
            label: Text('${c.phrase} · ${c.meaning}'),
            onPressed: () => openSceneCard(context, [c], origin: '单词 · $word'),
          ),
        if (rows.length > 3)
          TextButton(
            onPressed: () => openChunkStudio(context, focus: word),
            child: const Text('更多搭配'),
          ),
      ],
    );
  }
}

class TodaySceneCard extends ConsumerWidget {
  const TodaySceneCard({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(studyAccountProvider);
    final lib = ref.watch(chunkLibraryProvider);
    final records = ref.watch(dailyReviewProvider).records;
    final now = ref.watch(reviewClockProvider)();
    final due = ref.watch(phraseBookProvider).where((e) {
      final r = records['phrase:${e.id}'];
      return !e.archived &&
          lib.byCard.containsKey(e.id) &&
          r != null &&
          !r.isNew &&
          !r.card.due.isAfter(now);
    }).firstOrNull;
    final recent = Hive.isBoxOpen('prefs')
        ? Hive.box<String>('prefs').get(_sceneKey('recent', account))
        : null;
    final c =
        lib.byCard[due?.id] ??
        lib.byCard[recent] ??
        lib.byCard['phrase-chunk-v1-pick.lift'];
    if (c == null) return const SizedBox.shrink();
    return Card(
      child: ListTile(
        leading: const Icon(Icons.auto_stories_outlined),
        title: Text('${due == null ? '今日场景' : '到期复习'} · ${c.phrase}'),
        subtitle: Text(c.skill?.guide.firstOrNull ?? c.scene),
        trailing: const Icon(Icons.chevron_right),
        onTap: () async {
          await openSceneCard(context, [c], origin: '今日场景');
        },
      ),
    );
  }
}

class _BallRound extends StatelessWidget {
  const _BallRound({required this.lesson});
  final ChunkSense lesson;
  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: FilledButton.icon(
      icon: const Icon(Icons.sports_baseball),
      label: const Text('捡球挑战 · 图文练习'),
      onPressed: () => Navigator.push<void>(
        context,
        MaterialPageRoute<void>(builder: (_) => _BallGame(lesson)),
      ),
    ),
  );
}

class _BallGame extends StatefulWidget {
  const _BallGame(this.lesson);
  final ChunkSense lesson;
  @override
  State<_BallGame> createState() => _BallGameState();
}

class _BallGameState extends State<_BallGame> {
  bool? correct;
  bool hint = false;
  late final redFirst = DateTime.now().millisecond.isEven;
  @override
  Widget build(BuildContext context) {
    final done = correct == true;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 210);
    return Scaffold(
      appBar: AppBar(title: const Text('捡球挑战')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            ChunkStage(
              lesson: widget.lesson,
              text: 'Pick up the red ball.',
              reaction: correct == null
                  ? CoachMotion.listening
                  : done
                  ? CoachMotion.celebrating
                  : CoachMotion.encouraging,
              showSetup: false,
              cacheOnly: true,
            ),
            const SizedBox(height: 38),
            Wrap(
              alignment: WrapAlignment.spaceEvenly,
              children: [
                for (final red in [redFirst, !redFirst])
                  AnimatedSlide(
                    offset: done && red ? const Offset(0, -.25) : Offset.zero,
                    duration: duration,
                    curve: Curves.easeOutBack,
                    child: TextButton(
                      onPressed: done
                          ? null
                          : () => setState(() => correct = red),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.sports_baseball,
                            size: 82,
                            color: red ? Colors.redAccent : Colors.blueAccent,
                          ),
                          Text(red ? '红球' : '蓝球'),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            Semantics(
              liveRegion: true,
              child: Text(
                done
                    ? 'You got it! 红球捡起来了！'
                    : correct == false
                    ? '这是蓝球，再试一次吧。'
                    : hint
                    ? '提示 · red 是红色，pick up 是捡起'
                    : '点一下要捡的球',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            if (!done)
              TextButton(
                onPressed: () => setState(() => hint = true),
                child: const Text('看看提示'),
              ),
            if (done)
              FilledButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('完成'),
              ),
            const Text('自由练习，不改变复习时间', textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}

class _SceneReview extends ConsumerWidget {
  const _SceneReview(this.lesson);
  final ChunkSense lesson;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = 'phrase:${lesson.cardId}';
    final record = ref.watch(dailyReviewProvider.select((s) => s.records[key]));
    if (record == null ||
        record.isNew ||
        record.card.due.isAfter(ref.watch(reviewClockProvider)()))
      return const SizedBox.shrink();
    return FilledButton(
      onPressed: () async {
        final account = ref.read(studyAccountProvider);
        final question = challengeFor(
          lesson.at(lesson.selected + 1),
          ChunkTask.blank,
          record.reviews,
        );
        final correct = await showDialog<bool>(
          context: context,
          builder: (ctx) => SimpleDialog(
            title: Text(
              '${lesson.at(lesson.selected + 1).blank}\n${question.prompt}',
            ),
            children: [
              for (final option in question.options)
                SimpleDialogOption(
                  onPressed: () =>
                      Navigator.pop(ctx, option == question.answer),
                  child: Text(option),
                ),
              SimpleDialogOption(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('暂时跳过'),
              ),
            ],
          ),
        );
        if (correct == null ||
            !context.mounted ||
            ref.read(studyAccountProvider) != account)
          return;
        final messenger = ScaffoldMessenger.of(context);
        try {
          await ref
              .read(dailyReviewProvider.notifier)
              .grade(
                key,
                correct ? fsrs.Rating.good : fsrs.Rating.again,
                expectedReviews: record.reviews,
              );
          if (context.mounted)
            messenger.showSnackBar(
              SnackBar(
                content: Text(
                  correct ? '答对了！已更新复习时间' : '答案是 ${question.answer}，稍后再试',
                ),
              ),
            );
        } on StateError catch (e) {
          if (context.mounted)
            messenger.showSnackBar(SnackBar(content: Text(e.message)));
        }
      },
      child: const Text('到期复习 · 作答后更新进度'),
    );
  }
}
