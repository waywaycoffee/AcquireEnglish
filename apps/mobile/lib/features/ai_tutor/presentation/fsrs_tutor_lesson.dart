import 'dart:async';
import 'dart:io' show Platform;
import '../../digital_human/presentation/mia_phone_screen.dart';
import '../../shared/presentation/app_orientation.dart';
import '../domain/daily_teaching.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fsrs/fsrs.dart' as fsrs;

import '../../authentication/presentation/account_storage.dart';
import '../../daily_review/domain/daily_review.dart' show ReviewSourceLink;
import '../../daily_review/presentation/daily_review_provider.dart';
import '../../digital_human/data/companion_voice.dart';
import '../../digital_human/domain/coach_animation_timeline.dart';
import '../../digital_human/domain/mia_speech.dart';
import '../../digital_human/presentation/widgets/coach_portrait_frame.dart';
import '../../digital_human/presentation/widgets/companion_dh_face.dart';
import '../../reading/domain/companion_review.dart' show companionKey;
import '../../reading/presentation/reading_companion_screen.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../shared/data/word_pronunciation_service.dart';
import '../../shared/presentation/coach_overlay_gate.dart';
import '../../words/presentation/word_book_provider.dart';
import '../domain/fsrs_tutor_lesson.dart';
import 'tutor_duration.dart';

export '../domain/fsrs_tutor_lesson.dart' show minFsrsTutorItems;

// The regular review queue uses the first encounter and may replace its
// translation. A later correction can share both the lemma and the episode.
// Keep the original note for this learner and only match whole utterances.
ReviewSourceLink? _companionLine(WordEntry word) {
  ReviewSourceLink? teacher;
  for (final occurrence in word.occurrences.reversed) {
    if (!occurrence.episodeId.startsWith('companion:')) continue;
    for (final context in occurrence.contexts.reversed) {
      final note = context.chinese.trim();
      final correction = note.startsWith('原句：');
      if (!correction && teacher != null) continue;
      if (normalizeLexeme(context.sentence) != word.word) continue;
      final line = ReviewSourceLink(
        label: '${correction ? '外教纠错' : '外教伴读'} · ${occurrence.episode}',
        english: context.sentence,
        chinese: correction ? note : '',
      );
      if (correction) return line;
      teacher = line;
    }
  }
  return teacher;
}

// Rebuild the index only on word-book changes, not for each grade or timer.
final _savedWords = Provider((Ref ref) {
  final dates = <String, int>{};
  final lines = <String, ReviewSourceLink>{};
  for (final word in ref.watch(wordBookProvider)) {
    if (!word.isSchedulable) continue;
    if (word.collectedAtMs != null) {
      dates[word.word.trim().toLowerCase()] = word.collectedAtMs!;
    }
    if (!word.favorite) continue;
    final line = _companionLine(word);
    if (line != null) lines[word.word] = line;
  }
  return (dates: dates, lines: lines);
});

final fsrsTutorItemsProvider = Provider<List<FsrsTutorItem>>((Ref ref) {
  final saved = ref.watch(_savedWords);
  return fsrsTutorItems(
    sources: ref.watch(reviewSourcesProvider),
    state: ref.watch(dailyReviewProvider),
    now: ref.watch(reviewClockProvider)(),
    collectedAt: saved.dates,
    companionLines: saved.lines,
  );
});

final Provider<int> fsrsTutorCountProvider = Provider<int>((Ref ref) {
  final int count = ref.watch(fsrsTutorItemsProvider).length;
  return count >= minFsrsTutorItems ? count : 0;
});

Future<void> chooseDailyTutor(BuildContext context) async {
  final start = await showDialog<bool>(
    context: context,
    builder: (ctx) => Consumer(
      builder: (context, ref, _) {
        final count = ref.watch(fsrsTutorItemsProvider).length;
        final ready = count >= minFsrsTutorItems;
        final minutes = ref.watch(tutorMinutesProvider);
        final cards = count.clamp(0, fsrsTutorCardLimit(minutes));
        return AlertDialog(
          title: const Text('每日精品私教课'),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                ready
                    ? '本节精选 $cards 项 · 优先复习纠错和薄弱表达'
                    : '已积累 $count 项，满 $minFsrsTutorItems 项即可开课。可以先收藏单词、例句或加入复习的错题。',
              ),
              const SizedBox(height: 14),
              const TutorDurationPicker(),
              const SizedBox(height: 12),
              const Text('横屏上课 · 说完自动发送 · 自评后更新复习计划'),
            ],
          ),
          actions: [
            if (Platform.isAndroid)
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Mia 视频试练'),
              ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('返回'),
            ),
            FilledButton(
              onPressed: ready ? () => Navigator.pop(ctx, true) : null,
              child: const Text('开始上课'),
            ),
          ],
        );
      },
    ),
  );
  if (start == false && context.mounted) {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => const MiaPhoneScreen(vision: true)),
    );
  }
  if (start == true && context.mounted) await openFsrsTutorLesson(context);
}

