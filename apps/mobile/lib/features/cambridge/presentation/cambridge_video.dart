part of 'cambridge_papers_screen.dart';

class _VideoLesson extends ConsumerStatefulWidget {
  const _VideoLesson(this.lesson, this.progressKey);
  final CambridgeVideoLesson lesson;
  final String progressKey;
  @override
  ConsumerState<_VideoLesson> createState() => _VideoLessonState();
}

class _VideoLessonState extends ConsumerState<_VideoLesson> {
  final Player player = Player();
  late final VideoController controller = VideoController(player);
  bool busy = true;
  bool ready = false;
  bool played = false;
  String message = '';
  late final StreamSubscription<Duration> progress;
  late final StreamSubscription<String> errors;
  SharedPreferences? prefs;
  int last = 0;

  @override
  void initState() {
    super.initState();
    errors = player.stream.error.listen((String e) {
      if (mounted) {
        setState(() {
          message = '播放中断，请检查网络后重试。';
          busy = false;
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
      } else if ((position.inSeconds - last).abs() >= 5) {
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
      message = '';
    });
    try {
      final AcquireApiClient api = ref.read(acquireApiClientProvider);
      final List<AcquireCourseDto> courses = await api.courses();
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
        setState(
          () => message =
              '请从本人百度网盘导入 Complete 首课，文件名以 “${widget.lesson.prefix}” 开头。',
        );
        return;
      }
      final ({Map<String, String>? headers, String uri}) media =
          await resolveNetdiskPlayableMedia(lesson.videoUrl);
      prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      last = prefs!.getInt(widget.progressKey) ?? 0;
      played = last > 0;
      await player.open(
        Media(
          media.uri,
          httpHeaders: media.headers,
          start: Duration(seconds: last),
        ),
        play: false,
      );
      if (mounted && message.isEmpty) setState(() => ready = true);
    } catch (_) {
      if (mounted) setState(() => message = '无法加载原课，请确认登录、网盘绑定及网络状态。');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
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
        if (busy) const LinearProgressIndicator(),
        if (ready)
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Video(controller: controller),
          ),
        if (message.isNotEmpty) ...<Widget>[
          Text(message),
          TextButton(onPressed: busy ? null : open, child: const Text('重新加载')),
          TextButton(
            onPressed: busy
                ? null
                : () async {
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
                      builder: (_) => CambridgeShortLesson(widget.lesson.quiz),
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
