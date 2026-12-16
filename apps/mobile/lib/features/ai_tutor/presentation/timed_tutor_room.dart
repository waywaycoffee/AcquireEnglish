import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'tutor_duration.dart';

/// One clock for the entire visit, including page changes and conversation.
class TimedTutorRoom extends ConsumerStatefulWidget {
  const TimedTutorRoom({
    super.key,
    required this.child,
    this.now = DateTime.now,
  });
  final Widget child;
  final DateTime Function() now;

  static TimedTutorRoomState? of(BuildContext context) =>
      context.findAncestorStateOfType<TimedTutorRoomState>();

  @override
  ConsumerState<TimedTutorRoom> createState() => TimedTutorRoomState();
}

class TimedTutorRoomState extends ConsumerState<TimedTutorRoom> {
  late final TutorLessonClock _clock;
  bool _done = false;

  bool get windingDown => _clock.windingDown;

  @override
  void initState() {
    super.initState();
    _clock = TutorLessonClock(
      minutes: ref.read(tutorMinutesProvider),
      now: widget.now,
      onEnd: finish,
    );
  }

  void finish() {
    if (!mounted || _done) return;
    _clock.stop();
    // Remove the classroom itself, which owns playback, recording and pending
    // requests. Never pop another route the learner may have opened on top.
    setState(() => _done = true);
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    if (_done) {
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.auto_stories_rounded,
                    color: colors.primary,
                    size: 48,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    '这次先学到这里',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 8),
                  const Text('See you next time!'),
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    icon: const Icon(Icons.check_rounded),
                    label: const Text('结束并返回'),
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    return Material(
      color: colors.surface,
      child: Column(
        children: [
          SafeArea(
            bottom: false,
            minimum: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Icon(Icons.timer_outlined, size: 17, color: colors.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: ValueListenableBuilder<int>(
                    valueListenable: _clock,
                    builder: (context, _, _) => Text(
                      _clock.windingDown
                          ? '收尾时间 · ${_clock.label}'
                          : '本节 ${_clock.minutes} 分钟 · 剩余 ${_clock.label}',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: _clock.windingDown
                            ? colors.tertiary
                            : colors.onSurfaceVariant,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: finish,
                  child: const Text('提前下课'),
                ),
              ],
            ),
          ),
          Expanded(
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              child: widget.child,
            ),
          ),
        ],
      ),
    );
  }
}

/// Only an explicit request to end the session. Story dialogue like
/// “I stopped at school” and “Stop asking me that” must keep the lesson open.
bool wantsToFinishTutorLesson(String speech) => RegExp(
  r"^(?:老师[，, ]*)?(?:提前下课|下课(?:吧|了)?|结束(?:对话|伴读|课程|这节课|上课)?|不想学了|我不想读了|先到这里|今天就到这(?:里)?|(?:please )?(?:stop|let['’]s stop(?: here)?|end (?:the |this )?(?:lesson|class|session)|i['’]m done|i want to stop|can we (?:stop|finish)(?: now)?|that['’]s (?:all|enough) for today)(?:,? please)?)[!.?。！？]*$",
  caseSensitive: false,
).hasMatch(speech.trim());
