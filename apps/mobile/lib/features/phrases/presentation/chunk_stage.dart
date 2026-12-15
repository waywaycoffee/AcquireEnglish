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
  });
  final ChunkSense lesson;
  final String text;
  final CoachMotion reaction;
  @override
  ConsumerState<ChunkStage> createState() => _ChunkStageState();
}

class _ChunkStageState extends ConsumerState<ChunkStage> {
  final speech = MiaSpeech();
  int ticket = 0;
  bool loading = false;
  WordPronunciationService? player;
  void stop() {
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
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }

  Future<void> read() async {
    if (loading || player != null) {
      setState(stop);
      return;
    }
    final n = ++ticket;
    final text = widget.text.contains('___')
        ? widget.lesson.example
        : widget.text;
    final settings = ref.read(learningSettingsProvider);
    setState(() => loading = true);
    try {
      final url = await ref
          .read(companionVoiceProvider)
          .resolve(settings, text);
      if (!mounted ||
          ticket != n ||
          ref.read(learningSettingsProvider).selectedDigitalHuman.id !=
              settings.selectedDigitalHuman.id)
        return;
      final service = ref.read(wordPronunciationServiceProvider);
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
          if (n == ticket) speech.position(d);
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
                ClipOval(
                  child: SizedBox.square(
                    dimension: 78,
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
                  tooltip: loading || player != null ? '停止' : '听老师读',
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
            Text(lesson.setup, style: Theme.of(context).textTheme.titleMedium),
            SizedBox(
              height: 72,
              child: RepaintBoundary(
                child: TweenAnimationBuilder<double>(
                  key: ValueKey(lesson.id),
                  tween: Tween(begin: 0.0, end: 1.0),
                  duration: reduced
                      ? Duration.zero
                      : const Duration(milliseconds: 1500),
                  curve: Curves.easeInOutCubic,
                  builder: (context, t, child) {
                    final (icon, from, to, target) = switch (lesson.id) {
                      'pick.lift' => (
                        Icons.edit,
                        const Alignment(-.8, 1),
                        const Alignment(.65, -1),
                        Icons.back_hand_outlined,
                      ),
                      'pick.collect' => (
                        Icons.directions_car_filled,
                        const Alignment(-1, 0),
                        const Alignment(.55, 0),
                        Icons.school,
                      ),
                      'pick.learn' => (
                        Icons.translate,
                        const Alignment(-1, -1),
                        const Alignment(.55, 0),
                        Icons.hearing,
                      ),
                      'look.for' => (
                        Icons.search,
                        const Alignment(-1, 0),
                        const Alignment(.65, 0),
                        Icons.confirmation_number_outlined,
                      ),
                      _ => (
                        switch (lesson.id) {
                          'look.after' => Icons.child_care,
                          'give.up' => Icons.extension,
                          'decision' => Icons.alt_route,
                          'break' => Icons.coffee,
                          'homework' => Icons.menu_book,
                          'bed' => Icons.bed,
                          'bus' => Icons.directions_bus,
                          'shower' => Icons.shower,
                          'attention' => Icons.arrow_forward,
                          'time' => Icons.timer,
                          'mistake' => Icons.edit_note,
                          'walk' => Icons.directions_walk,
                          'photos' => Icons.photo_camera,
                          'dishes' => Icons.soup_kitchen,
                          'good' => Icons.mic,
                          'proud' => Icons.emoji_events,
                          'ready' => Icons.luggage,
                          'interested' => Icons.smart_toy,
                          'afraid' => Icons.thunderstorm,
                          'late' => Icons.alarm,
                          'front' => Icons.hotel,
                          'way' => Icons.local_taxi,
                          'mind' => Icons.window,
                          'about' => Icons.sports_tennis,
                          'like' => Icons.local_drink,
                          'help' => Icons.shopping_bag,
                          _ => Icons.place_outlined,
                        },
                        const Alignment(-1, 0),
                        const Alignment(.55, 0),
                        switch (lesson.scene) {
                          school => Icons.school,
                          home => Icons.home_rounded,
                          _ => Icons.flight_takeoff,
                        },
                      ),
                    };
                    return Stack(
                      children: [
                        Align(
                          alignment: Alignment.centerRight,
                          child: Icon(target, size: 34),
                        ),
                        Align(
                          alignment: Alignment.lerp(from, to, t)!,
                          child: Icon(
                            icon,
                            size: 30,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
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
