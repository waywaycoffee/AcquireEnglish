import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../router/app_router.dart';
import '../../library/presentation/library_catalog_provider.dart';
import '../../library/presentation/library_mock_data.dart';
import '../../library/presentation/widgets/library_course_poster.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import 'shell_page.dart';

enum _WatchLane { interest, film, cartoon }

/// 看看: two-column covers, one collection at a time.
class WatchFeedScreen extends ConsumerStatefulWidget {
  const WatchFeedScreen({super.key});

  @override
  ConsumerState<WatchFeedScreen> createState() => _WatchFeedScreenState();
}

class _WatchFeedScreenState extends ConsumerState<WatchFeedScreen> {
  _WatchLane _lane = _WatchLane.interest;
  int _collection = 0;

  @override
  Widget build(BuildContext context) {
    final List<LibraryCourseData> courses = _coursesFor(
      ref.watch(libraryCatalogProvider),
      _lane,
    );
    final int index = courses.isEmpty
        ? 0
        : _collection.clamp(0, courses.length - 1);
    final LibraryCourseData? course = courses.isEmpty ? null : courses[index];
    final LibraryCourseData? next = courses.length < 2
        ? null
        : courses[(index + 1) % courses.length];

    return ShellPage(
      destination: AppNavDestination.library,
      title: '看看',
      trailing: IconButton(
        onPressed: () => context.go('/library?view=list'),
        icon: Icon(Icons.search, color: AppDesignTokens.textSecondary),
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: <Widget>[
          Row(
            children: <Widget>[
              for (final _WatchLane lane in _WatchLane.values) ...<Widget>[
                _LaneChip(
                  label: switch (lane) {
                    _WatchLane.interest => '兴趣',
                    _WatchLane.film => '影视',
                    _WatchLane.cartoon => '卡通',
                  },
                  selected: lane == _lane,
                  onTap: () => setState(() {
                    _lane = lane;
                    _collection = 0;
                  }),
                ),
                const SizedBox(width: 8),
              ],
            ],
          ),
          const SizedBox(height: 12),
          if (course == null)
            Padding(
              padding: const EdgeInsets.only(top: 48),
              child: Text(
                '这个分类还没有视频',
                style: TextStyle(color: AppDesignTokens.textSecondary),
              ),
            )
          else ...<Widget>[
            _EpisodeWall(
              course: course,
              onOpen: (LibraryEpisodeItem episode) {
                context.pushNamed(
                  SGRoute.player.name,
                  pathParameters: <String, String>{'episodeId': episode.id},
                  queryParameters: <String, String>{
                    'courseId': course.id,
                    'autoplay': '1',
                  },
                );
              },
            ),
            if (next != null) ...<Widget>[
              const SizedBox(height: 12),
              Material(
                color: AppDesignTokens.appWhite,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  onTap: () => setState(() {
                    _collection = (index + 1) % courses.length;
                  }),
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppDesignTokens.borderGray),
                    ),
                    child: Text(
                      '下一部合集 · ${libraryCourseDisplayTitle(next)}',
                      style: TextStyle(
                        color: AppDesignTokens.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

List<LibraryCourseData> _coursesFor(
  List<LibraryCourseData> all,
  _WatchLane lane,
) {
  final List<LibraryCourseData> withEpisodes = all
      .where((LibraryCourseData course) => course.episodes.isNotEmpty)
      .toList(growable: false);
  switch (lane) {
    case _WatchLane.cartoon:
      return withEpisodes.where(_isCartoon).toList(growable: false);
    case _WatchLane.film:
      return withEpisodes
          .where((LibraryCourseData course) => !_isCartoon(course))
          .toList(growable: false);
    case _WatchLane.interest:
      final List<LibraryCourseData> started = withEpisodes
          .where(
            (LibraryCourseData course) =>
                course.progressPercent > 0 ||
                (course.lastStudiedAtMs ?? 0) > 0,
          )
          .toList(growable: false);
      return started.isEmpty ? withEpisodes : started;
  }
}

bool _isCartoon(LibraryCourseData course) {
  final String blob =
      '${course.category} ${course.title} ${course.description}'.toLowerCase();
  return blob.contains('动画') ||
      blob.contains('卡通') ||
      blob.contains('少儿') ||
      blob.contains('anime') ||
      blob.contains('cartoon');
}

class _LaneChip extends StatelessWidget {
  const _LaneChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected
          ? AppDesignTokens.navAccentSoft
          : AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: selected
                  ? AppDesignTokens.navAccent
                  : AppDesignTokens.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _EpisodeWall extends StatelessWidget {
  const _EpisodeWall({required this.course, required this.onOpen});

  final LibraryCourseData course;
  final ValueChanged<LibraryEpisodeItem> onOpen;

  @override
  Widget build(BuildContext context) {
    final List<LibraryEpisodeItem> episodes = course.episodes;
    final List<LibraryEpisodeItem> left = <LibraryEpisodeItem>[];
    final List<LibraryEpisodeItem> right = <LibraryEpisodeItem>[];
    for (int i = 0; i < episodes.length; i++) {
      (i.isEven ? left : right).add(episodes[i]);
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Expanded(child: _Column(course: course, episodes: left, onOpen: onOpen, tall: true)),
        const SizedBox(width: 8),
        Expanded(child: _Column(course: course, episodes: right, onOpen: onOpen, tall: false)),
      ],
    );
  }
}

class _Column extends StatelessWidget {
  const _Column({
    required this.course,
    required this.episodes,
    required this.onOpen,
    required this.tall,
  });

  final LibraryCourseData course;
  final List<LibraryEpisodeItem> episodes;
  final ValueChanged<LibraryEpisodeItem> onOpen;
  final bool tall;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        for (int i = 0; i < episodes.length; i++) ...<Widget>[
          _Note(
            course: course,
            episode: episodes[i],
            height: tall ? (i.isEven ? 168 : 132) : (i.isEven ? 148 : 156),
            onTap: () => onOpen(episodes[i]),
          ),
          if (i != episodes.length - 1) const SizedBox(height: 10),
        ],
      ],
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({
    required this.course,
    required this.episode,
    required this.height,
    required this.onTap,
  });

  final LibraryCourseData course;
  final LibraryEpisodeItem episode;
  final double height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final String episodeNo = episode.numberStr.trim().isEmpty
        ? ''
        : '第 ${episode.numberStr} 集';
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              height: height,
              width: double.infinity,
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  ColoredBox(
                    color: AppDesignTokens.softGray,
                    child: LibraryCoursePoster(
                      title: libraryEpisodeDisplayTitle(course, episode),
                      path: episode.coverImage.isNotEmpty
                          ? episode.coverImage
                          : course.coverImage,
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  Positioned(
                    right: 8,
                    top: 8,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: AppDesignTokens.appWhite,
                        shape: BoxShape.circle,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(
                          Icons.play_arrow_rounded,
                          size: 14,
                          color: AppDesignTokens.textPrimary,
                        ),
                      ),
                    ),
                  ),
                  if (episodeNo.isNotEmpty)
                    Positioned(
                      left: 8,
                      bottom: 8,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: AppDesignTokens.appWhite,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          child: Text(
                            '合集 · $episodeNo',
                            style: TextStyle(
                              color: AppDesignTokens.textPrimary,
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
          const SizedBox(height: 6),
          Text(
            libraryEpisodeDisplayTitle(course, episode),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: AppDesignTokens.textPrimary,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            libraryCourseDisplayTitle(course),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: AppDesignTokens.textSecondary,
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }
}
