import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../community/data/english_browse_actions.dart';
import '../../../community/presentation/english_browse_screen.dart';
import '../../../community/presentation/youtube_browse_screen.dart';
import '../../../drama/presentation/drama_hub_screen.dart';
import '../../../import_course/data/bilibili_cover_refresh.dart';
import '../../../settings/presentation/learning_preferences_screen.dart';
import '../../../shared/presentation/media/cover_image.dart';
import '../../../shared/presentation/pad/app_design_tokens.dart';
import '../../../shared/presentation/shell_top_chrome.dart';
import '../../../sync/data/acquire_api_client.dart';
import '../../../sync/presentation/daily_feed_provider.dart';
import '../../data/video_home_taxonomy.dart';
import '../library_mock_data.dart';
import 'ensuring_course_poster.dart';

export '../../data/video_home_taxonomy.dart'
    show
        VideoColumnKind,
        VideoHomeCategory,
        kVideoColumnCollectionSlots,
        kVideoHomeCategories,
        videoCategoriesOfKind,
        videoCategoryById;

enum VideoHomeModule { bilibili, youtube, drama, site }

/// Subtitle-language badge for a course card: 双语 / 仅英 / null when unknown.
String? videoCourseSubtitleBadge(LibraryCourseData course) {
  bool hasEn = false;
  bool hasCn = false;
  for (final LibraryEpisodeItem ep in course.episodes) {
    hasEn = hasEn || ep.hasEnglishSubtitles;
    hasCn = hasCn || ep.hasChineseSubtitles;
  }
  if (hasEn && hasCn) return '双语';
  if (hasEn) return '仅英';
  final String h = '${course.title} ${course.description}'.toLowerCase();
  if (h.contains('双语') || h.contains('bilingual')) return '双语';
  return null;
}

String _normalizeFeedCoverUrl(String? raw) {
  final String trimmed = (raw ?? '').trim();
  if (trimmed.startsWith('//')) {
    return 'https:$trimmed';
  }
  if (trimmed.startsWith('http://')) {
    return 'https://${trimmed.substring('http://'.length)}';
  }
  return trimmed;
}

