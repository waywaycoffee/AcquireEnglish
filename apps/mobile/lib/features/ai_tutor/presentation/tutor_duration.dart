import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce/hive.dart';

import '../../authentication/presentation/account_storage.dart';

const List<int> tutorMinuteChoices = <int>[5, 10, 15, 20];
const int defaultTutorMinutes = 15;

final NotifierProvider<TutorMinutesNotifier, int> tutorMinutesProvider =
    NotifierProvider<TutorMinutesNotifier, int>(TutorMinutesNotifier.new);

/// A learner's preference for the next lesson. Active lessons take a snapshot.
class TutorMinutesNotifier extends Notifier<int> {
  static const String _key = 'tutorLessonMinutes';

  @override
  int build() {
    final String account = ref.watch(studyAccountProvider);
    if (!Hive.isBoxOpen('prefs') || account.isEmpty) return defaultTutorMinutes;
    final String? raw = Hive.box<String>(
      'prefs',
    ).get(studyStorageKey(_key, account));
    final int? minutes = int.tryParse(raw ?? '');
    return minutes != null && tutorMinuteChoices.contains(minutes)
        ? minutes
        : defaultTutorMinutes;
  }

  void select(int minutes) {
    if (!tutorMinuteChoices.contains(minutes) || minutes == state) return;
    final String account = ref.read(studyAccountProvider);
    state = minutes;
    // In guest mode keep the choice in memory only, including before sign-in.
    if (account.isEmpty || !Hive.isBoxOpen('prefs')) return;
    unawaited(
      Hive.box<String>('prefs')
          .put(studyStorageKey(_key, account), minutes.toString())
          .catchError((Object _) {}),
    );
  }
}

class TutorDurationPicker extends ConsumerWidget {
  const TutorDurationPicker({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final int minutes = ref.watch(tutorMinutesProvider);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text('课时（分钟）', style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 4),
        SegmentedButton<int>(
          showSelectedIcon: false,
          style: SegmentedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            minimumSize: const Size(40, 44),
          ),
          segments: <ButtonSegment<int>>[
            for (final int value in tutorMinuteChoices)
              ButtonSegment<int>(
                value: value,
                label: Text('$value', semanticsLabel: '$value 分钟'),
              ),
          ],
          selected: <int>{minutes},
          onSelectionChanged: (Set<int> values) =>
              ref.read(tutorMinutesProvider.notifier).select(values.single),
        ),
      ],
    );
  }
}

/// Hard wall-clock deadline for a single lesson. Backgrounding the app, a
/// stalled UI, and time spent in an exercise must not give extra minutes.
class TutorLessonClock extends ValueNotifier<int> with WidgetsBindingObserver {
  TutorLessonClock({
    required int minutes,
    required this.onEnd,
    this.now = DateTime.now,
  }) : minutes = tutorMinuteChoices.contains(minutes)
           ? minutes
           : defaultTutorMinutes,
       super(
         (tutorMinuteChoices.contains(minutes)
                 ? minutes
                 : defaultTutorMinutes) *
             60,
       ) {
    _end = now().add(Duration(minutes: this.minutes));
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => refresh());
  }

  final int minutes;
  final DateTime Function() now;
  final VoidCallback onEnd;
  late final DateTime _end;
  late final Timer _timer;

  bool get windingDown => value <= 30;
  String get label =>
      '${value ~/ 60}:${(value % 60).toString().padLeft(2, '0')}';

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) refresh();
  }

  void refresh() {
    if (!_timer.isActive) return;
    final int ms = _end.difference(now()).inMilliseconds;
    value = ((ms + 999) ~/ 1000).clamp(0, minutes * 60);
    if (value == 0) {
      stop();
      onEnd();
    }
  }

  void stop() {
    _timer.cancel();
    WidgetsBinding.instance.removeObserver(this);
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }
}
