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

const int _episodePageSize = 20;

/// 看看: one card per collection. Opening a collection shows a Bilibili-style
/// episode grid instead of tiling every episode in the feed.
class WatchFeedScreen extends ConsumerStatefulWidget {
  const WatchFeedScreen({super.key});

  @override
  ConsumerState<WatchFeedScreen> createState() => _WatchFeedScreenState();
}

class _WatchFeedScreenState extends ConsumerState<WatchFeedScreen> {
  _WatchLane _lane = _WatchLane.interest;
  String? _openCourseId;
  int _episodePage = 0;

  @override
  Widget build(BuildContext context) {
    final List<LibraryCourseData> courses = pinRecentCollections(
      _coursesFor(ref.watch(libraryCatalogProvider), _lane),
    );
    final LibraryCourseData? open = _openCourse(courses);

    return ShellPage(
      destination: AppNavDestination.library,
      title: '看看',
      trailing: IconButton(
        onPressed: () => context.go('/library?view=list'),
        icon: Icon(Icons.search, color: AppDesignTokens.textSecondary),
      ),
      child: open == null
          ? _Feed(
              lane: _lane,
              courses: courses,
              onLane: (_WatchLane lane) => setState(() {
                _lane = lane;
                _openCourseId = null;
                _episodePage = 0;
              }),
              onOpen: _open,
            )
          : _CollectionPicker(
              course: open,
              page: _episodePage,
              onPage: (int page) => setState(() => _episodePage = page),
              onBack: () => setState(() {
                _openCourseId = null;
                _episodePage = 0;
              }),
              onPlay: (LibraryEpisodeItem episode) => _play(open, episode),
            ),
    );
  }

  LibraryCourseData? _openCourse(List<LibraryCourseData> courses) {
    final String? id = _openCourseId;
    if (id == null) return null;
    for (final LibraryCourseData course in courses) {
      if (course.id == id && course.episodes.length > 1) return course;
    }
    return null;
  }

  void _open(LibraryCourseData course) {
    if (course.episodes.isEmpty) return;
    if (course.episodes.length == 1) {
      _play(course, course.episodes.single);
      return;
    }
    final LibraryEpisodeItem? resume = resumeEpisode(course);
    final int index = resume == null
        ? 0
        : course.episodes.indexWhere(
            (LibraryEpisodeItem episode) => episode.id == resume.id,
          );
    setState(() {
      _openCourseId = course.id;
      _episodePage = episodePickerPage(index);
    });
  }

  void _play(LibraryCourseData course, LibraryEpisodeItem episode) {
    context.pushNamed(
      SGRoute.player.name,
      pathParameters: <String, String>{'episodeId': episode.id},
      queryParameters: <String, String>{'courseId': course.id, 'autoplay': '1'},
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
                (course.lastStudiedAtMs ?? 0) > 0 ||
                course.episodes.any(
                  (LibraryEpisodeItem episode) =>
                      episode.progressPercent > 0 || episode.completed,
                ),
          )
          .toList(growable: false);
      return started.isEmpty ? withEpisodes : started;
  }
}

bool _isCartoon(LibraryCourseData course) {
  final String blob = '${course.category} ${course.title} ${course.description}'
      .toLowerCase();
  return blob.contains('动画') ||
      blob.contains('卡通') ||
      blob.contains('少儿') ||
      blob.contains('anime') ||
      blob.contains('cartoon');
}

/// Most recently studied collection stays first. Equal times keep catalog order.
List<LibraryCourseData> pinRecentCollections(List<LibraryCourseData> courses) {
  final List<MapEntry<int, LibraryCourseData>> indexed =
      courses.asMap().entries.toList(growable: false)..sort((
        MapEntry<int, LibraryCourseData> a,
        MapEntry<int, LibraryCourseData> b,
      ) {
        final int byTime = (b.value.lastStudiedAtMs ?? 0).compareTo(
          a.value.lastStudiedAtMs ?? 0,
        );
        if (byTime != 0) return byTime;
        return a.key.compareTo(b.key);
      });
  return indexed
      .map((MapEntry<int, LibraryCourseData> entry) => entry.value)
      .toList(growable: false);
}