String _formatDurationSec(double? sec) {
  if (sec == null || sec <= 0) {
    return '';
  }
  final int total = sec.round();
  final int m = total ~/ 60;
  final int s = total % 60;
  if (m >= 60) {
    final int h = m ~/ 60;
    final int mm = m % 60;
    return '$h:${mm.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }
  return '$m:${s.toString().padLeft(2, '0')}';
}

/// Video module home — top modules + 小鹦看看-style category columns.
class VideoHomeCategoriesView extends ConsumerStatefulWidget {
  const VideoHomeCategoriesView({
    required this.courses,
    required this.onOpenCourse,
    required this.onMore,
    required this.onOpenShelves,
    this.onSearch,
    this.onOpenFiles,
    this.onOpenVip,
    this.onSelectRemoteVideo,
    this.isInTodayPlan,
    this.onSelectDramaCourse,
    this.initialModule = VideoHomeModule.bilibili,
    super.key,
  });

  final List<LibraryCourseData> courses;
  final ValueChanged<LibraryCourseData> onOpenCourse;
  final ValueChanged<VideoHomeCategory> onMore;
  final VoidCallback onOpenShelves;
  final VoidCallback? onSearch;
  final VoidCallback? onOpenFiles;
  final VoidCallback? onOpenVip;
  final ValueChanged<AcquireDailyFeedItemDto>? onSelectRemoteVideo;
  final bool Function(String watchUrl)? isInTodayPlan;
  final ValueChanged<LibraryCourseData>? onSelectDramaCourse;
  final VideoHomeModule initialModule;

  @override
  ConsumerState<VideoHomeCategoriesView> createState() =>
      _VideoHomeCategoriesViewState();
}

class _VideoHomeCategoriesViewState
    extends ConsumerState<VideoHomeCategoriesView> {
  late VideoHomeModule _module;

  @override
  void initState() {
    super.initState();
    _module = widget.initialModule;
  }

  @override
  Widget build(BuildContext context) {
    AppDesignTokens.brightness = Theme.of(context).brightness;
    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                ShellTopChrome(
                  searchHint: '搜索视频',
                  filesLabeled: true,
                  onSearchTap: widget.onSearch,
                  onFilesTap: widget.onOpenFiles,
                ),
                Text(
                  'ACQUIRE ENGLISH',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.65,
                    color: AppDesignTokens.brandTeal,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '视频',
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                    color: AppDesignTokens.textPrimary,
                    height: 1.05,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '分类分栏 · 像小鹦看看一样逛',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    height: 1.3,
                    color: AppDesignTokens.textSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                _ModuleTabs(
                  selected: _module,
                  onSelected: (VideoHomeModule m) {
                    if (m == _module) return;
                    setState(() => _module = m);
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(child: _buildModuleBody()),
        ],
      ),
    );
  }

  Widget _buildModuleBody() {
    switch (_module) {
      case VideoHomeModule.bilibili:
        return _BilibiliColumnsBody(
          courses: widget.courses,
          onOpenCourse: widget.onOpenCourse,
          onMore: widget.onMore,
          onOpenShelves: widget.onOpenShelves,
          onOpenVip: widget.onOpenVip,
        );
      case VideoHomeModule.youtube:
        return YoutubeBrowseScreen(
          embedded: true,
          onSelectVideo: widget.onSelectRemoteVideo,
          isInTodayPlan: widget.isInTodayPlan,
        );
      case VideoHomeModule.drama:
        return DramaHubScreen(
          embedded: true,
          onSelectCourse: widget.onSelectDramaCourse,
          onSwitchToVideos: () =>
              setState(() => _module = VideoHomeModule.bilibili),
        );
      case VideoHomeModule.site:
        return EnglishBrowseScreen(
          embedded: true,
          onSelectVideo: widget.onSelectRemoteVideo,
          isInTodayPlan: widget.isInTodayPlan,
        );
    }
  }
}

class _ModuleTabs extends StatelessWidget {
  const _ModuleTabs({
    required this.selected,
    required this.onSelected,
  });

  final VideoHomeModule selected;
  final ValueChanged<VideoHomeModule> onSelected;

  static const List<(VideoHomeModule, String)> _items =
      <(VideoHomeModule, String)>[
    (VideoHomeModule.bilibili, 'B站'),
    (VideoHomeModule.youtube, '油管'),
    (VideoHomeModule.drama, '美剧'),
    (VideoHomeModule.site, '全站'),
  ];

  @override
  Widget build(BuildContext context) {
    final Color accent = AppDesignTokens.navAccent;
    return Row(
      children: <Widget>[
        for (final (VideoHomeModule module, String label) in _items)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: Material(
                color: selected == module
                    ? accent
                    : AppDesignTokens.appWhite,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => onSelected(module),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: selected == module
                          ? null
                          : Border.all(color: AppDesignTokens.borderGray),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      label,
                      style: TextStyle(
                        color: selected == module
                            ? AppDesignTokens.onAccent
                            : AppDesignTokens.textPrimary,
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// B站 tab — horizontal category rails (小鹦看看 style).
class _BilibiliColumnsBody extends ConsumerWidget {
  const _BilibiliColumnsBody({
    required this.courses,
    required this.onOpenCourse,
    required this.onMore,
    required this.onOpenShelves,
    this.onOpenVip,
  });

  final List<LibraryCourseData> courses;
  final ValueChanged<LibraryCourseData> onOpenCourse;
  final ValueChanged<VideoHomeCategory> onMore;
  final VoidCallback onOpenShelves;
  final VoidCallback? onOpenVip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<AcquireDailyFeedItemDto> feed = ref.watch(dailyFeedProvider);
    final List<LibraryCourseData> libraryItems = courses.take(12).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
      children: <Widget>[
        if (onOpenVip != null) ...<Widget>[
          _VipStrip(onTap: onOpenVip),
          const SizedBox(height: 14),
        ],
        _RailHeader(
          title: '每日精选',
          subtitle: '全英原声 · 按水平推荐',
          actionLabel: '更多',
          onAction: () => onMore(kVideoHomeCategories.first),
        ),
        const SizedBox(height: 10),
        if (feed.isEmpty)
          _EmptyFeedCard(
            onOpenPrefs: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const LearningPreferencesScreen(),
                ),
              );
            },
          )
        else
          _FeedCoverRail(items: feed.take(12).toList(growable: false)),
        const SizedBox(height: 18),
        _RailHeader(
          title: '兴趣专栏',
          subtitle: '每栏 $kVideoColumnCollectionSlots 个全英合集',
        ),
        const SizedBox(height: 8),
        for (final VideoHomeCategory cat
            in videoCategoriesOfKind(VideoColumnKind.interest))
          _CategoryCoverRail(
            category: cat,
            courses: courses.where(cat.match).take(8).toList(growable: false),
            feedFallback: feed.take(6).toList(growable: false),
            onOpenCourse: onOpenCourse,
            onMore: () => onMore(cat),
          ),
        const SizedBox(height: 8),
        _RailHeader(
          title: '技能专栏',
          subtitle: '演讲 · 口语 · 听力 · 发音 · 考试',
        ),
        const SizedBox(height: 8),
        for (final VideoHomeCategory cat
            in videoCategoriesOfKind(VideoColumnKind.skill))
          _CategoryCoverRail(
            category: cat,
            courses: courses.where(cat.match).take(8).toList(growable: false),
            feedFallback: feed.take(6).toList(growable: false),
            onOpenCourse: onOpenCourse,
            onMore: () => onMore(cat),
          ),
        const SizedBox(height: 8),
        _RailHeader(
          title: '年级专栏',
          subtitle: '小学到职场成人 · 难度分轨',
        ),
        const SizedBox(height: 8),
        for (final VideoHomeCategory cat
            in videoCategoriesOfKind(VideoColumnKind.grade))
          _CategoryCoverRail(
            category: cat,
            courses: courses.where(cat.match).take(8).toList(growable: false),
            feedFallback: feed.take(6).toList(growable: false),
            onOpenCourse: onOpenCourse,
            onMore: () => onMore(cat),
          ),
        if (libraryItems.isNotEmpty) ...<Widget>[
          const SizedBox(height: 10),
          _RailHeader(
            title: '片库',
            subtitle: '已导入课程',
            actionLabel: '书架',
            onAction: onOpenShelves,
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 148,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: libraryItems.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (BuildContext context, int i) {
                final LibraryCourseData course = libraryItems[i];
                return _CourseCoverCard(
                  course: course,
                  onTap: () => onOpenCourse(course),
                );
              },
            ),
          ),
        ],
      ],
    );
  }
}

class _RailHeader extends StatelessWidget {
  const _RailHeader({
    required this.title,
    required this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                title,
                style: TextStyle(
                  color: AppDesignTokens.textPrimary,
                  fontWeight: FontWeight.w900,
                  fontSize: 17,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(
                  color: AppDesignTokens.textSecondary,
                  fontWeight: FontWeight.w600,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
        if (actionLabel != null)
          TextButton(
            onPressed: onAction,
            style: TextButton.styleFrom(
              foregroundColor: AppDesignTokens.navAccent,
              padding: EdgeInsets.zero,
              minimumSize: const Size(0, 32),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(
              '$actionLabel ›',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
            ),
          ),
      ],
    );
  }
}

class _CategoryCoverRail extends StatelessWidget {
  const _CategoryCoverRail({
    required this.category,
    required this.courses,
    required this.feedFallback,
    required this.onOpenCourse,
    required this.onMore,
  });

  final VideoHomeCategory category;
  final List<LibraryCourseData> courses;
  final List<AcquireDailyFeedItemDto> feedFallback;
  final ValueChanged<LibraryCourseData> onOpenCourse;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          InkWell(
            onTap: onMore,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      category.title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: AppDesignTokens.textPrimary,
                      ),
                    ),
                  ),
                  Text(
                    '更多 ›',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: AppDesignTokens.navAccent,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 148,
            child: courses.isNotEmpty
                ? ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: courses.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 10),
                    itemBuilder: (BuildContext context, int i) {
                      return _CourseCoverCard(
                        course: courses[i],
                        onTap: () => onOpenCourse(courses[i]),
                      );
                    },
                  )
                : feedFallback.isNotEmpty
                    ? _FeedCoverRail(items: feedFallback)
                    : _EmptyRailPlaceholder(subtitle: category.subtitle),
          ),
        ],
      ),
    );
  }
}

