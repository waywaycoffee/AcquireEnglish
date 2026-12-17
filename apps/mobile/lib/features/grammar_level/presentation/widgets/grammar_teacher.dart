import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../digital_human/data/companion_voice.dart';
import '../../../digital_human/data/digital_human_catalog.dart';
import '../../../digital_human/domain/coach_animation_timeline.dart';
import '../../../digital_human/domain/mia_speech.dart';
import '../../../digital_human/presentation/widgets/companion_dh_face.dart';
import '../../../settings/presentation/settings_provider.dart';
import '../../../shared/data/word_pronunciation_service.dart';

class GrammarTeacher extends ConsumerStatefulWidget {
  const GrammarTeacher({
    super.key,
    required this.script,
    required this.onFinished,
  });
  final String script;
  final VoidCallback onFinished;
  @override
  ConsumerState<GrammarTeacher> createState() => _GrammarTeacherState();
}

class _GrammarTeacherState extends ConsumerState<GrammarTeacher>
    with WidgetsBindingObserver {
  final player = WordPronunciationService();
  final speech = MiaSpeech();
  int token = 0;
  bool playing = true;
  String status = 'Mia 正在准备讲解…';
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(play());
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    token++;
    speech.stop();
    unawaited(player.stop());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && playing) stop();
  }

  void stop() {
    token++;
    speech.stop();
    unawaited(player.stop());
    setState(() {
      playing = false;
      status = '已停止，可重听或阅读讲义';
    });
    widget.onFinished();
  }

  Future<void> play() async {
    final id = ++token;
    bool active() => mounted && id == token;
    setState(() {
      playing = true;
      status = 'Mia 正在准备讲解…';
    });
    String end = '讲解完成，准备好了吗？';
    try {
      final settings = ref
          .read(learningSettingsProvider)
          .copyWith(digitalHumanId: 'mia');
      final voice = ref.read(companionVoiceProvider);
      final lines = widget.script
          .replaceAll('**', '')
          .replaceAll('＋', '加')
          .split(RegExp(r'[\n。]+'))
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty);
      for (final line in lines) {
        if (!active()) return;
        final audio = await voice
            .resolveChineseLesson(settings, line)
            .timeout(const Duration(seconds: 15));
        if (!active()) return;
        if (ModalRoute.of(context)?.isCurrent == false) {
          stop();
          return;
        }
        speech.prepare(line);
        final rms = voice.envelopeFor(audio);
        if (rms != null) speech.envelope(rms);
        setState(() => status = line);
        await player.playRecordingOnly(
          line,
          recordedUrl: audio,
          onAudioDuration: speech.duration,
          onAudioPosition: speech.position,
        );
      }
    } catch (_) {
      end = '语音暂不可用，可重试或阅读讲义';
    }
    if (!active()) return;
    speech.stop();
    setState(() {
      playing = false;
      status = end;
    });
    widget.onFinished();
  }

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(8),
      child: Row(
        children: [
          ClipOval(
            child: SizedBox.square(
              dimension: 100,
              child: CompanionDhFace(
                persona: digitalHumanById('mia'),
                speech: speech,
                motion: playing
                    ? CoachMotion.speaking
                    : CoachMotion.encouraging,
                viseme: CoachViseme.closed,
                motionEnabled: !MediaQuery.disableAnimationsOf(context),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Mia · 语法课堂',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text(
                  status,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 16),
                ),
                TextButton.icon(
                  onPressed: playing ? stop : play,
                  icon: Icon(
                    playing ? Icons.stop_circle_outlined : Icons.replay,
                  ),
                  label: Text(playing ? '停止讲解' : '重新讲解'),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