int episodePickerPage(int episodeIndex, {int pageSize = _episodePageSize}) {
  if (episodeIndex < 0 || pageSize <= 0) return 0;
  return episodeIndex ~/ pageSize;
}

LibraryEpisodeItem? resumeEpisode(LibraryCourseData course) {
  final List<LibraryEpisodeItem> watched = course.episodes
      .where(
        (LibraryEpisodeItem episode) =>
            episode.progressPercent > 0 || episode.completed,
      )
      .toList(growable: false);
  if (watched.isEmpty) return null;
  for (final LibraryEpisodeItem episode in watched) {
    if (!episode.completed && episode.progressPercent < 95) return episode;
  }
  return watched.last;
}

String episodeChipLabel(LibraryEpisodeItem episode, int index) {
  final String number = episode.numberStr.trim();
  if (number.isNotEmpty && number.length <= 6) return number;
  return '${index + 1}';
}

class _Feed extends StatelessWidget {
  const _Feed({
    required this.lane,
    required this.courses,
    required this.onLane,
    required this.onOpen,
  });

  final _WatchLane lane;
  final List<LibraryCourseData> courses;
  final ValueChanged<_WatchLane> onLane;
  final ValueChanged<LibraryCourseData> onOpen;

  @override
  Widget build(BuildContext context) {
    final List<LibraryCourseData> left = <LibraryCourseData>[];
    final List<LibraryCourseData> right = <LibraryCourseData>[];
    for (int i = 0; i < courses.length; i++) {
      (i.isEven ? left : right).add(courses[i]);
    }
    final bool pinned =
        courses.isNotEmpty && (courses.first.lastStudiedAtMs ?? 0) > 0;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: <Widget>[
        Row(
          children: <Widget>[
            for (final _WatchLane item in _WatchLane.values) ...<Widget>[
              _LaneChip(
                label: switch (item) {
                  _WatchLane.interest => '兴趣',
                  _WatchLane.film => '影视',
                  _WatchLane.cartoon => '卡通',
                },
                selected: item == lane,
                onTap: () => onLane(item),
              ),
              const SizedBox(width: 8),
            ],
          ],
        ),
        const SizedBox(height: 12),
        if (courses.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 48),
            child: Text(
              '这个分类还没有视频',
              style: TextStyle(color: AppDesignTokens.textSecondary),
            ),
          )
        else
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: _Column(
                  courses: left,
                  tall: true,
                  pinnedFirst: pinned,
                  onOpen: onOpen,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _Column(
                  courses: right,
                  tall: false,
                  pinnedFirst: false,
                  onOpen: onOpen,
                ),
              ),
            ],
          ),
      ],
    );
  }
}

class _Column extends StatelessWidget {
  const _Column({
    required this.courses,
    required this.tall,
    required this.pinnedFirst,
    required this.onOpen,
  });

  final List<LibraryCourseData> courses;
  final bool tall;
  final bool pinnedFirst;
  final ValueChanged<LibraryCourseData> onOpen;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        for (int i = 0; i < courses.length; i++) ...<Widget>[
          _CollectionCard(
            course: courses[i],
            height: tall ? (i.isEven ? 168 : 132) : (i.isEven ? 148 : 156),
            pinned: pinnedFirst && i == 0,
            onTap: () => onOpen(courses[i]),
          ),
          if (i != courses.length - 1) const SizedBox(height: 10),
        ],
      ],
    );
  }
}

class _CollectionCard extends StatelessWidget {
  const _CollectionCard({
    required this.course,
    required this.height,
    required this.pinned,
    required this.onTap,
  });