class _FeedCoverRail extends StatelessWidget {
  const _FeedCoverRail({required this.items});

  final List<AcquireDailyFeedItemDto> items;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 148,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (BuildContext context, int i) {
          return _FeedCoverCard(item: items[i]);
        },
      ),
    );
  }
}

class _FeedCoverCard extends ConsumerWidget {
  const _FeedCoverCard({required this.item});

  final AcquireDailyFeedItemDto item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String duration = _formatDurationSec(item.durationSec);
    return SizedBox(
      width: 168,
      child: Material(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => unawaited(
            openEnglishBrowsePreview(context, ref, item: item),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    _VideoRowThumbnail(coverPath: item.coverUrl ?? ''),
                    if (duration.isNotEmpty)
                      Positioned(
                        right: 6,
                        bottom: 6,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black54,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            duration,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
                child: Text(
                  item.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppDesignTokens.textPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                    height: 1.25,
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

class _CourseCoverCard extends StatelessWidget {
  const _CourseCoverCard({
    required this.course,
    required this.onTap,
  });

  final LibraryCourseData course;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 168,
      child: Material(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: EnsuringCoursePoster(
                  course: course,
                  borderRadius: BorderRadius.zero,
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
                child: Text(
                  libraryCourseDisplayTitle(course),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppDesignTokens.textPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                    height: 1.25,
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

class _EmptyRailPlaceholder extends StatelessWidget {
  const _EmptyRailPlaceholder({required this.subtitle});

  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 18),
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      child: Text(
        '$subtitle · 合集筹备中',
        style: TextStyle(
          color: AppDesignTokens.textSecondary,
          fontWeight: FontWeight.w600,
          fontSize: 12,
        ),
      ),
    );
  }
}

class _EmptyFeedCard extends StatelessWidget {
  const _EmptyFeedCard({required this.onOpenPrefs});

  final VoidCallback onOpenPrefs;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '设置兴趣后，这里会按水平推荐 B站英语视频。',
            style: TextStyle(
              color: AppDesignTokens.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 12),
          TextButton(
            onPressed: onOpenPrefs,
            child: const Text('去设置兴趣'),
          ),
        ],
      ),
    );
  }
}

class _VideoRowThumbnail extends StatelessWidget {
  const _VideoRowThumbnail({required this.coverPath});

  final String coverPath;

  @override
  Widget build(BuildContext context) {
    final String path = _normalizeFeedCoverUrl(coverPath);
    if (!isDisplayableCover(path)) {
      return ColoredBox(
        color: AppDesignTokens.borderGray.withValues(alpha: 0.45),
        child: Center(
          child: Icon(
            Icons.movie_outlined,
            color: AppDesignTokens.textSecondary,
            size: 28,
          ),
        ),
      );
    }
    return CoverImage(
      path: path,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => ColoredBox(
        color: AppDesignTokens.borderGray.withValues(alpha: 0.45),
        child: Center(
          child: Icon(
            Icons.movie_outlined,
            color: AppDesignTokens.textSecondary,
            size: 28,
          ),
        ),
      ),
    );
  }
}

class _VipStrip extends StatelessWidget {
  const _VipStrip({this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        key: const ValueKey<String>('video-home-vip-strip'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: AppDesignTokens.navAccent.withValues(alpha: 0.45),
            ),
          ),
          child: Row(
            children: <Widget>[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: AppDesignTokens.navAccent,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'VIP',
                  style: TextStyle(
                    color: AppDesignTokens.onAccent,
                    fontWeight: FontWeight.w900,
                    fontSize: 11,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '磨耳朵精选 · 悬浮 CD 后台听',
                  style: TextStyle(
                    color: AppDesignTokens.textPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: AppDesignTokens.navAccent,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
