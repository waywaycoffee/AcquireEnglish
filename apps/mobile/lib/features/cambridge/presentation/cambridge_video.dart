part of 'cambridge_papers_screen.dart';

class _VideoLesson extends ConsumerStatefulWidget {
  const _VideoLesson(this.step, this.progressKey, this.onMissed, this.series);
  final CourseStep step;
  CambridgeVideoLesson get lesson => step.video;
  final String progressKey;
  final ValueChanged<List<int>> onMissed;
  final VideoSeriesCache series;
  @override
  ConsumerState<_VideoLesson> createState() => _VideoLessonState();
}

class _VideoLessonState extends ConsumerState<_VideoLesson>
    with WidgetsBindingObserver {
  final VideoRetryBudget budget = VideoRetryBudget();
  final List<StreamSubscription<dynamic>> subs = [];
  Player? active;
  VideoController? controller;
  bool ready = false;
  bool played = false;
  bool missingLesson = false;
  bool resumeOnRetry = false;
  bool inBackground = false;
  String stage = '读取当前账号的课表';
  String message = '';
  SharedPreferences? prefs;
  int last = 0;
  int offset = 0;
  int generation = 0;
  Timer? retry;
  Timer? stable;
  Timer? stalled;
  Completer<void>? warming;
  late final String account;

  @override
  void initState() {
    super.initState();
    account = ref.read(studyAccountProvider);
    WidgetsBinding.instance.addObserver(this);
    unawaited(open());
  }

  bool current(int id) =>
      mounted && generation == id && account == ref.read(studyAccountProvider);

  void checkpoint({bool force = false}) {
    final Player? p = active;
    if (p == null || !ready || prefs == null) return;
    if (p.state.completed) {
      last = 0;
      unawaited(prefs!.remove(widget.progressKey));
      return;
    }
    final int seconds = p.state.position.inSeconds;
    if (seconds <= 0 ||
        seconds == last ||
        (!force && (seconds - last).abs() < 5))
      return;
    last = seconds;
    unawaited(prefs!.setInt(widget.progressKey, last));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    inBackground = state != AppLifecycleState.resumed;
    if (inBackground) {
      resumeOnRetry = false;
      checkpoint(force: true);
      stalled?.cancel();
    }
  }

  void detach() {
    stable?.cancel();
    stable = null;
    stalled?.cancel();
    final Completer<void>? pending = warming;
    if (pending != null && !pending.isCompleted) pending.complete();
    warming = null;
    for (final sub in subs) {
      unawaited(sub.cancel());
    }
    subs.clear();
    final Player? old = active;
    active = null;
    controller = null;
    if (old != null) unawaited(old.dispose());
  }

  void fail(int id, {bool transient = true, String? reason}) {
    if (!current(id)) return;
    checkpoint(force: true);
    final int ticket = ++generation;
    ready = false;
    detach();
    widget.series.invalidate();
    final Duration? after = transient && !inBackground ? budget.next() : null;
    setState(() {
      if (after == null) {
        message = reason ?? '播放中断，请检查网络后重试。已保留上次进度。';
      } else {
        stage = '重新连接原课，保留当前进度';
      }
    });
    if (after != null) {
      retry = Timer(after, () {
        if (current(ticket)) unawaited(open());
      });
    }
  }

  Future<String?> source() async {
    final AcquireApiClient api = ref.read(acquireApiClientProvider);
    final VideoSeriesCache cache = widget.series;
    final String? saved = prefs!.getString(cache.storageKey);
    // A local row is only a hint. The authenticated server checks ownership.
    final String? hint =
        saved ??
        ref
            .read(libraryCatalogProvider)
            .where(
              (LibraryCourseData c) =>
                  c.id.startsWith('netdisk-series-') &&
                  c.episodes.any((e) => widget.lesson.matches(e.title)),
            )
            .firstOrNull
            ?.id;
    VideoSeries map(AcquireCourseDto c) => (
      id: c.id,
      lessons: {
        for (final l in c.lessons)
          if (l.videoUrl.contains('/netdisk/play/')) l.title: l.videoUrl,
      },
    );
    return cache.lookup(
      now: DateTime.now(),
      matches: widget.lesson.matches,
      hint: hint,
      detail: (String id) async {
        final c = await api.netdiskSeries(id);
        return c == null ? null : map(c);
      },
      catalog: () async => (await api.courses()).map(map).toList(),
      remember: (String id) async {
        if (id != saved) await prefs!.setString(cache.storageKey, id);
      },
    );
  }

  Future<void> open() async {
    retry?.cancel();
    final int id = ++generation;
    setState(() {
      ready = false;
      message = '';
      missingLesson = false;
      stage = '读取当前账号的课表';
    });
    try {
      prefs ??= await SharedPreferences.getInstance();
      if (!current(id)) return;
      final String? url = await source().timeout(const Duration(seconds: 10));
      if (!current(id)) return;
      if (url == null) {
        missingLesson = true;
        fail(
          id,
          transient: false,
          reason:
              '当前账号没有这节原课。请确认登录的是导入课程的账号，或从本人网盘导入以 “${widget.lesson.prefix}” 开头的视频。',
        );
        return;
      }
      setState(() => stage = '获取原课播放地址');
      final media = await resolveNetdiskPlayableMedia(
        url,
      ).timeout(const Duration(seconds: 12));
      if (!current(id)) return;
      final Player p = Player();
      active = p;
      final VideoController vc = VideoController(p);
      controller = vc;
      last = prefs!.getInt(widget.progressKey) ?? 0;
      if (last >= widget.step.seconds - 1) last = 0;
      played = played || last > 0;
      offset = last;
      final int fromMs = last * 1000;
      setState(() => stage = last > 0 ? '恢复播放进度' : '打开原课视频');
      final Completer<void> primed = Completer<void>();
      warming = primed;
      void watchBuffer(bool buffering) {
        if (!current(id) || !ready) return;
        stalled?.cancel();
        if (buffering && p.state.playing && !inBackground) {
          stalled = Timer(const Duration(seconds: 12), () {
            if (current(id) && p.state.buffering && p.state.playing) fail(id);
          });
        }
      }

      subs.add(p.stream.error.listen((String _) => fail(id)));
      subs.add(p.stream.buffering.listen(watchBuffer));
      subs.add(
        p.stream.playing.listen((bool running) {
          if (!current(id) || !ready) return;
          resumeOnRetry = running && !inBackground;
          if (!running) checkpoint(force: true);
          watchBuffer(p.state.buffering);
        }),
      );
      subs.add(
        p.stream.completed.listen((bool done) {
          if (current(id) && done) checkpoint(force: true);
        }),
      );
      subs.add(
        p.stream.position.listen((Duration pos) {
          if (!current(id)) return;
          if (!ready) {
            if (!primed.isCompleted &&
                p.state.duration > Duration.zero &&
                pos.inMilliseconds >= fromMs + 80)
              primed.complete();
            return;
          }
          if (p.state.playing && pos > Duration.zero) {
            if (!played) setState(() => played = true);
            stable ??= Timer(const Duration(seconds: 20), () {
              if (current(id) && p.state.playing && !p.state.buffering)
                budget.reset();
              stable = null;
            });
          }
          checkpoint();
        }),
      );
      // Attach the Android surface first. A parsed duration alone can still
      // leave a black, paused texture. Decode the actual start position muted.
      await WidgetsBinding.instance.endOfFrame;
      if (!current(id)) return;
      await p.setVolume(0);
      if (!current(id)) return;
      await p
          .open(
            Media(
              media.uri,
              httpHeaders: media.headers,
              start: last > 0 ? Duration(seconds: last) : null,
            ),
            play: true,
          )
          .timeout(const Duration(seconds: 12));
      if (!current(id)) return;
      await Future.wait([
        vc.waitUntilFirstFrameRendered,
        primed.future,
      ]).timeout(const Duration(seconds: 12));
      if (!current(id)) return;
      if (!resumeOnRetry || inBackground) await p.pause();
      if (!current(id)) return;
      await p.setVolume(100);
      if (!current(id)) return;
      warming = null;
      setState(() => ready = true);
      watchBuffer(p.state.buffering);
    } catch (error) {
      if (!current(id)) return;
      final int? status = error is DioException
          ? error.response?.statusCode
          : null;
      if (status == 401 || status == 403) {
        fail(id, transient: false, reason: '请确认登录状态和课程权限后重试。');
      } else {
        fail(id, reason: '${stage}失败，请检查网络后重新加载。');
      }
    }
  }

  void reload() {
    budget.reset();
    widget.series.invalidate();
    unawaited(open());
  }

  Future<void> playFrom(int seconds) async {
    final int id = generation;
    try {
      await active?.seek(Duration(seconds: seconds));
      if (current(id) && ready) await active?.play();
    } catch (_) {
      fail(id);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    checkpoint(force: true);
    generation++;
    retry?.cancel();
    detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.lesson.quiz.lesson)),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        if (controller != null && offset > 0)
          TextButton.icon(
            onPressed: ready ? () => playFrom(offset) : null,
            icon: const Icon(Icons.play_arrow),
            label: Text('从上次的 ${offset ~/ 60} 分 ${offset % 60} 秒继续'),
          ),
        if (message.isEmpty)
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (controller != null)
                  Video(key: ObjectKey(controller), controller: controller!),
                if (!ready)
                  ColoredBox(
                    color: const Color(0xff123e44),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const CircularProgressIndicator(color: Colors.white),
                          const SizedBox(height: 12),
                          Text(
                            '正在$stage…',
                            style: const TextStyle(color: Colors.white),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        if (ready)
          TextButton.icon(
            onPressed: () => playFrom(widget.step.exampleAt.$1),
            icon: const Icon(Icons.play_circle_outline),
            label: Text(
              '跳到 ${widget.step.exampleAt.$1 ~/ 60}:${(widget.step.exampleAt.$1 % 60).toString().padLeft(2, "0")} · ${widget.step.exampleAt.$2}',
            ),
          ),
        if (message.isNotEmpty) ...<Widget>[
          Text(message),
          TextButton(onPressed: reload, child: const Text('重新加载')),
          if (missingLesson)
            TextButton(
              onPressed: () async {
                await showNetdiskImportSheet(
                  context,
                  ref,
                  initialProvider: 'baidu',
                );
                if (mounted) reload();
              },
              child: const Text('从个人网盘导入'),
            ),
        ],
        const SizedBox(height: 16),
        const Text('可分段观看，自动记住播放位置。课后为爱快自编的 3 道文字题，交卷后计入练习。'),
        FilledButton(
          onPressed: !played || !ready
              ? null
              : () async {
                  await active?.pause();
                  checkpoint(force: true);
                  if (!context.mounted) return;
                  final PartScore? score = await Navigator.push<PartScore>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => CambridgeShortLesson(
                        widget.lesson.quiz,
                        onMissed: widget.onMissed,
                      ),
                    ),
                  );
                  if (context.mounted && score != null) {
                    Navigator.pop(context, score);
                  }
                },
          child: const Text('进入课后练习'),
        ),
      ],
    ),
  );
}
