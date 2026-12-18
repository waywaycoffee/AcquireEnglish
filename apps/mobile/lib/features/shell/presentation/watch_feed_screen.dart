import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/presentation/perf/frame_jank_meter.dart';
import '../../shared/presentation/perf/perf_ab.dart';
import 'package:go_router/go_router.dart';

import '../../../router/app_router.dart';
import '../../home/presentation/home_inpage_tabs.dart';
import '../../home/presentation/widgets/today_study_section.dart';
import '../../library/data/video_home_taxonomy.dart';
import '../../library/presentation/library_catalog_provider.dart';
import '../../library/presentation/library_mock_data.dart';
import '../../library/presentation/widgets/library_course_poster.dart';
import '../../library/presentation/widgets/video_level_label.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../shared/presentation/pad/arcade_hub_theme.dart';
import '../../word_guard/presentation/pet_companion.dart';
import '../../shared/presentation/pad/pencil_hub.dart';
import 'shell_page.dart';
import 'watch_shelf_grid.dart';
import 'watch_swipe.dart';

enum WatchLaneId { inProgress, recommend, film, cartoon, study }

class WatchFine {
  const WatchFine(this.id, this.label);

  final String id;
  final String label;
}

const int _episodePageSize = 20;

/// 看看: one card per collection. A tap opens the episode you left off,
/// the same way a note opens in a feed. Episodes stay behind that card.
class WatchFeedScreen extends ConsumerStatefulWidget {
  const WatchFeedScreen({super.key});

  @override
  ConsumerState<WatchFeedScreen> createState() => _WatchFeedScreenState();
}

class _WatchFeedScreenState extends ConsumerState<WatchFeedScreen> {
  WatchLaneId _lane = WatchLaneId.inProgress;
  String _fine = 'all';

  @override
  Widget build(BuildContext context) {
    final Stopwatch pageSw = Stopwatch()..start();
    final Widget built = _buildPage(context);
    FrameJankMeter.spanAccum('watch.build', pageSw.elapsedMicroseconds);
    return built;
  }

  Widget _buildPage(BuildContext context) {
    final Stopwatch coursesSw = Stopwatch()..start();
    final List<LibraryCourseData> catalog = ref.watch(libraryCatalogProvider);
    final List<LibraryCourseData> courses = watchCoursesFor(
      all: catalog,
      lane: _lane,
      fineId: _fine,
    );
    final List<LibraryCourseData> recent = watchCoursesFor(
      all: catalog,
      lane: WatchLaneId.inProgress,
      fineId: 'all',
    );
    final LibraryCourseData? preview = recent.isEmpty ? null : recent.first;
    final LibraryEpisodeItem? previewEpisode = preview == null
        ? null
        : resumeEpisode(preview) ?? preview.episodes.first;
    FrameJankMeter.spanAccum('watch.courses', coursesSw.elapsedMicroseconds);

    return ShellPage(
      destination: AppNavDestination.library,
      title: '看看',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          IconButton(
            tooltip: '磨耳朵',
            icon: Icon(Icons.headphones_rounded, color: context.arcade.mint),
            onPressed: () => context.push('/ear-grind'),
          ),
        ],
      ),
      clearStatusBar: true,
      child: Column(
        children: <Widget>[
          const HomeInpageTabBar(),
          Expanded(
            child: _Feed(
              lane: _lane,
              fineId: _fine,
              fines: watchFinesFor(_lane),
              courses: courses,
              preview: preview,
              previewEpisode: previewEpisode,
              onLane: (WatchLaneId lane) => setState(() {
                _lane = lane;
                _fine = 'all';
              }),
              onFine: (String id) => setState(() => _fine = id),
              onOpen: (LibraryCourseData course) => _open(courses, course),
              onSearch: () => context.go('/library?view=list'),
              onImport: () => context.push(SGRoute.importCourse.route),
              onResume: () {
                if (recent.isEmpty) {
                  context.push('/library?view=list');
                } else {
                  _open(recent, recent.first);
                }
              },
            ),
          ),
        ],
      ),
    );
  }

  void _open(List<LibraryCourseData> courses, LibraryCourseData course) {
    if (course.episodes.isEmpty) return;
    final int start = courses.indexWhere(
      (LibraryCourseData item) => item.id == course.id,
    );
    WatchSwipeSession.arm(<WatchSwipeStop>[
      for (final LibraryCourseData item in courses)
        if (item.episodes.isNotEmpty)
          WatchSwipeStop(
            courseId: item.id,
            episodeId: (resumeEpisode(item) ?? item.episodes.first).id,
            title: item.title,
          ),
    ], start < 0 ? 0 : start);
    _play(course, resumeEpisode(course) ?? course.episodes.first);
  }

  void _play(LibraryCourseData course, LibraryEpisodeItem episode) {
    context.pushNamed(
      SGRoute.player.name,
      pathParameters: <String, String>{'episodeId': episode.id},
      queryParameters: <String, String>{'courseId': course.id, 'autoplay': '1'},
    );
  }
}

