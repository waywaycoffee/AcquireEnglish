part of 'cambridge_papers_screen.dart';

class _VideoLesson extends ConsumerStatefulWidget {
  const _VideoLesson(this.step, this.progressKey, this.onMissed);
  final CourseStep step;
  CambridgeVideoLesson get lesson => step.video;
  final String progressKey;
  final ValueChanged<List<int>> onMissed;
  @override
  ConsumerState<_VideoLesson> createState() => _VideoLessonState();
}

class _VideoLessonState extends ConsumerState<_VideoLesson> {
  final Player player = Player();
  late final VideoController controller = VideoController(player);
  bool busy = true;
  bool ready = false;
  bool played = false;
  bool missingLesson = false;
  String stage = '读取当前账号的课表';
  String message = '';
  late final StreamSubscription<Duration> progress;
  late final StreamSubscription<String> errors;
  Completer<void>? waitingForIndex;
  SharedPreferences? prefs;
  int last = 0;
  int offset = 0;

  @override
  void initState() {
    super.initState();
    errors = player.stream.error.listen((String e) {
      finishWaiting();
      if (mounted) {
        setState(() {
          message = '播放中断，请检查网络后重试。';
          ready = false;
        });
      }
    });
    progress = player.stream.position.listen((Duration position) {
      if (!mounted || !ready) return;
      if (!played && player.state.playing && position.inSeconds > 0) {
        setState(() => played = true);
      }
      if (player.state.completed) {
        last = 0;
        unawaited(prefs?.remove(widget.progressKey));
      } else if (position > Duration.zero &&
          (position.inSeconds - last).abs() >= 5) {
        last = position.inSeconds;
        unawaited(prefs?.setInt(widget.progressKey, last));
      }
    });
    unawaited(open());
  }

  Future<void> open() async {
    setState(() {
      busy = true;
      ready = false;
      missingLesson = false;
      stage = '读取当前账号的课表';
      message = '';
    });
    try {
      final AcquireApiClient api = ref.read(acquireApiClientProvider);
      final List<AcquireCourseDto> courses = await api.courses().timeout(
        const Duration(seconds: 25),
      );
      final AcquireLessonDto? lesson = courses
          .expand((AcquireCourseDto c) => c.lessons)
          .where(
            (AcquireLessonDto l) =>
                widget.lesson.matches(l.title) &&
                l.videoUrl.contains('/netdisk/play/'),
          )
          .firstOrNull;
      if (!mounted) return;
      if (lesson == null) {
        setState(() {
          missingLesson = true;
          message =
              '当前账号的课表里没有这节原课。请确认登录的是导入课程的账号，或从本人百度网盘导入以 “${widget.lesson.prefix}” 开头的视频。';
        });
        return;
      }
      setState(() => stage = '获取原课播放地址');
      final ({Map<String, String>? headers, String uri}) media =
          await resolveNetdiskPlayableMedia(
            lesson.videoUrl,
          ).timeout(const Duration(seconds: 40));
      if (!mounted) return;
      prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      last = prefs!.getInt(widget.progressKey) ?? 0;
      played = last > 0;
      offset = last;
      setState(() => stage = offset > 0 ? '恢复播放进度' : '打开原课视频');
      // On Android open() queues the file before mpv has parsed the MP4
      // index. Supply the start time with the media instead of seeking early.
      await player
          .open(
            Media(
              media.uri,
              httpHeaders: media.headers,
              start: offset > 0 ? Duration(seconds: offset) : null,
            ),
            play: false,
          )
          .timeout(const Duration(seconds: 30));
      if (!mounted || message.isNotEmpty) return;
      // Enable the chapter button only when a seek can be handled.
      if (player.state.duration <= Duration.zero) await waitForIndex();
      if (mounted && message.isEmpty) setState(() => ready = true);
    } catch (error) {
      if (!mounted) return;
      final bool timeout =
          error is TimeoutException ||
          (error is DioException &&
              const <DioExceptionType>{
                DioExceptionType.connectionTimeout,
                DioExceptionType.receiveTimeout,
                DioExceptionType.sendTimeout,
              }.contains(error.type));
      if (error is DioException && error.response?.statusCode == 401) {
        message = '登录已过期，请重新登录后再打开原课。';
      } else {
        message = '$stage${timeout ? "超时" : "失败"}，请检查网络后重新加载。';
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void finishWaiting() {
    final Completer<void>? pending = waitingForIndex;
    if (pending != null && !pending.isCompleted) pending.complete();
  }

  Future<void> waitForIndex() async {
    final Completer<void> pending = Completer<void>();
    waitingForIndex = pending;
    final StreamSubscription<Duration> duration = player.stream.duration.listen(
      (Duration value) {
        if (value > Duration.zero) finishWaiting();
      },
    );
    try {
      await pending.future.timeout(const Duration(seconds: 45));
    } finally {
      waitingForIndex = null;
      await duration.cancel();
    }
  }

  Future<void> playFrom(int seconds) async {
    try {
      await player.seek(Duration(seconds: seconds));
      if (mounted && ready) await player.play();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        message = '无法跳转到指定时间，请重新加载原课。';
        ready = false;
      });
    }
  }

  @override
  void dispose() {
    finishWaiting();
    unawaited(progress.cancel());
    unawaited(errors.cancel());
    unawaited(player.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.lesson.quiz.lesson)),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        if (busy) ...<Widget>[
          const LinearProgressIndicator(),
          const SizedBox(height: 12),
          Text('正在$stage…'),
        ],
        if (ready && offset > 0)
          TextButton.icon(
            onPressed: () => playFrom(offset),
            icon: const Icon(Icons.play_arrow),
            label: Text('从上次的 ${offset ~/ 60} 分 ${offset % 60} 秒继续'),
          ),
        if (ready)
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Video(controller: controller),
          ),
        if (ready)
          TextButton.icon(
            onPressed: () => playFrom(widget.step.exampleAt.$1),
            icon: const Icon(Icons.play_circle_outline),
            label: Text(
              '跳到 ${widget.step.exampleAt.$1 ~/ 60}:${(widget.step.exampleAt.$1 % 60).toString().padLeft(2, "0")} · ${widget.step.exampleAt.$2}',
            ),
          ),
        if (!busy && message.isNotEmpty) ...<Widget>[
          Text(message),
          TextButton(onPressed: open, child: const Text('重新加载')),
          if (missingLesson)
            TextButton(
              onPressed: () async {
                await showNetdiskImportSheet(
                  context,
                  ref,
                  initialProvider: 'baidu',
                );
                if (mounted) await open();
              },
              child: const Text('从个人网盘导入'),
            ),
        ],
        const SizedBox(height: 16),
        const Text('可分段观看，自动记住播放位置。课后为爱快自编的 3 道文字题，交卷后计入练习。'),
        FilledButton(
          onPressed: !played || busy
              ? null
              : () async {
                  await player.pause();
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
