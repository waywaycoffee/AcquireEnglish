import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:go_router/go_router.dart';

import '../../../router/app_router.dart';
import '../../discovery/presentation/followed_creators_screen.dart';
import '../../home/presentation/learning_dashboard_provider.dart';
import '../../library/data/video_home_taxonomy.dart';
import '../../library/presentation/library_catalog_provider.dart';
import '../../library/presentation/library_mock_data.dart';
import '../../library/presentation/widgets/ensuring_course_poster.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../shared/presentation/perf/frame_jank_meter.dart';
import 'arcade.dart';
import 'shell_page.dart';
import 'shortcut_group.dart';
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
    final List<LibraryCourseData> courses = watchCoursesFor(
      all: ref.watch(libraryCatalogProvider),
      lane: _lane,
      fineId: _fine,
    );
    FrameJankMeter.spanAccum('watch.courses', coursesSw.elapsedMicroseconds);

    return ShellPage(
      destination: AppNavDestination.library,
      title: '看看',
      trailing: IconButton(
        tooltip: '三遍学习法',
        color: context.arcade.mist,
        icon: const Icon(Icons.help_outline_rounded),
        onPressed: () => context.push('/guide'),
      ),
      child: _Feed(
        lane: _lane,
        fineId: _fine,
        fines: watchFinesFor(_lane),
        courses: courses,
        onLane: (WatchLaneId lane) => setState(() {
          _lane = lane;
          _fine = 'all';
        }),
        onFine: (String id) => setState(() => _fine = id),
        onOpen: (LibraryCourseData course) => _open(courses, course),
        onSearch: () => context.push('/library?tab=english&search=1'),
        onImport: () => context.push(SGRoute.importCourse.route),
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
    const List<String> seriesTitles = <String>[
      '绝望主妇',
      '生活大爆炸',
      '老友记',
      '摩登家庭',
      '破产姐妹',
    ];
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

class _Feed extends ConsumerWidget {
  const _Feed({
    required this.lane,
    required this.fineId,
    required this.fines,
    required this.courses,
    required this.onLane,
    required this.onFine,
    required this.onOpen,
    required this.onSearch,
    required this.onImport,
  });

  final WatchLaneId lane;
  final String fineId;
  final List<WatchFine> fines;
  final List<LibraryCourseData> courses;
  final ValueChanged<WatchLaneId> onLane;
  final ValueChanged<String> onFine;
  final ValueChanged<LibraryCourseData> onOpen;
  final VoidCallback onSearch;
  final VoidCallback onImport;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final LibraryCourseData? current = courses.firstOrNull;
    final LibraryEpisodeItem? episode = current == null
        ? null
        : resumeEpisode(current) ?? current.episodes.first;
    final LearningDailyRecord today = ref.watch(learningActivityProvider).today;
    final int seconds = today.videoStudyMilliseconds ~/ 1000;

    final List<LibraryCourseData> left = <LibraryCourseData>[];
    final List<LibraryCourseData> right = <LibraryCourseData>[];
    for (int i = 0; i < courses.length; i++) {
      (i.isEven ? left : right).add(courses[i]);
    }
    final bool pinned =
        courses.isNotEmpty && (courses.first.lastStudiedAtMs ?? 0) > 0;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: <Widget>[
        ArcadeHero(
          petMotion: DoorPetMotion.watch,
          tag: '今日放映',
          extra: current == null
              ? ''
              : '第 ${current.episodes.indexOf(episode!) + 1} 集',
          title: current == null
              ? '选择一段视频'
              : libraryCourseDisplayTitle(current),
          subtitle: episode?.title ?? '从视频库选课，或导入本地视频',
          action: episode == null
              ? '浏览视频'
              : episode.progressPercent > 0
              ? '继续观看'
              : '开始观看',
          image: 'growth-level-7.webp',
          onTap: () => current == null ? onSearch() : onOpen(current),
          caption: '播放进度',
          status: '${episode?.progressPercent ?? 0}%',
          value: (episode?.progressPercent ?? 0) / 100,
          note: today.watchedVideoKeys.isNotEmpty || seconds >= 120
              ? '视听已完成 · 今天看了 ${today.watchedVideoKeys.length} 段，共 ${seconds ~/ 60} 分 ${seconds % 60} 秒'
              : '已观看 $seconds 秒 · 看完一段或再看 ${120 - seconds} 秒',
        ),
        ArcadeTitle(
          '放映单',
          trailing: TextButton.icon(
            style: TextButton.styleFrom(
              foregroundColor: context.arcade.mist,
              backgroundColor: context.arcade.tile,
              visualDensity: VisualDensity.compact,
            ),
            onPressed: onSearch,
            icon: const Icon(Icons.search, size: 16),
            label: const Text('搜索视频'),
          ),
        ),
        ArcadePanel(
          padding: 6,
          child: Column(
            children: <Widget>[
              if (courses.isEmpty)
                ArcadeRow(
                  icon: Icons.file_upload_outlined,
                  label: '导入第一段视频',
                  detail: '选择本地文件或链接',
                  onTap: onImport,
                ),
              for (final (int i, LibraryCourseData course)
                  in courses.take(2).indexed)
                ArcadeRow(
                  icon: Icons.play_arrow_rounded,
                  label: libraryCourseDisplayTitle(course),
                  detail:
                      '${course.completedEpisodes} / ${course.episodes.length} 集',
                  onTap: () => onOpen(course),
                  color: i == 0 ? context.arcade.mint : context.arcade.coral,
                  end: Text(
                    '${course.progressPercent}%',
                    style: context.arcade.text(
                      11,
                      i == 0 ? context.arcade.mint : context.arcade.coral,
                    ),
                  ),
                ),
            ],
          ),
        ),
        ShortcutGroup(
          title: '全部入口',
          items: <DoorShortcut>[
            const DoorShortcut(
              Icons.play_arrow_outlined,
              '视频库',
              '/library?view=list',
            ),
            const DoorShortcut(
              Icons.folder_open,
              '本地文件',
              '/library/local-files',
            ),
            const DoorShortcut(Icons.headphones, '磨耳朵', '/ear-grind'),
            const DoorShortcut(Icons.mic_none, '配音', '/library?tab=dubbing'),
            const DoorShortcut(
              Icons.movie_outlined,
              '剧场',
              '/library?tab=drama',
            ),
            const DoorShortcut(
              Icons.ondemand_video,
              'YouTube',
              '/library?tab=youtube',
            ),
            DoorShortcut.action(
              Icons.favorite_outline,
              '我的关注',
              () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const FollowedCreatorsScreen(),
                ),
              ),
            ),
            DoorShortcut.action(Icons.file_upload_outlined, '导入视频', onImport),
          ],
        ),
        const SizedBox(height: 18),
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
        if (courses.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 48),
            child: Text(
              '这个分类还没有视频',
              style: TextStyle(color: context.arcade.mist),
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
                    color: context.arcade.tile,
                    child: EnsuringCoursePoster(
                      course: course,
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  Positioned(
                    right: 8,
                    top: 8,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: context.arcade.panel,
                        shape: BoxShape.circle,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(
                          Icons.play_arrow_rounded,
                          size: 14,
                          color: context.arcade.snow,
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
              color: context.arcade.snow,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (courseNeedsYoutubeLadder(course)) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              kYoutubeLadderLabel,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: context.arcade.mist,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                height: 1.3,
              ),
            ),
          ],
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
        color: context.arcade.panel,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Text(
          label,
          style: TextStyle(
            color: context.arcade.snow,
            fontSize: 11,
            fontWeight: FontWeight.w700,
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