List<WatchFine> watchFinesFor(WatchLaneId lane) {
  return switch (lane) {
    // 我在看 = 首页那张「今日学习」卡片（继续看的视频 + 今日阅读书 + 词句数），
    // 不参与视频分类筛选，所以没有二级 chip。
    WatchLaneId.inProgress => const <WatchFine>[],
    WatchLaneId.recommend => const <WatchFine>[
      WatchFine('all', '全部'),
      WatchFine('interest_travel', '旅行'),
      WatchFine('interest_games', '游戏'),
      WatchFine('interest_campus', '校园'),
      WatchFine('interest_business', '职场'),
      WatchFine('interest_tech', '科技'),
      WatchFine('interest_daily', '日常'),
      WatchFine('oral', '口语'),
    ],
    WatchLaneId.film => const <WatchFine>[
      WatchFine('all', '全部'),
      WatchFine('interest_drama', '美剧'),
      WatchFine('ted', '演讲'),
    ],
    WatchLaneId.cartoon => const <WatchFine>[
      WatchFine('all', '全部'),
      WatchFine('kids', '少儿'),
      WatchFine('anime', '动漫'),
    ],
    WatchLaneId.study => const <WatchFine>[
      WatchFine('all', '全部'),
      WatchFine('oral', '口语'),
      WatchFine('ted', '演讲'),
      WatchFine('exam', '考试'),
    ],
  };
}

/// First row picks the lane. Second row narrows it. 推荐 keeps everything.
List<LibraryCourseData> watchCoursesFor({
  required List<LibraryCourseData> all,
  required WatchLaneId lane,
  required String fineId,
}) {
  final List<LibraryCourseData> withEpisodes = all
      .where((LibraryCourseData course) => course.episodes.isNotEmpty)
      .where((LibraryCourseData course) => _inLane(course, lane))
      .where((LibraryCourseData course) => _matchesFine(course, fineId))
      .toList(growable: false);
  return pinRecentCollections(withEpisodes);
}

bool _isVolkaOrBob(LibraryCourseData course) {
  final String blob =
      '${course.id} ${course.title} ${course.sourceLabel} ${course.category}'
          .toLowerCase();
  return blob.contains('volka') ||
      blob.contains('bob the canadian') ||
      blob.contains('bob canadian') ||
      blob.contains('learn english with bob');
}

bool _inLane(LibraryCourseData course, WatchLaneId lane) {
  // Volka / Bob 归追更，在看看里只进「推荐」和「我在看」，不占影视、动画、学习。
  if (_isVolkaOrBob(course)) {
    return lane == WatchLaneId.inProgress || lane == WatchLaneId.recommend;
  }
  switch (lane) {
    case WatchLaneId.cartoon:
      return _isCartoon(course);
    case WatchLaneId.film:
      return !_isCartoon(course) &&
          (_matchesFine(course, 'interest_drama') ||
              _matchesCategory(course, 'ted'));
    case WatchLaneId.study:
      return _matchesCategory(course, 'oral') ||
          _matchesCategory(course, 'ted') ||
          _matchesCategory(course, 'exam');
    case WatchLaneId.inProgress:
    case WatchLaneId.recommend:
      return true;
  }
}

bool _isKnownKidsShow(String blob) {
  const List<String> names = <String>[
    '少儿',
    '儿童',
    '小猪佩奇',
    '粉红猪小妹',
    'peppa',
    '汪汪队',
    'paw patrol',
    'wow english',
    '布鲁伊',
    'bluey',
    '海底小纵队',
    'octonauts',
    '小羊肖恩',
    'shaun the sheep',
    '爱探险的朵拉',
    'dora the explorer',
    'super simple songs',
    'cocomelon',
    '睡衣小英雄',
  ];
  for (final String name in names) {
    if (blob.contains(name)) return true;
  }
  return false;
}

