import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../daily_review/presentation/daily_review_provider.dart';
import '../../digital_human/data/today_learned_words.dart';
import '../../digital_human/presentation/digital_human_coach_screen.dart';
import '../../digital_human/presentation/today_story_launch.dart';
import '../../phrases/presentation/phrase_book_provider.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../words/presentation/word_book_provider.dart';
import '../domain/today_pickups.dart';
import '../domain/today_task.dart';
import 'daily_path_runner.dart';
import 'today_path_provider.dart';

class TodayPathCard extends ConsumerWidget {
  const TodayPathCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final TodayPathState path = ref.watch(todayPathProvider);
    final int dueWords = path.tasks
        .where((TodayTask task) => task.kind == TodayTaskKind.vocabDue)
        .fold(0, (int total, TodayTask task) => total + task.count);
    final int dueClips = path.tasks
        .where((TodayTask task) => task.kind == TodayTaskKind.clipDue)
        .fold(0, (int total, TodayTask task) => total + task.count);
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    final Color accent = dark ? const Color(0xFFB7D894) : const Color(0xFF284F39);
    final Color ink = dark ? const Color(0xFFEEEEEE) : const Color(0xFF292929);
    final Color muted = dark ? const Color(0xFFAAAAAA) : const Color(0xFF737373);
    final Color surface = dark ? const Color(0xFF242424) : Colors.white;

