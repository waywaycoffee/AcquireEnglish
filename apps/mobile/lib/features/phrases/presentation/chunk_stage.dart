import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../digital_human/data/companion_voice.dart';
import '../../digital_human/domain/coach_animation_timeline.dart';
import '../../digital_human/domain/mia_speech.dart';
import '../../digital_human/presentation/widgets/companion_dh_face.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../shared/data/word_pronunciation_service.dart';
import '../domain/chunk_course.dart';

class ChunkStage extends ConsumerStatefulWidget {
  const ChunkStage({
    super.key,
    required this.lesson,
    required this.text,
    required this.reaction,
    this.neighbors = const [],
    this.showSetup = true,
    this.cacheOnly = false,
  });
  final bool showSetup, cacheOnly;
  final List<ChunkSense> neighbors;
  final ChunkSense lesson;
  final String text;
  final CoachMotion reaction;
  @override
  ConsumerState<ChunkStage> createState() => _ChunkStageState();
}

class _ChunkStageState extends ConsumerState<ChunkStage> {
  Timer? warmup;
  bool requested = false;
  void scheduleVoice() {
    if (!requested) return;
    warmup?.cancel();
    final n = ticket;
    warmup = Timer(const Duration(milliseconds: 550), () async {
      for (final c in widget.neighbors) {
        if (!mounted || n != ticket || !requested) return;
        try {
          await ref
              .read(companionVoiceProvider)
              .resolve(ref.read(learningSettingsProvider), c.example);
        } catch (_) {
          return;
        }
      }
    });
  }

  final speech = MiaSpeech();
  int ticket = 0;
  bool loading = false;
  WordPronunciationService? player;
  void stop() {
    warmup?.cancel();
    ticket++;

    speech.stop();
    loading = false;
    final current = player;
    player = null;
    if (current != null) unawaited(current.stop());
  }

  @override
  void didUpdateWidget(ChunkStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text || oldWidget.lesson != widget.lesson)
      stop();
    if (oldWidget.lesson != widget.lesson) {
      scheduleVoice();
    }
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }

  Future<void> read() async {
    if (loading || player != null) {
      requested = false;
      setState(stop);
      return;
    }
    warmup?.cancel();
    final n = ++ticket;
    final text = widget.text.contains('___')
        ? widget.lesson.example
        : widget.text;
    final settings = ref.read(learningSettingsProvider);
    setState(() => loading = true);
    try {
      final voice = ref.read(companionVoiceProvider);
      final url = widget.cacheOnly
          ? await voice.cachedClip(settings, text)
          : await voice.resolve(settings, text);
      if (url == null) {
        if (mounted && ticket == n)
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('暂无录音，继续图文练习')));
        return;
      }
      if (!mounted ||
          ticket != n ||
          ref.read(learningSettingsProvider).selectedDigitalHuman.id !=
              settings.selectedDigitalHuman.id)
        return;
      final service = ref.read(wordPronunciationServiceProvider);
      requested = true;
      scheduleVoice();
      speech.prepare(text);
      setState(() {
        loading = false;
        player = service;
      });
      await service.playRecordingOnly(
        text,
        recordedUrl: url,
        onAudioDuration: (d) {
          if (n == ticket) speech.duration(d);
        },
        onAudioPosition: (d) {
          if (!mounted || n != ticket) return;
          speech.position(d);
        },
      );
    } catch (_) {
      if (mounted && ticket == n)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('所选音色暂不可用，请稍后重试。')));
    } finally {
      if (mounted && ticket == n)
        setState(() {
          player = null;
          loading = false;

          speech.stop();
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final persona = ref.watch(
      learningSettingsProvider.select((s) => s.selectedDigitalHuman),
    );
    final reduced = MediaQuery.disableAnimationsOf(context);
    final lesson = widget.lesson;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            Row(
              children: [
                Flexible(
                  flex: 2,
                  child: SizedBox.square(
                    dimension: 132,
                    child: CompanionDhFace(
                      persona: persona,
                      speech: speech,
                      motion: player != null
                          ? CoachMotion.speaking
                          : widget.reaction,
                      viseme: CoachViseme.closed,
                      motionEnabled: !reduced,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    '${persona.displayName}  ·  ${lesson.scene}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton.filled(
                  tooltip: loading || player != null
                      ? '停止'
                      : widget.cacheOnly
                      ? '听已有录音'
                      : '听老师读',
                  onPressed: read,
                  icon: Icon(
                    loading
                        ? Icons.hourglass_top
                        : player != null
                        ? Icons.stop
                        : Icons.volume_up_rounded,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (widget.showSetup)
              Text(
                lesson.setup,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            const SizedBox(height: 10),
            AnimatedSwitcher(
              duration: reduced
                  ? Duration.zero
                  : const Duration(milliseconds: 210),
              child: Text(
                widget.text,
                key: ValueKey(widget.text),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