Future<void> openFsrsTutorLesson(BuildContext context) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final available = container.refresh(fsrsTutorItemsProvider);
  if (available.length < minFsrsTutorItems) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('可复习的内容满 5 条后就能开课。')));
    return;
  }
  final int minutes = container.read(tutorMinutesProvider);
  final items = available.take(fsrsTutorCardLimit(minutes)).toList();
  final account = container.read(studyAccountProvider);
  final rotation = unlockFullscreenLandscapeOrientation();
  try {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/private-tutor/fsrs'),
        builder: (_) => CoachSurface(
          child: _TutorLesson(items: items, account: account, minutes: minutes),
        ),
      ),
    );
  } finally {
    await rotation;
    await lockPortraitOrientation();
  }
}

class _TutorLesson extends ConsumerStatefulWidget {
  const _TutorLesson({
    required this.items,
    required this.account,
    required this.minutes,
  });
  final int minutes;
  final List<FsrsTutorItem> items;
  final String account;

  @override
  ConsumerState<_TutorLesson> createState() => _TutorLessonState();
}

class _TutorLessonState extends ConsumerState<_TutorLesson>
    with WidgetsBindingObserver {
  late final TutorLessonClock _left;
  final ValueNotifier<CoachViseme?> _mouth = ValueNotifier<CoachViseme?>(null);
  final MiaSpeech _speech = MiaSpeech();
  final Map<String, fsrs.Rating> _grades = <String, fsrs.Rating>{};
  WordPronunciationService? _player;
  int _index = 0;
  int _generation = 0;
  bool _hint = false;
  bool _shown = false;
  bool _done = false;
  bool _saving = false;
  bool _speaking = false;
  MaterialPageRoute<void>? _practiceRoute;
  bool get _inPractice => _practiceRoute != null;
  final _log = DailyClassLog();
  late DailyTeaching _teaching = DailyTeaching(_item);
  bool _automatic = true;
  String? _notice;

  FsrsTutorItem get _item => widget.items[_index];
  bool get _sameAccount => ref.read(studyAccountProvider) == widget.account;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _left = TutorLessonClock(
      minutes: widget.minutes,
      now: ref.read(reviewClockProvider),
      onEnd: _finish,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          MediaQuery.orientationOf(context) == Orientation.portrait &&
          _automatic &&
          !_shown &&
          ModalRoute.isCurrentOf(context) == true) {
        unawaited(_listen(cue: _item.spokenCue));
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.orientationOf(context) == Orientation.landscape && _speaking)
      _stop();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && _speaking) {
      _stop();
      setState(() {});
    }
  }

  void _stop() {
    _generation++;
    _speaking = false;
    _speech.stop();
    _mouth.value = null;
    final player = _player;
    _player = null;
    if (player != null) unawaited(player.stop());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stop();
    _left.dispose();
    _mouth.dispose();
    super.dispose();
  }

  void _finish() {
    if (_done) return;
    _left.stop();
    _stop();
    // Dispose the practice microphone and speech session at the same deadline.
    // Never pop a different route that happened to be on top.
    final route = _practiceRoute;
    if (route != null && route.isActive) route.navigator?.removeRoute(route);
    setState(() => _done = true);
  }

  Future<void> _listen({String? cue}) async {
    if (_speaking) {
      _stop();
      setState(() {});
      return;
    }
    _left.refresh();
    if (_done || _saving || !_sameAccount) return;
    final int generation = ++_generation;
    final settings = ref.read(learningSettingsProvider);
    final id = settings.selectedDigitalHuman.id;
    final String text = cue ?? _item.text;
    bool valid() =>
        mounted &&
        _generation == generation &&
        _sameAccount &&
        id == ref.read(learningSettingsProvider).selectedDigitalHuman.id;
    setState(() {
      _speaking = true;
      _notice = null;
    });
    try {
      final teacher = ref.read(companionVoiceProvider);
      final String url = await teacher.resolve(settings, text);
      if (!mounted || !valid() || ModalRoute.of(context)?.isCurrent != true)
        return;
      _speech.prepare(text);
      final levels = teacher.envelopeFor(url);
      if (id == 'mia' && levels != null) _speech.envelope(levels);
      CoachAnimationTimeline? timeline;
      _player = ref.read(wordPronunciationServiceProvider);
      await _player!.playRecordingOnly(
        text,
        recordedUrl: url,
        onAudioDuration: (Duration duration) {
          if (!valid()) return;
          _speech.duration(duration);
          timeline = CoachAnimationTimeline.estimate(text, duration);
        },
        onAudioPosition: (Duration position) {
          if (!valid() || position <= Duration.zero) return;
          _speech.position(position);
          _mouth.value =
              timeline?.mouthAt(position, playing: true) ?? CoachViseme.closed;
        },
      );
    } catch (_) {
      if (valid()) _notice = '老师的录音暂时不可用，可以稍后再听。';
    } finally {
      if (mounted && generation == _generation) {
        _player = null;
        _stop();
        setState(() {});
      }
    }
  }

  Future<void> _practice() async {
    _left.refresh();
    if (_done || _saving || _inPractice || !_sameAccount) return;
    _stop();
    final item = _item;
    final route = MaterialPageRoute<void>(
      settings: const RouteSettings(name: '/companion/practice'),
      builder: (_) => ReadingCompanionScreen(
        materialId: companionKey(['review', item.source.key, item.passage]),
        source: '私教复习 · 第 ${_index + 1} 项',
        chunkText: item.passage,
        materialType: 'review',
        reviewPrompt: item.practicePrompt,
        conversation: true,
      ),
    );
    setState(() => _practiceRoute = route);
    try {
      await Navigator.of(context).push<void>(route);
    } finally {
      if (mounted) {
        setState(() => _practiceRoute = null);
        _left.refresh();
      }
    }
  }

  void _advance() {
    _stop();
    _left.refresh();
    if (_done) return;
    if (_left.windingDown || _index + 1 >= widget.items.length) {
      _finish();
    } else {
      final previousCue = _item.spokenCue;
      setState(() {
        _index++;
        _teaching = DailyTeaching(_item);
        _shown = false;
        _hint = false;
        _notice = null;
      });
      if (MediaQuery.orientationOf(context) == Orientation.portrait &&
          _automatic &&
          previousCue != _item.spokenCue &&
          ModalRoute.isCurrentOf(context) == true &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        unawaited(_listen(cue: _item.spokenCue));
      }
    }
  }

  Future<void> _rate(fsrs.Rating rating) async {
    _left.refresh();
    if ((!_shown && !_teaching.shown) ||
        _saving ||
        _done ||
        _inPractice ||
        !_sameAccount)
      return;
    final item = _item;
    final key = item.source.key;
    if (_grades.containsKey(key)) return;
    _stop();
    setState(() {
      _saving = true;
      _notice = null;
    });
    try {
      await ref
          .read(dailyReviewProvider.notifier)
          .grade(key, rating, expectedReviews: item.record.reviews);
      if (!mounted || !_sameAccount) return;
      setState(() {
        _grades[key] = rating;
        _saving = false;
      });
      if (!_done) _advance();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _notice = '这条记录可能已更新或今天的新学已满。请核对今日复习，或先跳过。';
      });
      _left.refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(learningSettingsProvider);
    final persona = settings.selectedDigitalHuman;
    final portrait =
        persona.id == 'mia' && !MediaQuery.disableAnimationsOf(context);
    final width = portrait
        ? (MediaQuery.sizeOf(context).width * .34).clamp(100.0, 146.0)
        : 88.0;
    if (ref.watch(studyAccountProvider) != widget.account) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('账号已切换，请重新进入课堂。')),
      );
    }
    if (!_done && MediaQuery.orientationOf(context) == Orientation.landscape) {
      return PopScope(
        canPop: !_saving,
        child: ReadingCompanionScreen(
          key: ValueKey(_item.source.key),
          materialId: companionKey(['review', _item.source.key, _item.passage]),
          materialType: 'review',
          source: '每日精品私教课',
          conversation: true,
          reviewPrompt: _item.practicePrompt,
          chunkText: _item.passage,
          daily: DailyClassCard(
            teaching: _teaching,
            log: _log,
            clock: _left,
            index: _index,
            total: widget.items.length,
            saving: _saving,
            notice: _notice,
            finish: _finish,
            skip: _advance,
            rate: _rate,
          ),
        ),
      );
    }
    final colors = Theme.of(context).colorScheme;
    return PopScope(
      canPop: _done || !_saving,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('每日精品私教课'),
          actions: [
            if (!_done)
              IconButton(
                tooltip: _automatic ? '关闭自动示范' : '开启自动示范',
                icon: Icon(
                  _automatic
                      ? Icons.volume_up_rounded
                      : Icons.volume_off_rounded,
                ),
                onPressed: () {
                  _stop();
                  setState(() => _automatic = !_automatic);
                },
              ),
            if (!_done)
              TextButton(
                onPressed: _saving ? null : _finish,
                child: const Text('提前结束'),
              ),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 620),
              child: ListView(
                key: ValueKey((_done, _index)),
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
                children: [
                  if (!_done) ...[
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      children: [
                        Text('第 ${_index + 1} / ${widget.items.length} 项'),
                        ValueListenableBuilder<int>(
                          valueListenable: _left,
                          builder: (_, int value, _) {
                            final String clock = _left.label;
                            if (_left.windingDown)
                              return Text('最后一题  ·  $clock');
                            final int target =
                                value ~/ (widget.items.length - _index);
                            return Text('本轮约 $target 秒  ·  $clock');
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    LinearProgressIndicator(
                      value: _index / widget.items.length,
                      minHeight: 6,
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ],
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      SizedBox.square(
                        dimension: width,
                        child: CoachPortraitFrame(
                          fullBody: portrait,
                          child: ValueListenableBuilder<CoachViseme?>(
                            valueListenable: _mouth,
                            builder: (_, CoachViseme? mouth, _) =>
                                CompanionDhFace(
                                  persona: persona,
                                  speech: _speech,
                                  motion: _done
                                      ? CoachMotion.celebrating
                                      : mouth != null
                                      ? CoachMotion.speaking
                                      : CoachMotion.idle,
                                  viseme: mouth ?? CoachViseme.closed,
                                  cartoonEnabled: settings.cartoonDigitalHuman,
                                  motionScale: .4,
                                  useMidFrames: false,
                                ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              persona.displayName,
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _done
                                  ? '我们来看看这节课的收获。'
                                  : _shown
                                  ? _item.practice
                                  : '先试着说出来。想不起来时，点提示。',
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  if (_done)
                    ..._summary()
                  else ...[
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.secondaryContainer,
                        borderRadius: BorderRadius.circular(22),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              '${_item.badge}  ·  ${_item.sourceLabel}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              _item.prompt,
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            if (!_shown && _hint) ...[
                              const SizedBox(height: 12),
                              Text(_item.hint),
                            ],
                            if (_shown) ...[
                              const Divider(height: 28),
                              SelectableText(
                                _item.text,
                                style: Theme.of(
                                  context,
                                ).textTheme.headlineSmall,
                              ),
                              if (_item.correction &&
                                  _item.correctionNote.trim().isNotEmpty)
                                Text(_item.correctionNote)
                              else if (_item.example.isNotEmpty)
                                Text(_item.example),
                            ],
                          ],
                        ),
                      ),
                    ),
                    if (_notice != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(_notice!),
                      ),
                    const SizedBox(height: 16),
                    if (!_shown) ...[
                      FilledButton(
                        onPressed: () {
                          _stop();
                          setState(() => _shown = true);
                          if (_automatic) unawaited(_listen());
                        },
                        child: const Text('对照答案'),
                      ),
                      if (!_hint)
                        TextButton(
                          onPressed: () => setState(() => _hint = true),
                          child: const Text('给我提示'),
                        ),
                    ] else ...[
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          OutlinedButton.icon(
                            onPressed: _saving ? null : _listen,
                            icon: Icon(
                              _speaking
                                  ? Icons.stop_rounded
                                  : Icons.volume_up_rounded,
                            ),
                            label: Text(_speaking ? '停止示范' : '听老师示范'),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: _saving || _inPractice
                                ? null
                                : _practice,
                            icon: const Icon(Icons.mic_none_rounded),
                            label: const Text('和老师练习'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      const Text('示范与对话按需联网，练习结束后回来自己评分。'),
                      const SizedBox(height: 18),
                      Text(
                        _item.record.isNew ? '自评后计入今日新学' : '这次回忆起来有多难？',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 6),
                      if (_saving)
                        const LinearProgressIndicator()
                      else
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final entry in const {
                              fsrs.Rating.again: '忘记了',
                              fsrs.Rating.hard: '困难',
                              fsrs.Rating.good: '记得',
                              fsrs.Rating.easy: '轻松',
                            }.entries)
                              FilledButton.tonal(
                                onPressed: () => _rate(entry.key),
                                child: Text(entry.value),
                              ),
                          ],
                        ),
                    ],
                    TextButton(
                      onPressed: _saving || _inPractice ? null : _advance,
                      child: const Text('跳过，不计分'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _summary() {
    final List<String> retry = <String>[
      for (final item in widget.items)
        if (_grades[item.source.key] == fsrs.Rating.again ||
            _grades[item.source.key] == fsrs.Rating.hard)
          item.text,
    ];
    return [
      if (_log.turns > 0) Text('开口练习 ${_log.turns} 次 · 纠错 ${_log.errors} 处'),
      Text(
        _left.value == 0 ? '${widget.minutes} 分钟到了' : '本次复习结束',
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      const SizedBox(height: 10),
      Text(
        '已记录 ${_grades.length} 项自评，另有 ${widget.items.length - _grades.length} 项未评分。',
      ),
      const SizedBox(height: 12),
      if (retry.isNotEmpty) ...[
        const Text('下次重点练'),
        for (final String text in retry)
          ListTile(leading: const Icon(Icons.refresh), title: Text(text)),
      ],
      const SizedBox(height: 14),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('结束课堂'),
      ),
    ];
  }
}