    if (path.status == TodayPathStatus.idle && !path.hasActiveCourse) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              '今日复习',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: ink,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              dueWords == 0 && dueClips == 0
                  ? '今天还没有要复习的。看一段视频、读一篇或拍一张，学到的会出现在这里。'
                  : '到期复习在上面开始。今天从视频、阅读、拍照收回的内容列在下面。',
              style: TextStyle(fontSize: 13, color: muted, height: 1.4),
            ),
            if (path.tasks.isNotEmpty) ...<Widget>[
              Text(
                  dueClips > 0
                      ? '到期：单词 $dueWords · 剧句 $dueClips'
                      : '到期：单词 $dueWords 条',
                  style: TextStyle(fontSize: 12, color: muted)),
              const SizedBox(height: 12),
              _taskPreview(context, ref, path, accent, ink, muted),
              const SizedBox(height: 12),
              _primaryButton(context, ref, path, accent, dark),
            ],
            const SizedBox(height: 8),
            const _TodayReturnSection(),
            _reviewShortcuts(context, accent, muted),
          ],
        ),
      );
    }

    final String statusLabel = switch (path.status) {
      TodayPathStatus.pending => '待开始',
      TodayPathStatus.inProgress => '进行中',
      TodayPathStatus.completed => '今日已完成',
      TodayPathStatus.overdue => '有逾期',
      TodayPathStatus.ended => '已结束',
      TodayPathStatus.idle => '待开启',
    };

    final String cta = switch (path.status) {
      TodayPathStatus.completed => '今日已完成',
      TodayPathStatus.inProgress => '继续',
      TodayPathStatus.overdue => '开始逾期复习',
      TodayPathStatus.ended => '查看',
      _ => path.doneCount > 0 ? '学下一节' : '开始',
    };

    final double progress =
        path.total == 0 ? 0 : path.doneCount / path.total;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  path.courseTitle.isEmpty ? '今日复习' : path.courseTitle,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: ink,
                  ),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  statusLabel,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: accent,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            path.total == 0
                ? '今日暂无任务'
                : '今日共 ${path.total} 项 · 已完成 ${path.doneCount}',
            style: TextStyle(fontSize: 13, color: muted),
          ),
          if (dueWords > 0 || dueClips > 0) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              dueClips > 0
                  ? '到期：单词 $dueWords · 剧句 $dueClips'
                  : '到期：单词 $dueWords 条',
              style: TextStyle(fontSize: 12, color: muted),
            ),
          ],
          if (path.total > 0) ...<Widget>[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: progress.clamp(0, 1),
                minHeight: 6,
                color: accent,
                backgroundColor:
                    dark ? const Color(0xFF444444) : const Color(0xFFE5E5E5),
              ),
            ),
          ],
          const SizedBox(height: 14),
          _primaryButton(
            context,
            ref,
            path,
            accent,
            dark,
            label: cta,
            enabled: path.next != null,
          ),
          if (path.tasks.isNotEmpty) ...<Widget>[
            const SizedBox(height: 14),
            _taskPreview(context, ref, path, accent, ink, muted),
          ],
          const SizedBox(height: 8),
          const _TodayReturnSection(),
          _reviewShortcuts(context, accent, muted),
        ],
      ),
    );
  }

  /// Legacy review hub entry points (FSRS session + syllabus bookshelf).
  Widget _reviewShortcuts(BuildContext context, Color accent, Color muted) {
    return Row(
      children: <Widget>[
        TextButton(
          onPressed: () => context.push('/review/session?practice=1'),
          style: TextButton.styleFrom(
            foregroundColor: accent,
            padding: const EdgeInsets.symmetric(horizontal: 4),
          ),
          child: const Text('自由练习'),
        ),
        Text('·', style: TextStyle(color: muted)),
        TextButton(
          onPressed: () => context.push('/words/syllabus'),
          style: TextButton.styleFrom(
            foregroundColor: accent,
            padding: const EdgeInsets.symmetric(horizontal: 4),
          ),
          child: const Text('词书架'),
        ),
      ],
    );
  }

  Widget _primaryButton(
    BuildContext context,
    WidgetRef ref,
    TodayPathState path,
    Color accent,
    bool dark, {
    String? label,
    bool enabled = true,
  }) {
    return SizedBox(
      width: double.infinity,
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: dark ? const Color(0xFF203A27) : Colors.white,
          disabledBackgroundColor: accent.withValues(alpha: 0.35),
        ),
        onPressed: !enabled || path.next == null
            ? null
            : () => openTodayPathTask(context, ref, path.next!),
        child: Text(label ?? '开始'),
      ),
    );
  }

  Widget _taskPreview(
    BuildContext context,
    WidgetRef ref,
    TodayPathState path,
    Color accent,
    Color ink,
    Color muted,
  ) {
    bool isVideoPractice(TodayTask task) =>
        task.kind == TodayTaskKind.videoWords ||
        task.kind == TodayTaskKind.videoPractice;
    final List<TodayTask> show = <TodayTask>[
      ...path.tasks.where(isVideoPractice),
      ...path.tasks.where((TodayTask task) => !isVideoPractice(task)).take(4),
    ];
    final int more = path.tasks.length - show.length;
    return Column(
      children: <Widget>[
        ...show.map((TodayTask t) {
          return ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              t.doneToday
                  ? Icons.check_circle
                  : (t.overdue
                      ? Icons.warning_amber_rounded
                      : Icons.radio_button_unchecked),
              color: t.doneToday
                  ? accent
                  : (t.overdue ? Colors.orange : muted),
              size: 22,
            ),
            title: Text(
              t.title,
              style: TextStyle(
                fontSize: 14,
                color: ink,
                decoration:
                    t.doneToday ? TextDecoration.lineThrough : null,
              ),
            ),
            subtitle: t.subtitle.isEmpty
                ? null
                : Text(t.subtitle, style: TextStyle(fontSize: 12, color: muted)),
            onTap: t.doneToday
                ? null
                : () => openTodayPathTask(context, ref, t),
          );
        }),
        if (more > 0)
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              '还有 $more 项',
              style: TextStyle(fontSize: 12, color: muted),
            ),
          ),
      ],
    );
  }
}

class _TodayReturnSection extends ConsumerStatefulWidget {
  const _TodayReturnSection();

  @override
  ConsumerState<_TodayReturnSection> createState() =>
      _TodayReturnSectionState();
}

class _TodayReturnSectionState extends ConsumerState<_TodayReturnSection> {
  bool _storyBusy = false;

