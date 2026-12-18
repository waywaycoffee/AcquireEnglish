import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/presentation/perf/frame_jank_meter.dart';
import '../../../shared/presentation/perf/perf_ab.dart';
import 'package:go_router/go_router.dart';

import '../../../../router/app_router.dart';
import '../../../library/presentation/library_catalog_provider.dart';
import '../../../library/presentation/library_mock_data.dart';
import '../../../library/presentation/widgets/ensuring_course_poster.dart';
import '../../../library/presentation/widgets/video_level_label.dart';
import '../../../player/presentation/learning_resume_provider.dart';
import '../../../reading/domain/reading_doc.dart';
import '../../../reading/presentation/reading_book_cover.dart';
import '../../../reading/presentation/reading_iplus1_provider.dart';
import '../../../reading/presentation/reading_library_provider.dart';
import '../../../shared/presentation/media/cover_image.dart';
import '../../../shared/presentation/pad/app_design_tokens.dart';
import '../learning_dashboard_provider.dart';
import 'today_activity_card.dart';

/// Home · 学习 ·「今日学习」: two video covers, vocab counts, reading covers.
class TodayStudySection extends ConsumerStatefulWidget {
  const TodayStudySection({super.key});

  @override
  ConsumerState<TodayStudySection> createState() => _TodayStudySectionState();
}

/// 输入快照：都是 provider 里现成的对象，取一次几乎不花钱（实测 0ms），
/// 用 identical 比较即可判断"这一帧是不是同一个内容"。
class _TodayInputs {
  const _TodayInputs({
    required this.video,
    required this.recent,
    required this.videoMs,
    required this.words,
    required this.phrases,
    required this.sentences,
    required this.covers,
    required this.newWords,
    required this.swapCourse,
  });

  final ContinueLearningTarget? video;
  final List<LibraryCourseData> recent;
  final int videoMs;
  final int words;
  final int phrases;
  final int sentences;
  final List<ReadingDoc> covers;
  final Map<String, int?> newWords;
  final LibraryCourseData? swapCourse;

  /// 这些 provider 每帧都可能吐新实例（内容没变），所以按"看得见的值"比较，
  /// 不能用 identical：实测 v/r/nw 每帧都是新对象，identity 缓存永远不命中。
  String signature() {
    final StringBuffer sb = StringBuffer()
      ..write(video?.course.id ?? '')
      ..write('|')
      ..write(video?.episode.id ?? '')
      ..write('|')
      ..write(swapCourse?.id ?? '')
      ..write('|')
      ..write(videoMs)
      ..write('|')
      ..write('$words/$phrases/$sentences');
    for (final ReadingDoc doc in covers) {
      sb
        ..write('|')
        ..write(doc.id)
        ..write(':')
        ..write(newWords[doc.id] ?? -1);
    }
    return sb.toString();
  }
}

/// 「今日学习」以前每帧都重建，实测单帧 build 130~180ms（today.build）。
/// 现在把"读输入"和"建树"拆开：输入没变就复用上一棵 widget 树，
/// 父级再标记脏也不会重复付建树的钱。
class _TodayStudySectionState extends ConsumerState<TodayStudySection> {
  String? _sig;
  Widget? _cached;
  // `_readingCovers` 每次都新建 List，identity 比较会永远不命中；
  // 书架 state 没换就复用同一份 covers，缓存才真正生效。
  ReadingLibraryState? _coversSource;
  List<ReadingDoc>? _coversCache;

  @override
  Widget build(BuildContext context) {
    final Stopwatch readSw = Stopwatch()..start();
    final _TodayInputs inputs = _readInputs();
    FrameJankMeter.spanAccum('today.read', readSw.elapsedMicroseconds);
    final String sig = inputs.signature();
    if (_cached != null && _sig == sig) {
      return _cached!;
    }
    if (_cached != null) {
      FrameJankMeter.note('today.miss sigChanged');
    }
    final Stopwatch sw = Stopwatch()..start();
    final Widget out = _buildTree(context, inputs);
    FrameJankMeter.spanAccum('today.build', sw.elapsedMicroseconds);
    _sig = sig;
    _cached = out;
    return out;
  }

  _TodayInputs _readInputs() {
    final ContinueLearningTarget? video =
        ref.watch(continueLearningTargetProvider);
    final List<LibraryCourseData> recent =
        ref.watch(recentLearningCoursesProvider);
    final int videoMs = ref.watch(
      learningActivityProvider.select(
        (LearningActivityState activity) =>
            activity.today.videoStudyMilliseconds,
      ),
    );
    final ({int words, int phrases, int sentences}) counts = ref.watch(
      learningActivityProvider.select(
        (LearningActivityState activity) => (
          words: activity.today.savedWordCount,
          phrases: activity.today.savedPhraseCount,
          sentences: activity.today.savedSentenceCount,
        ),
      ),
    );
    final ReadingLibraryState readingLibrary =
        ref.watch(readingLibraryProvider);
    final Map<String, int?> newWords = ref.watch(readingNewWordsByDocProvider);
    final List<ReadingDoc> covers;
    if (identical(_coversSource, readingLibrary) && _coversCache != null) {
      covers = _coversCache!;
    } else {
      covers = _readingCovers(readingLibrary);
      _coversSource = readingLibrary;
      _coversCache = covers;
    }
    LibraryCourseData? swapCourse;
    for (final LibraryCourseData course in recent) {
      if (course.id == video?.course.id) continue;
      swapCourse = course;
      break;
    }
    return _TodayInputs(
      video: video,
      recent: recent,
      videoMs: videoMs,
      words: counts.words,
      phrases: counts.phrases,
      sentences: counts.sentences,
      covers: covers,
      newWords: newWords,
      swapCourse: swapCourse,
    );
  }

