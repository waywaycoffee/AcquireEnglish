part of 'cambridge_papers_screen.dart';

LearnLoopClient _tutor(WidgetRef ref) => LearnLoopClient(
  apiBaseUrl: ref.read(learningSettingsProvider).resolvedCloudApiBaseUrl,
  authToken: ref.read(authSessionProvider).accessToken,
);

class _VoiceAnswer extends ConsumerStatefulWidget {
  const _VoiceAnswer({super.key, required this.onText});
  final ValueChanged<String> onText;
  @override
  ConsumerState<_VoiceAnswer> createState() => _VoiceState();
}

class _VoiceState extends ConsumerState<_VoiceAnswer> {
  final recorder = AudioRecorder();
  bool recording = false, busy = false;
  String? error;
  File? file;
  Timer? limit;
  Future<void> toggle() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (!recording) {
        if (!await recorder.hasPermission()) {
          error = '请开启麦克风权限，或手动填写回答';
          return;
        }
        final dir = await getTemporaryDirectory();
        if (!mounted) return;
        final audio = File(
          '${dir.path}/cambridge-${DateTime.now().microsecondsSinceEpoch}.m4a',
        );
        file = audio;
        await recorder.start(
          const RecordConfig(encoder: AudioEncoder.aacLc),
          path: audio.path,
        );
        if (!mounted) return;
        recording = true;
        limit = Timer(const Duration(seconds: 90), toggle);
      } else {
        limit?.cancel();
        await recorder.stop();
        recording = false;
        final bytes = await file!.readAsBytes();
        if (!mounted) return;
        final result = await _tutor(
          ref,
        ).transcribeTutorVoice(bytes: bytes, filename: 'response.m4a');
        final text = '${result["text"] ?? ""}'.trim();
        if (text.isEmpty) throw const FormatException();
        if (mounted) widget.onText(text);
      }
    } catch (_) {
      error = '录音或转写失败，可重新录制或手填';
      recording = false;
    } finally {
      if (!recording) await removeAudio();
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> removeAudio() async {
    final path = file;
    if (path == null) return;
    try {
      await path.delete();
    } on FileSystemException {
      /* temporary file */
    }
  }

  Future<void> release() async {
    try {
      await recorder.dispose();
    } finally {
      await removeAudio();
    }
  }

  @override
  void dispose() {
    limit?.cancel();
    unawaited(release());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      OutlinedButton.icon(
        icon: Icon(recording ? Icons.stop : Icons.mic),
        onPressed: busy ? null : toggle,
        label: Text(
          busy
              ? '处理中…'
              : recording
              ? '结束并转写'
              : '录音并上传转写 · 最长 90 秒',
        ),
      ),
      if (error != null) Text(error!),
    ],
  );
}

class _Feedback extends ConsumerStatefulWidget {
  const _Feedback({
    required this.text,
    required this.prompt,
    required this.oral,
    required this.level,
  });
  final String text, prompt, level;
  final bool oral;
  @override
  ConsumerState<_Feedback> createState() => _FeedbackState();
}

class _FeedbackState extends ConsumerState<_Feedback> {
  String response = '';
  bool busy = false;
  Future<void> grade() async {
    setState(() => busy = true);
    try {
      if (widget.oral) {
        final result = await _tutor(ref).askTutor(
          message:
              '我是剑桥 ${widget.level} 考生。就以下口语回答的内容、语法、词汇及互动给简短中文反馈、一句英文改写和一个英文追问。只根据文字，不评发音和官方等级。题目：${widget.prompt}',
          contextPassage: widget.text,
          withTts: false,
        );
        response = '${result["reply"] ?? ""}'.trim();
      } else {
        final result = await ref
            .read(acquireApiClientProvider)
            .gradeWriting(
              text: widget.text,
              title: '${widget.level.toUpperCase()} Writing',
              familyId: widget.level,
              prompt: widget.prompt,
            );
        response = [
          result.source == 'local' ? '基础规则检查' : '写作反馈',
          result.summary,
          for (final issue in result.issues)
            '${issue.excerpt} → ${issue.suggestion} ${issue.rewrite}',
          if (result.rewriteFull.isNotEmpty) result.rewriteFull,
        ].join('\n\n');
      }
      if (response.isEmpty) throw const FormatException();
    } catch (_) {
      response = '暂时无法获取反馈，请检查登录和网络后重试。';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      FilledButton.tonal(
        onPressed: busy ? null : grade,
        child: Text(
          busy
              ? '正在分析…'
              : widget.oral
              ? '提交转写文本，获取口语反馈'
              : '提交作文，获取批改',
        ),
      ),
      if (response.isNotEmpty) SelectableText(response),
    ],
  );
}