bool _matchesFine(LibraryCourseData course, String fineId) {
  if (_isVolkaOrBob(course)) {
    return fineId == 'all' || fineId == 'interest_daily';
  }
  if (fineId == 'all') return true;
  if (fineId == 'interest_drama') {
    // Imported series often have only the show's title and no category.
    const seriesTitles = ['绝望主妇', '生活大爆炸', '老友记', '摩登家庭', '破产姐妹'];
    if (seriesTitles.any(course.title.contains)) return true;
  }
  if (fineId == 'kids') {
    return _isKnownKidsShow(_blob(course));
  }
  if (fineId == 'anime') {
    final String blob = _blob(course);
    return blob.contains('动漫') || blob.contains('anime');
  }
  return _matchesCategory(course, fineId);
}

bool _matchesCategory(LibraryCourseData course, String id) {
  final VideoHomeCategory? category = videoCategoryById(id);
  if (category == null) return false;
  return category.matchesCourse(course);
}

String _blob(LibraryCourseData course) {
  return '${course.category} ${course.title} ${course.description}'
      .toLowerCase();
}

bool _isCartoon(LibraryCourseData course) {
  final String blob = _blob(course);
  return blob.contains('动画') ||
      blob.contains('卡通') ||
      blob.contains('少儿') ||
      blob.contains('儿童') ||
      blob.contains('动漫') ||
      blob.contains('anime') ||
      blob.contains('cartoon') ||
      _isKnownKidsShow(blob);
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
    required this.fineId,
    required this.fines,
    required this.courses,
    required this.preview,
    required this.previewEpisode,
    required this.onLane,
    required this.onFine,
    required this.onOpen,
    required this.onSearch,
    required this.onImport,
    required this.onResume,
  });

  final WatchLaneId lane;
  final String fineId;
  final List<WatchFine> fines;
  final List<LibraryCourseData> courses;
  final LibraryCourseData? preview;
  final LibraryEpisodeItem? previewEpisode;
  final ValueChanged<WatchLaneId> onLane;
  final ValueChanged<String> onFine;
  final ValueChanged<LibraryCourseData> onOpen;
  final VoidCallback onSearch;
  final VoidCallback onImport;
  final VoidCallback onResume;

  @override
  Widget build(BuildContext context) {
    final bool pinned =
        courses.isNotEmpty && (courses.first.lastStudiedAtMs ?? 0) > 0;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
      children: <Widget>[
        _FeedActions(onSearch: onSearch, onImport: onImport),
        const SizedBox(height: 10),
        Row(
          children: <Widget>[
            Expanded(
              child: _ActionButton(
                icon: Icons.folder_outlined,
                label: '本地文件',
                onTap: () => context.push('/library/local-files'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _ActionButton(
                icon: Icons.video_library_outlined,
                label: '视频库',
                onTap: onSearch,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        PencilGrid(
          actions: <HubAction>[
            hubLink(context, '磨耳朵', Icons.headphones, '/ear-grind'),
            hubLink(context, '配音', Icons.mic_none, '/library?tab=dub'),
            hubLink(context, '剧场', Icons.movie_outlined, '/drama'),
            hubLink(
              context,
              'YouTube',
              Icons.play_circle_outline,
              '/library?tab=youtube',
            ),
          ],
        ),
        const SizedBox(height: 16),
        SizedBox(
          height: 36,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: WatchLaneId.values.length,
            separatorBuilder: (_, __) => const SizedBox(width: 16),
            itemBuilder: (BuildContext context, int index) {
              final WatchLaneId item = WatchLaneId.values[index];
              final bool selected = item == lane;
              return _TopTab(
                label: switch (item) {
                  WatchLaneId.inProgress => '我在看',
                  WatchLaneId.recommend => '推荐',
                  WatchLaneId.film => '影视',
                  WatchLaneId.cartoon => '动画',
                  WatchLaneId.study => '学习',
                },
                selected: selected,
                onTap: () => onLane(item),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        if (fines.isNotEmpty) ...<Widget>[
          SizedBox(
            height: 32,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: fines.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (BuildContext context, int index) {
                final WatchFine fine = fines[index];
                return _LaneChip(
                  label: fine.label,
                  selected: fine.id == fineId,
                  onTap: () => onFine(fine.id),
                );
              },
            ),
          ),
          const SizedBox(height: 12),
        ] else
          const SizedBox(height: 4),
        PencilHero(
          title: '默认视频',
          subtitle: preview?.title ?? '跟着视频练听力',
          action: preview == null ? '打开视频库' : '播放视频',
          previewIcon: Icons.play_circle_outline,
          coverPath: previewEpisode?.coverImage.isNotEmpty == true
              ? previewEpisode!.coverImage
              : preview?.coverImage ?? '',
          tint: HubTint.blue,
          height: 172,
          petMotion: DoorPetMotion.watch,
          onPressed: onResume,
        ),
        const SizedBox(height: 12),
        _ResumeLink(icon: Icons.play_arrow, title: '继续观看', onTap: onResume),
        const SizedBox(height: 10),
        _ResumeLink(
          icon: Icons.menu_book_outlined,
          title: '继续阅读',
          onTap: () => context.push('/reading'),
        ),
        const SizedBox(height: 10),
        _ResumeLink(
          icon: Icons.checklist,
          title: '今日待办',
          onTap: () => context.go(HomeInpageTab.study.route),
        ),
        const SizedBox(height: 12),
        if (PerfAb.isOff('watch.sections'))
          const SizedBox(height: 200)
        else if (lane == WatchLaneId.inProgress)
          // 原首页「今日学习」卡片原样保留，只是从首页搬进看看的第一个页签。
          const TodayStudySection()
        else if (courses.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 48),
            child: Text(
              '这个分类还没有视频',
              style: TextStyle(color: context.arcade.mist),
            ),
          )
        else
          WatchShelfGrid(
            entries: watchShelfEntries(
              courses: courses,
              pinned: pinned,
              onOpen: onOpen,
            ),
          ),
      ],
    );
  }
}

/// 首页货架：封面 + 等级标签 + 左下角胶囊 + 标题，和视频库共用同一份列布局。
List<WatchShelfEntry> watchShelfEntries({
  required List<LibraryCourseData> courses,
  required bool pinned,
  required ValueChanged<LibraryCourseData> onOpen,
}) {
  return <WatchShelfEntry>[
    for (final (int i, LibraryCourseData course) in courses.indexed)
      () {
        final int count = course.episodes.length;
        final LibraryEpisodeItem? resume = resumeEpisode(course);
        final String? seen = resume == null
            ? null
            : '看到第 ${episodeChipLabel(resume, course.episodes.indexOf(resume))} 集';
        return WatchShelfEntry(
          poster: LibraryCoursePoster(
            title: libraryCourseDisplayTitle(course),
            path: course.coverImage,
            borderRadius: BorderRadius.circular(8),
          ),
          topLeft: VideoLevelLabel(course: course),
          title: libraryCourseDisplayTitle(course),
          pills: <String>[
            if (pinned && i == 0) '刚看过',
            count > 1 ? '合集 · 共 $count 集' : '视频',
            if (seen != null) seen,
          ],
          footer: courseNeedsYoutubeLadder(course) ? kYoutubeLadderLabel : null,
          onTap: () => onOpen(course),
        );
      }(),
  ];
}

class _FeedActions extends StatelessWidget {
  const _FeedActions({required this.onSearch, required this.onImport});

  final VoidCallback onSearch;
  final VoidCallback onImport;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(
          child: _ActionButton(
            icon: Icons.search,
            label: '搜索视频',
            onTap: onSearch,
          ),
        ),
        const SizedBox(width: 8),
        _ActionButton(
          icon: Icons.file_upload_outlined,
          label: '导入视频',
          onTap: onImport,
        ),
      ],
    );
  }
}

class _ResumeLink extends StatelessWidget {
  const _ResumeLink({
    required this.icon,
    required this.title,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Material(
    color: context.arcade.panel,
    borderRadius: BorderRadius.circular(16),
    child: ListTile(
      leading: Icon(icon, color: context.arcade.coral),
      title: Text(title),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    ),
  );
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.arcade.panel,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 18, color: context.arcade.mist),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: context.arcade.snow,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TopTab extends StatelessWidget {
  const _TopTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color color = selected ? context.arcade.snow : context.arcade.mist;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  style: TextStyle(
                    color: color,
                    fontSize: selected ? 16 : 15,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 3),
            Container(
              width: 16,
              height: 3,
              decoration: BoxDecoration(
                color: selected ? context.arcade.coral : Colors.transparent,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ],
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
      color: selected ? context.arcade.tile : context.arcade.panel,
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
              color: selected ? context.arcade.coral : context.arcade.mist,
            ),
          ),
        ),
      ),
    );
  }
}