  Widget _buildTree(BuildContext context, _TodayInputs inputs) {
    final ContinueLearningTarget? video = inputs.video;
    final LibraryCourseData? swapCourse = inputs.swapCourse;
    final List<ReadingDoc> covers = inputs.covers;
    final Map<String, int?> newWordsByDoc = inputs.newWords;
    const Color ink = Colors.white;
    final Color muted = AppDesignTokens.textSecondary;
    final Color accent = AppDesignTokens.navAccent;
    final int listenMinutes =
        inputs.videoMs <= 0 ? 0 : inputs.videoMs ~/ 60000;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: _Header(
                title: '今日学习',
                onTap: () => showTodayLearningOrderEditor(context, ref),
              ),
            ),
            TextButton(
              onPressed: () => showTodayQuotaEditor(context, ref),
              child: const Text('改配额'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: <Widget>[
            Expanded(
              child: _VideoCover(
                course: video?.course,
                badge: listenMinutes > 0 ? '精听$listenMinutes分' : '精听',
                onTap: () {
                  if (video == null) {
                    context.push('/library?selectForStudy=1');
                    return;
                  }
                  context.pushNamed(
                    SGRoute.player.name,
                    pathParameters: <String, String>{
                      'episodeId': video.episode.id,
                    },
                  );
                },
                child: video == null
                    ? const _CoverFallback(icon: Icons.mic_none_rounded)
                    : EnsuringCoursePoster(
                        course: video.course,
                        episode: video.episode,
                        borderRadius: BorderRadius.circular(12),
                      ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _VideoCover(
                course: swapCourse,
                badge: '换一部',
                onTap: () => context.push('/library?selectForStudy=1'),
                child: swapCourse == null
                    ? const _CoverFallback(icon: Icons.swap_horiz_rounded)
                    : EnsuringCoursePoster(
                        course: swapCourse,
                        borderRadius: BorderRadius.circular(12),
                      ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          '单词 ${inputs.words}    短语 ${inputs.phrases}    句子 ${inputs.sentences}',
          style: TextStyle(
            color: muted,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 16),
        _Header(
          title: '今日阅读',
          onTap: () => context.push('/reading?selectForStudy=1'),
        ),
        const SizedBox(height: 10),
        if (PerfAb.isOff('today.covers'))
          const SizedBox(height: 118)
        else if (covers.isEmpty)
          InkWell(
            onTap: () => context.push('/reading?selectForStudy=1'),
            child: Text(
              '还没有今日阅读书 · 去书架选一本',
              style: TextStyle(color: muted, fontSize: 13),
            ),
          )
        else
          Row(
            children: <Widget>[
              for (int i = 0; i < covers.length && i < 2; i++) ...<Widget>[
                if (i > 0) const SizedBox(width: 10),
                Expanded(
                  child: _ReadingCover(
                    doc: covers[i],
                    newWords: newWordsByDoc[covers[i].id],
                    accent: accent,
                    ink: ink,
                    onTap: () => context.push(
                      '/reading/${Uri.encodeComponent(covers[i].id)}',
                    ),
                  ),
                ),
              ],
            ],
          ),
      ],
    );
  }

  static List<ReadingDoc> _readingCovers(ReadingLibraryState library) {
    final List<ReadingDoc> covers = <ReadingDoc>[];
    if (library.continueDoc != null) {
      covers.add(library.continueDoc!);
    }
    for (final ReadingDoc doc in library.builtin) {
      if (covers.any((ReadingDoc existing) => existing.id == doc.id)) {
        continue;
      }
      covers.add(doc);
      if (covers.length >= 2) break;
    }
    return covers;
  }

}

class _Header extends StatelessWidget {
  const _Header({required this.title, required this.onTap});

  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color accent = AppDesignTokens.navAccent;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                color: AppDesignTokens.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          Icon(Icons.chevron_right, color: accent, size: 22),
        ],
      ),
    );
  }
}

class _VideoCover extends StatelessWidget {
  const _VideoCover({
    required this.course,
    required this.badge,
    required this.onTap,
    required this.child,
  });

  final LibraryCourseData? course;
  final String badge;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppDesignTokens.softGray,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 112,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              child,
              if (course != null)
                Positioned(
                  top: 7, left: 7, right: 7,
                  child: Align(alignment: Alignment.topLeft, child: VideoLevelLabel(course: course!)),
                ),
              Positioned(
                left: 8,
                bottom: 8,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: const Color(0xCC000000),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    child: Text(
                      badge,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CoverFallback extends StatelessWidget {
  const _CoverFallback({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: AppDesignTokens.navAccentSoft,
      child: Center(
        child: Icon(icon, color: AppDesignTokens.navAccent, size: 28),
      ),
    );
  }
}

class _ReadingCover extends StatelessWidget {
  const _ReadingCover({
    required this.doc,
    required this.newWords,
    required this.accent,
    required this.ink,
    required this.onTap,
  });

  final ReadingDoc doc;
  final int? newWords;
  final Color accent;
  final Color ink;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color cloth = ReadingBookCover.palette[
        ReadingBookCover.seedOf(doc.displayTitle) %
            ReadingBookCover.palette.length];
    final String url = doc.coverUrl.trim();
    return Material(
      color: cloth,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 118,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              if (url.isNotEmpty)
                CoverImage(
                  path: url,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, __) => const SizedBox.shrink(),
                ),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: <Color>[
                      const Color(0x00000000),
                      const Color(0x99000000),
                      const Color(0xCC000000),
                    ],
                  ),
                ),
              ),
              Positioned(
                left: 8,
                top: 8,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    child: Text(
                      newWords == null ? '阅读' : '生词 $newWords',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 8,
                right: 8,
                bottom: 8,
                child: Text(
                  doc.displayTitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: ink,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
