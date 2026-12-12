import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../router/app_router.dart';
import '../../../library/presentation/library_catalog_provider.dart';
import '../../../library/presentation/library_mock_data.dart';
import '../../../library/presentation/widgets/ensuring_course_poster.dart';
import '../../../player/presentation/learning_resume_provider.dart';
import '../../../reading/data/reading_iplus1.dart';
import '../../../reading/domain/reading_doc.dart';
import '../../../reading/presentation/reading_book_cover.dart';
import '../../../reading/presentation/reading_iplus1_provider.dart';
import '../../../reading/presentation/reading_library_provider.dart';
import '../../../shared/presentation/media/cover_image.dart';
import '../../../shared/presentation/pad/app_design_tokens.dart';
import '../learning_dashboard_provider.dart';
import 'today_activity_card.dart';

/// Home · 学习 ·「今日学习」: two video covers, vocab counts, reading covers.
class TodayStudySection extends ConsumerWidget {
  const TodayStudySection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ContinueLearningTarget? video = ref.watch(
      continueLearningTargetProvider,
    );
    final List<LibraryCourseData> recent = ref.watch(
      recentLearningCoursesProvider,
    );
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
    final ReadingLibraryState readingLibrary = ref.watch(readingLibraryProvider);
    final List<ReadingIPlus1Match> matches = ref
            .watch(readingIPlus1MatchesProvider)
            .asData
            ?.value ??
        const <ReadingIPlus1Match>[];
    final List<ReadingDoc> covers = _readingCovers(readingLibrary);
    LibraryCourseData? swapCourse;
    for (final LibraryCourseData course in recent) {
      if (course.id == video?.course.id) continue;
      swapCourse = course;
      break;
    }

    final Color ink = AppDesignTokens.textPrimary;
    final Color muted = AppDesignTokens.textSecondary;
    final Color accent = AppDesignTokens.navAccent;
    final int listenMinutes = videoMs <= 0 ? 0 : videoMs ~/ 60000;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _Header(
          title: '今日学习',
          onTap: () => showTodayLearningOrderEditor(context, ref),
        ),
        const SizedBox(height: 10),
        Row(
          children: <Widget>[
            Expanded(
              child: _VideoCover(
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
          '单词 ${counts.words}    短语 ${counts.phrases}    句子 ${counts.sentences}',
          style: TextStyle(
            color: muted,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 16),
        _Header(
          title: 'Reading covers',
          onTap: () => context.push('/reading?selectForStudy=1'),
        ),
        const SizedBox(height: 10),
        if (covers.isEmpty)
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
                    newWords: _newWords(covers[i], matches),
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

  static int? _newWords(ReadingDoc doc, List<ReadingIPlus1Match> matches) {
    for (final ReadingIPlus1Match match in matches) {
      if (match.doc.id != doc.id) continue;
      return (match.unknownRate * doc.wordCount).round().clamp(0, 999);
    }
    if (doc.wordCount <= 0) return null;
    return doc.wordCount.clamp(0, 99);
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
    required this.badge,
    required this.onTap,
    required this.child,
  });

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
                      cloth.withValues(alpha: 0.15),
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
                      newWords == null ? '生词' : '生词 $newWords',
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