  final LibraryCourseData course;
  final double height;
  final bool pinned;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final int count = course.episodes.length;
    final LibraryEpisodeItem? resume = resumeEpisode(course);
    final String? seen = resume == null
        ? null
        : '看到第 ${episodeChipLabel(resume, course.episodes.indexOf(resume))} 集';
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
                      title: libraryCourseDisplayTitle(course),
                      path: course.coverImage,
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
                  Positioned(
                    left: 8,
                    bottom: 8,
                    right: 8,
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: <Widget>[
                        if (pinned) const _Pill(label: '刚看过'),
                        _Pill(label: count > 1 ? '合集 · 共 $count 集' : '视频'),
                        if (seen != null) _Pill(label: seen),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            libraryCourseDisplayTitle(course),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: AppDesignTokens.textPrimary,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Text(
          label,
          style: TextStyle(
            color: AppDesignTokens.textPrimary,
            fontSize: 11,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _CollectionPicker extends StatelessWidget {
  const _CollectionPicker({
    required this.course,
    required this.page,
    required this.onPage,
    required this.onBack,
    required this.onPlay,
  });

  final LibraryCourseData course;
  final int page;
  final ValueChanged<int> onPage;
  final VoidCallback onBack;
  final ValueChanged<LibraryEpisodeItem> onPlay;

  @override
  Widget build(BuildContext context) {
    final List<LibraryEpisodeItem> episodes = course.episodes;
    final int pageCount = (episodes.length / _episodePageSize).ceil().clamp(
      1,
      999,
    );
    final int safePage = page.clamp(0, pageCount - 1);
    final int start = safePage * _episodePageSize;
    final int end = (start + _episodePageSize).clamp(0, episodes.length);
    final LibraryEpisodeItem? resume = resumeEpisode(course);
    final String resumeLabel = resume == null
        ? '播放第 ${episodeChipLabel(episodes.first, 0)} 集'
        : '继续播放 · 第 ${episodeChipLabel(resume, episodes.indexOf(resume))} 集';

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: <Widget>[
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: onBack,
            style: TextButton.styleFrom(
              foregroundColor: AppDesignTokens.textPrimary,
              padding: const EdgeInsets.symmetric(horizontal: 4),
            ),
            icon: Icon(
              Icons.arrow_back_rounded,
              color: AppDesignTokens.textPrimary,
            ),
            label: Text(
              '返回',
              style: TextStyle(
                color: AppDesignTokens.textPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: ColoredBox(
              color: AppDesignTokens.softGray,
              child: LibraryCoursePoster(
                title: libraryCourseDisplayTitle(course),
                path: course.coverImage,
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          libraryCourseDisplayTitle(course),
          style: TextStyle(
            color: AppDesignTokens.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '共 ${episodes.length} 集',
          style: TextStyle(
            color: AppDesignTokens.textSecondary,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: () => onPlay(resume ?? episodes.first),
            style: FilledButton.styleFrom(
              backgroundColor: AppDesignTokens.navAccent,
              foregroundColor: AppDesignTokens.onAccent,
              padding: const EdgeInsets.symmetric(vertical: 12),
            ),
            icon: const Icon(Icons.play_arrow_rounded),
            label: Text(resumeLabel),
          ),
        ),
        const SizedBox(height: 18),
        Text(
          '选集',
          style: TextStyle(
            color: AppDesignTokens.textPrimary,
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ),
        if (pageCount > 1) ...<Widget>[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (int i = 0; i < pageCount; i++)
                _PageChip(
                  label:
                      '${i * _episodePageSize + 1}-${((i + 1) * _episodePageSize).clamp(0, episodes.length)}',
                  selected: i == safePage,
                  onTap: () => onPage(i),
                ),
            ],
          ),
        ],
        const SizedBox(height: 10),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: end - start,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 5,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 1.7,
          ),
          itemBuilder: (BuildContext context, int offset) {
            final int index = start + offset;
            final LibraryEpisodeItem episode = episodes[index];
            final bool current = episode.id == resume?.id;
            return Material(
              color: current
                  ? AppDesignTokens.navAccent
                  : AppDesignTokens.appWhite,
              borderRadius: BorderRadius.circular(8),
              child: InkWell(
                onTap: () => onPlay(episode),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: current
                          ? AppDesignTokens.navAccent
                          : AppDesignTokens.borderGray,
                    ),
                  ),
                  child: Text(
                    episodeChipLabel(episode, index),
                    style: TextStyle(
                      color: current
                          ? AppDesignTokens.onAccent
                          : AppDesignTokens.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _PageChip extends StatelessWidget {
  const _PageChip({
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
              fontSize: 12,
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