  @override
  Widget build(BuildContext context) {
    final List<TodayPickup> rows = todayPickups(
      words: ref.watch(wordBookProvider),
      phrases: ref.watch(phraseBookProvider),
    );
    final bool canStory = rows.isNotEmpty ||
        todayLearnedLemmas(
          review: ref.watch(dailyReviewProvider),
          favorites: ref.watch(wordBookProvider),
        ).isNotEmpty;
    final TodayPickup? photo = rows
        .where((TodayPickup row) => row.kind == TodayPickupKind.photo)
        .firstOrNull;
    if (rows.isEmpty && !canStory) return const SizedBox.shrink();
    final Color ink = AppDesignTokens.textPrimary;
    final Color muted = AppDesignTokens.textSecondary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (rows.isNotEmpty) ...<Widget>[
          const SizedBox(height: 12),
          Text(
            '今天收回来',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: ink,
            ),
          ),
          const SizedBox(height: 4),
          for (final TodayPickup row in rows)
            _row(context, row, ink, muted),
        ],
        if (photo != null || canStory) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            '数字人巩固',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: ink,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              if (photo != null)
                OutlinedButton(
                  onPressed: () => _teachPhoto(photo),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: ink,
                    visualDensity: VisualDensity.compact,
                  ),
                  child: const Text('用词根讲拍照词'),
                ),
              if (canStory)
                OutlinedButton(
                  onPressed: _storyBusy
                      ? null
                      : () => openTodayWordsStory(
                            context: context,
                            ref: ref,
                            onBusy: (bool busy) {
                              if (mounted) setState(() => _storyBusy = busy);
                            },
                          ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: ink,
                    visualDensity: VisualDensity.compact,
                  ),
                  child: Text(_storyBusy ? '正在生成故事…' : '今日故事跟读'),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _row(
    BuildContext context,
    TodayPickup row,
    Color ink,
    Color muted,
  ) {
    final String kind = switch (row.kind) {
      TodayPickupKind.video => '视频',
      TodayPickupKind.reading => '阅读',
      TodayPickupKind.photo => '拍照',
      TodayPickupKind.chunk => '语块',
    };
    return InkWell(
      onTap: () => _open(context, row),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: <Widget>[
            SizedBox(
              width: 42,
              child: Text(kind, style: TextStyle(fontSize: 13, color: muted)),
            ),
            Expanded(
              child: Text(
                row.detail,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: ink),
              ),
            ),
            Icon(Icons.chevron_right, size: 18, color: muted),
          ],
        ),
      ),
    );
  }

  void _open(BuildContext context, TodayPickup row) {
    switch (row.kind) {
      case TodayPickupKind.video:
        final String episodeId = row.episodeId.trim();
        if (episodeId.isEmpty) return;
        final String time = Uri.encodeQueryComponent(row.startTime);
        context.push(
          '/episodes/${Uri.encodeComponent(episodeId)}'
          '?autoplay=1&loop=sentence'
          '${row.startTime.isEmpty ? '' : '&startTime=$time'}',
        );
        return;
      case TodayPickupKind.reading:
        if (row.docId.isEmpty) {
          context.push('/reading');
          return;
        }
        context.push('/reading/${Uri.encodeComponent(row.docId)}');
        return;
      case TodayPickupKind.photo:
        _teachPhoto(row);
        return;
      case TodayPickupKind.chunk:
        context.push('/learn/chunks');
        return;
    }
  }

  void _teachPhoto(TodayPickup photo) {
    final String lesson = photo.teachLines.join('\n');
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DigitalHumanCoachScreen(
          guidedLesson: true,
          lessonTitle: '拍照词',
          lessonText: 'Teach these photo words one by one. '
              'Give the meaning and one short English sentence to shadow. '
              'Do not invent a root. If a root is only a guess, label it as a guess.\n'
              '$lesson',
          practiceRole: 'learner',
        ),
      ),
    );
  }
}
