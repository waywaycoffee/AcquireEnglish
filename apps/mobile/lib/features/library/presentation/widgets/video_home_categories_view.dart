import 'dart:async';
import 'dart:developer' as dev;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../community/data/english_browse_actions.dart';
import '../../../shared/presentation/media/cover_disk_cache.dart';
import '../../../shared/presentation/perf/perf_layout_probe.dart';
import '../../../sync/data/video_catalog_index.dart';
import '../../data/authorized_cover_paths.dart';
import '../../../import_course/data/bilibili_cover_refresh.dart';
import '../../../onboarding/presentation/onboarding_provider.dart';
import '../../../settings/presentation/learning_preferences_screen.dart';
import '../../../shared/presentation/media/cover_image.dart';
import '../../../shared/presentation/pad/app_design_tokens.dart';
import '../../../shared/presentation/perf/frame_jank_meter.dart';
import '../../../shared/presentation/shell_top_chrome.dart';
import '../../../sync/data/acquire_api_client.dart';
import '../../../sync/presentation/daily_feed_provider.dart';
import '../../data/video_home_taxonomy.dart';
import '../../data/video_taxonomy_provider.dart';
import '../../domain/episode_local_ready.dart';
import '../library_mock_data.dart';
import 'ensuring_course_poster.dart';

export '../../data/video_home_taxonomy.dart'
    show
        VideoHomeCategory,
        VideoColumnKind,
        kVideoHomeCategories,
        videoCategoryById,
        videoHomeFeaturedRails,
        videoHomeRailsFor,
        bestInterestOrSkillCategoryForFeed,
        bestInterestOrSkillCategoryForCourse;

/// Unified shelf row: daily-feed recommendation and/or imported course.
class VideoHomeShelfItem {
  const VideoHomeShelfItem.feed(this.feed) : course = null;
  const VideoHomeShelfItem.course(this.course) : feed = null;

  final AcquireDailyFeedItemDto? feed;
  final LibraryCourseData? course;

  String get key {
    final AcquireDailyFeedItemDto? f = feed;
    if (f != null) {
      return 'f:${f.watchUrl.isNotEmpty ? f.watchUrl : f.id}';
    }
    return 'c:${course!.id}';
  }

  String get title => feed?.title ?? libraryCourseDisplayTitle(course!);

  /// `series:<id>` when this feed row is one episode of a multi-video run.
  String? get seriesKey {
    final AcquireDailyFeedItemDto? item = feed;
    if (item == null) return null;
    for (final String tag in item.tags) {
      if (tag.startsWith('series:') && tag.length > 'series:'.length) {
        return tag;
      }
    }
    return null;
  }

  bool get isCollection {
    final LibraryCourseData? pack = course;
    if (pack != null && pack.episodes.length > 1) return true;
    return seriesKey != null;
  }
}

/// One card per 合集. Later episodes of the same `series:` stay behind the hook
/// instead of tiling every part on the home waterfall.
List<VideoHomeShelfItem> collapseShelfCollections(
  List<VideoHomeShelfItem> items,
) {
  final Set<String> seenSeries = <String>{};
  final List<VideoHomeShelfItem> out = <VideoHomeShelfItem>[];
  for (final VideoHomeShelfItem item in items) {
    final String? series = item.seriesKey;
    if (series != null && !seenSeries.add(series)) continue;
    out.add(item);
  }
  return out;
}

/// Filter daily feed + library courses with the same taxonomy matchers.
///
/// Interest/skill columns use exclusive best-score assignment so one video
/// does not appear in every weakly matching rail.
List<VideoHomeShelfItem> videoHomeShelfItemsFor({
  required VideoHomeCategory category,
  required List<AcquireDailyFeedItemDto> feed,
  required List<LibraryCourseData> courses,
  int limit = 12,
  bool allowCuratedFallback = false,
}) {
  // 每行都要对整个 feed + 片库做一次关键词打分；而进度更新会让
  // libraryCatalog 的列表对象整体换新（进度每几秒变一次），按对象身份缓存
  // 等于每几秒全量重算一次。这里改用「结构签名」：只有条目集合/标题变化才
  // 失效，进度变化直接复用上一次的入选顺序。
  final int signature = _shelfStructureSignature(feed, courses);
  if (signature != _shelfCacheSignature) {
    _shelfCacheSignature = signature;
    _shelfCache.clear();
  }
  final String cacheKey =
      '${category.id}|$limit|${allowCuratedFallback ? 1 : 0}|${category.kind.name}';
  final List<String>? cachedKeys = _shelfCache[cacheKey];
  if (cachedKeys != null) {
    return _resolveShelfKeys(cachedKeys, feed, courses);
  }
  final Stopwatch sw = Stopwatch()..start();
  final List<VideoHomeShelfItem> computed = _computeShelfItems(
    category: category,
    feed: feed,
    courses: courses,
    limit: limit,
    allowCuratedFallback: allowCuratedFallback,
  );
  _shelfCache[cacheKey] = computed
      .map((VideoHomeShelfItem item) => item.key)
      .toList(growable: false);
  if (FrameJankMeter.enabled) {
    dev.log('[perf] shelf ${category.id} ${sw.elapsedMilliseconds}ms '
        'feed=${feed.length} courses=${courses.length} out=${computed.length}',
        name: 'perf');
  }
  return computed;
}

int _prewarmSignature = -1;

/// 首屏后把 feed 封面按顺序预热到磁盘（并发 4，最多 60 张）。
/// 条目集合稳定，所以之后打开页面是读文件而不是逐张发请求。
void _prewarmFeedCovers(List<AcquireDailyFeedItemDto> feed) {
  if (feed.isEmpty) return;
  final List<String> urls = <String>[];
  for (final AcquireDailyFeedItemDto item in feed) {
    final String cover = authorizedFeedCover(id: item.id, coverUrl: item.coverUrl ?? '');
    if (cover.isNotEmpty) urls.add(cover);
    if (urls.length >= 60) break;
  }
  if (urls.isEmpty) return;
  int hash = 17;
  for (final String u in urls) {
    hash = (hash * 31 + u.length) & 0x3fffffff;
  }
  if (hash == _prewarmSignature) return;
  _prewarmSignature = hash;
  const Map<String, String> headers = <String, String>{
    'User-Agent':
        'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36',
  };
  // 切片预热：先把首屏 12 张补齐，剩下的等首帧稳定后再补第二批。
  // 一次性并发 60 张会和首屏排版抢 IO，反而让封面一张一张往外蹦。
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(
      CoverDiskCache.prewarm(urls.take(12), concurrency: 2, headers: headers),
    );
    if (urls.length <= 12) return;
    Future<void>.delayed(const Duration(milliseconds: 1200), () {
      unawaited(
        CoverDiskCache.prewarm(urls.skip(12), concurrency: 2, headers: headers),
      );
    });
  });
}

/// 结构签名：只反映「有哪些条目、标题是什么」，不含进度/时长等易变字段。
int _shelfStructureSignature(
  List<AcquireDailyFeedItemDto> feed,
  List<LibraryCourseData> courses,
) {
  int hash = 17;
  hash = hash * 31 + feed.length;
  for (final AcquireDailyFeedItemDto item in feed) {
    hash = (hash * 31 + item.id.hashCode + item.title.length) & 0x3fffffff;
  }
  hash = hash * 31 + courses.length;
  for (final LibraryCourseData course in courses) {
    hash = (hash * 31 + course.id.hashCode + course.title.length) & 0x3fffffff;
  }
  return hash;
}

/// 用缓存的 key 顺序，重新绑定到当前对象（进度、封面等取最新值）。
List<VideoHomeShelfItem> _resolveShelfKeys(
  List<String> keys,
  List<AcquireDailyFeedItemDto> feed,
  List<LibraryCourseData> courses,
) {
  final Map<String, AcquireDailyFeedItemDto> feedByKey =
      <String, AcquireDailyFeedItemDto>{};
  for (final AcquireDailyFeedItemDto item in feed) {
    feedByKey['f:${item.watchUrl.isNotEmpty ? item.watchUrl : item.id}'] = item;
  }
  final Map<String, LibraryCourseData> courseById = <String, LibraryCourseData>{};
  for (final LibraryCourseData course in courses) {
    courseById[course.id] = course;
  }
  final List<VideoHomeShelfItem> out = <VideoHomeShelfItem>[];
  for (final String key in keys) {
    final AcquireDailyFeedItemDto? f = feedByKey[key];
    if (f != null) {
      out.add(VideoHomeShelfItem.feed(f));
      continue;
    }
    final String courseId = key.substring(2);
    final LibraryCourseData? c = courseById[courseId];
    if (c != null) out.add(VideoHomeShelfItem.course(c));
  }
  return out;
}

/// 服务端入库分类 → 首页货架的固定映射。
/// 条目只要带上 topic_tags / skill_tag，就直接按标签归行，不再对标题跑
/// 关键词打分（那是冷启时几千次字符串匹配的来源）。
const Map<String, String> _kServerTopicByRail = <String, String>{
  'interest_travel': 'travel',
  'interest_drama': 'film',
  'interest_games': 'gaming',
  'interest_campus': 'campus',
  'interest_business': 'workplace',
  'interest_tech': 'tech',
  'interest_daily': 'daily_life',
};

const Map<String, List<String>> _kServerSkillByRail = <String, List<String>>{
  'oral': <String>['oral_scene', 'shadowing'],
  'ted': <String>['listening_explain'],
};

/// null = 该条目没有服务端标签，调用方继续走关键词兜底。
bool? _serverRailMatch(VideoHomeCategory category, AcquireDailyFeedItemDto item) {
  final String? skill = item.skillTag;
  final bool hasSkill = skill != null && skill.isNotEmpty;
  final bool hasTopic = item.topicTags.isNotEmpty;
  if (!hasSkill && !hasTopic) return null;
  final List<String>? skills = _kServerSkillByRail[category.id];
  if (skills != null) {
    return hasSkill && skills.contains(skill);
  }
  final String? topic = _kServerTopicByRail[category.id];
  if (topic != null) {
    return hasTopic && item.topicTags.contains(topic);
  }
  return null;
}

int _shelfCacheSignature = 0;
final Map<String, List<String>> _shelfCache = <String, List<String>>{};

List<VideoHomeShelfItem> _computeShelfItems({
  required VideoHomeCategory category,
  required List<AcquireDailyFeedItemDto> feed,
  required List<LibraryCourseData> courses,
  required int limit,
  required bool allowCuratedFallback,
}) {
  // 英语学习：只放有集数的课程包，进行中的优先，其次按集数。
  if (category.kind == VideoColumnKind.course) {
    final List<LibraryCourseData> packs = courses
        .where((LibraryCourseData c) => c.episodes.length >= 2)
        .toList(growable: false)
      ..sort(
        (LibraryCourseData a, LibraryCourseData b) =>
            _courseProgressScore(b).compareTo(_courseProgressScore(a)),
      );
    return <VideoHomeShelfItem>[
      for (final LibraryCourseData c in packs.take(limit))
        VideoHomeShelfItem.course(c),
    ];
  }

  final bool exclusive =
      category.kind == VideoColumnKind.interest ||
      category.kind == VideoColumnKind.skill;

  final List<AcquireDailyFeedItemDto> feedHits = feed.where((
    AcquireDailyFeedItemDto item,
  ) {
    final bool? serverMatch = _serverRailMatch(category, item);
    if (serverMatch != null) return serverMatch;
    if (!exclusive) {
      return category.matchesFeed(
        title: item.title,
        description: item.description,
        tags: item.tags,
        author: item.author,
      );
    }
    final VideoHomeCategory? best = bestInterestOrSkillCategoryForFeed(
      title: item.title,
      description: item.description,
      tags: item.tags,
      author: item.author,
    );
    return best?.id == category.id;
  }).toList(growable: false);

  final List<LibraryCourseData> courseHits = courses.where((
    LibraryCourseData course,
  ) {
    if (!exclusive) {
      return category.matchesCourse(course);
    }
    final VideoHomeCategory? best =
        bestInterestOrSkillCategoryForCourse(course);
    return best?.id == category.id;
  }).toList(growable: false);

  final List<VideoHomeShelfItem> out = <VideoHomeShelfItem>[
    for (final AcquireDailyFeedItemDto item in feedHits)
      VideoHomeShelfItem.feed(item),
    for (final LibraryCourseData course in courseHits)
      VideoHomeShelfItem.course(course),
  ];

  if (out.isEmpty &&
      allowCuratedFallback &&
      category.kind == VideoColumnKind.curated) {
    return <VideoHomeShelfItem>[
      for (final AcquireDailyFeedItemDto item in feed.take(limit))
        VideoHomeShelfItem.feed(item),
      for (final LibraryCourseData course in courses.take(limit))
        VideoHomeShelfItem.course(course),
    ].take(limit).toList(growable: false);
  }

  final Set<String> seen = <String>{};
  final List<VideoHomeShelfItem> deduped = <VideoHomeShelfItem>[];
  for (final VideoHomeShelfItem item in out) {
    if (seen.add(item.key)) {
      deduped.add(item);
    }
  }
  // Prefer subtitle-ready / smooth-play items (Minecraft with softsubs first).
  deduped.sort((VideoHomeShelfItem a, VideoHomeShelfItem b) {
    final int byReady =
        _shelfItemReadiness(b).compareTo(_shelfItemReadiness(a));
    if (byReady != 0) return byReady;
    return a.title.compareTo(b.title);
  });
  final List<VideoHomeShelfItem> collapsed = collapseShelfCollections(deduped);
  if (collapsed.length <= limit) return collapsed;
  return collapsed.take(limit).toList(growable: false);
}

/// 课程包排序权重：已开始未完成 > 未开始 > 已完成，再按集数多少。
int _courseProgressScore(LibraryCourseData course) {
  int started = 0;
  int done = 0;
  for (final LibraryEpisodeItem ep in course.episodes) {
    if (ep.completed) {
      done += 1;
    } else if (ep.progressPercent > 0) {
      started += 1;
    }
  }
  final int unfinished = course.episodes.length - done;
  final int state = started > 0 && unfinished > 0
      ? 300
      : (done == 0 ? 200 : 100);
  return state + course.episodes.length.clamp(0, 99);
}

int _shelfItemReadiness(VideoHomeShelfItem item) {
  final LibraryCourseData? course = item.course;
  if (course != null) {
    return coursePlayReadinessScore(course);
  }
  final AcquireDailyFeedItemDto? feed = item.feed;
  if (feed == null) return 0;
  return feedPlayReadinessScore(
    title: feed.title,
    description: feed.description ?? '',
    tags: feed.tags,
  );
}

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

/// Badge for daily-feed cards on the Pencil video home.
String videoFeedSubtitleBadge(AcquireDailyFeedItemDto item) {
  final String hay =
      '${item.title} ${item.description ?? ''} ${item.tags.join(' ')}'
          .toLowerCase();
  if (hay.contains('双语') ||
      hay.contains('bilingual') ||
      hay.contains('中英') ||
      hay.contains('中文字幕')) {
    return '双语';
  }
  return '仅英';
}

/// 授权频道（authorized-<channel>-<youtubeId>）的封面：缓存里可能还是
/// i.ytimg.com，大陆不可达；按 id 还原抽帧接口地址。
String _effectiveFeedCover(AcquireDailyFeedItemDto item) {
  final String normalized = _normalizeFeedCoverUrl(item.coverUrl);
  return _normalizeFeedCoverUrl(
    authorizedFeedCover(id: item.id, coverUrl: normalized),
  );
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

/// Video module home — Xiaohongshu-style chips + a two-column waterfall.
/// A 合集 is one card; its episodes stay behind that card.
class VideoHomeCategoriesView extends ConsumerWidget {
  const VideoHomeCategoriesView({
    required this.courses,
    required this.onOpenCourse,
    required this.onMore,
    this.onSearch,
    this.onOpenFiles,
    this.onOpenChannel,
    super.key,
  });

  final List<LibraryCourseData> courses;
  final ValueChanged<LibraryCourseData> onOpenCourse;
  final ValueChanged<VideoHomeCategory> onMore;
  final VoidCallback? onSearch;
  final VoidCallback? onOpenFiles;
  final ValueChanged<String>? onOpenChannel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    AppDesignTokens.brightness = Theme.of(context).brightness;
    final List<AcquireDailyFeedItemDto> feed = ref.watch(dailyFeedProvider);
    // 本地目录索引：条目集合稳定，封面预热与兜底列表都走它，不依赖实时拼装。
    final VideoCatalogIndex? catalogIndex =
        ref.watch(videoCatalogIndexProvider).asData?.value;
    final profile = ref.watch(onboardingProvider);
    final AsyncValue<VideoTaxonomyData> taxonomyAsync = ref.watch(
      videoTaxonomyProvider,
    );
    final Map<String, dynamic>? taxonomy = taxonomyAsync.asData?.value.raw;
    final List<VideoHomeCategory> rails = videoHomeFeaturedRails(
      interestIds: profile.interestIds,
      taxonomy: taxonomy,
    );
    // Interest rails are grouped; the first one carries a one-line hint so the
    // order is legible without opening settings.
    String? firstInterestId;
    for (final VideoHomeCategory c in rails) {
      if (c.kind == VideoColumnKind.interest) {
        firstInterestId = c.id;
        break;
      }
    }
    final List<AcquireDailyFeedItemDto> indexItems =
        catalogIndex?.items ?? const <AcquireDailyFeedItemDto>[];
    _prewarmFeedCovers(indexItems.isNotEmpty ? indexItems : feed);
    final bool isExamSeason = _isExamSeason(DateTime.now());
    // 图片缓存上限统一在 main.dart 设置；页面内抬高会把别的页面挤到 swap，
    // 低内存机上表现为整机发卡。

    return SafeArea(
      bottom: false,
      child: _VideoDiscoverBody(
        rails: rails,
        firstInterestId: firstInterestId,
        feed: feed,
        courses: courses,
        isExamSeason: isExamSeason,
        onOpenCourse: onOpenCourse,
        onMore: onMore,
        onSearch: onSearch,
        onOpenFiles: onOpenFiles,
        onOpenChannel: onOpenChannel,
        onOpenPrefs: () {
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const LearningPreferencesScreen(),
            ),
          );
        },
      ),
    );
  }
}

/// Chips pick one channel. The waterfall under them shows that channel only,
/// and a 合集 is a single card rather than a row of its episodes.
class _VideoDiscoverBody extends StatefulWidget {
  const _VideoDiscoverBody({
    required this.rails,
    required this.firstInterestId,
    required this.feed,
    required this.courses,
    required this.isExamSeason,
    required this.onOpenCourse,
    required this.onMore,
    required this.onOpenPrefs,
    this.onSearch,
    this.onOpenFiles,
    this.onOpenChannel,
  });

  final List<VideoHomeCategory> rails;
  final String? firstInterestId;
  final List<AcquireDailyFeedItemDto> feed;
  final List<LibraryCourseData> courses;
  final bool isExamSeason;
  final ValueChanged<LibraryCourseData> onOpenCourse;
  final ValueChanged<VideoHomeCategory> onMore;
  final VoidCallback onOpenPrefs;
  final VoidCallback? onSearch;
  final VoidCallback? onOpenFiles;
  final ValueChanged<String>? onOpenChannel;

  @override
  State<_VideoDiscoverBody> createState() => _VideoDiscoverBodyState();
}

class _VideoDiscoverBodyState extends State<_VideoDiscoverBody> {
  String? _selectedId;

  VideoHomeCategory? get _selected {
    final List<VideoHomeCategory> rails = widget.rails;
    if (rails.isEmpty) return null;
    for (final VideoHomeCategory cat in rails) {
      if (cat.id == _selectedId) return cat;
    }
    return rails.first;
  }

  @override
  Widget build(BuildContext context) {
    final VideoHomeCategory? cat = _selected;
    final Stopwatch shelfSw = Stopwatch()..start();
    final List<VideoHomeShelfItem> items = cat == null
        ? const <VideoHomeShelfItem>[]
        : videoHomeShelfItemsFor(
            category: cat,
            feed: widget.feed,
            courses: widget.courses,
            limit: 24,
            allowCuratedFallback: true,
          );
    if (FrameJankMeter.enabled) {
      FrameJankMeter.span('lib.shelf', shelfSw.elapsedMicroseconds);
    }
    final bool isCourseRail = cat?.kind == VideoColumnKind.course;
    final List<VideoHomeShelfItem> left = <VideoHomeShelfItem>[];
    final List<VideoHomeShelfItem> right = <VideoHomeShelfItem>[];
    for (int i = 0; i < items.length; i++) {
      (i.isEven ? left : right).add(items[i]);
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
      cacheExtent: 720,
      children: <Widget>[
        ShellTopChrome(
          searchHint: '搜索视频',
          filesLabeled: true,
          onSearchTap: widget.onSearch,
          onFilesTap: widget.onOpenFiles,
        ),
        Text(
          '视频',
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w900,
            color: AppDesignTokens.textPrimary,
            height: 1.05,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          '点一个频道往下刷 · 合集收成一张',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            height: 1.3,
            color: AppDesignTokens.textSecondary,
          ),
        ),
        const SizedBox(height: 12),
        _VideoToolsRow(
          onDrama: () => widget.onOpenChannel?.call('drama'),
          onDubbing: () => widget.onOpenChannel?.call('dubbing'),
          onEarGrind: () => widget.onOpenChannel?.call('ear'),
          onFiles: widget.onOpenFiles,
        ),
        if (widget.feed.isEmpty) ...<Widget>[
          const SizedBox(height: 18),
          _EmptyFeedCard(onOpenPrefs: widget.onOpenPrefs),
        ],
        if (widget.rails.isNotEmpty) ...<Widget>[
          const SizedBox(height: 14),
          SizedBox(
            height: 36,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: widget.rails.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (BuildContext context, int index) {
                final VideoHomeCategory rail = widget.rails[index];
                final bool selected = rail.id == cat?.id;
                return _ChannelChip(
                  label: rail.title,
                  selected: selected,
                  onTap: () => setState(() => _selectedId = rail.id),
                );
              },
            ),
          ),
        ],
        if (cat != null) ...<Widget>[
          if (cat.id == widget.firstInterestId) ...<Widget>[
            const SizedBox(height: 12),
            Text(
              '你的兴趣频道 · 已按所选排序',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppDesignTokens.textSecondary,
              ),
            ),
          ],
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () => widget.onMore(cat),
              style: TextButton.styleFrom(
                foregroundColor: AppDesignTokens.textSecondary,
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                minimumSize: const Size(0, 32),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                isCourseRail ? '全部课程' : '更多',
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
              ),
            ),
          ),
          if (isCourseRail) ...<Widget>[
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: _MiniChip(
                label: widget.isExamSeason
                    ? '考季 · 考试专项（四六级 / 雅思 / 托福）'
                    : '考试专项 · 四六级 / 雅思 / 托福',
                emphasized: widget.isExamSeason,
                onTap: () {
                  final VideoHomeCategory? exam = videoCategoryById('exam');
                  if (exam != null) widget.onMore(exam);
                },
              ),
            ),
          ],
          const SizedBox(height: 10),
          if (items.isEmpty)
            Text(
              '这一栏暂时没有内容，点「更多」打开完整列表。',
              style: TextStyle(
                color: AppDesignTokens.textSecondary,
                fontWeight: FontWeight.w600,
                fontSize: 12,
              ),
            )
          else
            PerfLayoutProbe(
              name: 'lib.waterfall',
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(child: _WaterfallColumn(
                    items: left,
                    tallFirst: true,
                    onOpenCourse: widget.onOpenCourse,
                  )),
                  const SizedBox(width: 10),
                  Expanded(child: _WaterfallColumn(
                    items: right,
                    tallFirst: false,
                    onOpenCourse: widget.onOpenCourse,
                  )),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

class _ChannelChip extends StatelessWidget {
  const _ChannelChip({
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
          ? AppDesignTokens.selectedSurface
          : AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected
                  ? AppDesignTokens.brandGreen
                  : AppDesignTokens.borderGray,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: AppDesignTokens.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}

class _WaterfallColumn extends StatelessWidget {
  const _WaterfallColumn({
    required this.items,
    required this.tallFirst,
    required this.onOpenCourse,
  });

  final List<VideoHomeShelfItem> items;
  final bool tallFirst;
  final ValueChanged<LibraryCourseData> onOpenCourse;

  @override
  Widget build(BuildContext context) {
    final Stopwatch sw = Stopwatch()..start();
    final Widget built = Column(
      children: <Widget>[
        for (int i = 0; i < items.length; i++) ...<Widget>[
          _WaterfallCard(
            item: items[i],
            tall: tallFirst ? i.isEven : i.isOdd,
            onOpenCourse: onOpenCourse,
          ),
          if (i != items.length - 1) const SizedBox(height: 10),
        ],
      ],
    );
    if (FrameJankMeter.enabled) {
      FrameJankMeter.span('lib.waterfall.build', sw.elapsedMicroseconds);
    }
    return built;
  }
}

class _WaterfallCard extends ConsumerWidget {
  const _WaterfallCard({
    required this.item,
    required this.tall,
    required this.onOpenCourse,
  });

  final VideoHomeShelfItem item;
  final bool tall;
  final ValueChanged<LibraryCourseData> onOpenCourse;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Stopwatch cardSw = Stopwatch()..start();
    final AcquireDailyFeedItemDto? feed = item.feed;
    final LibraryCourseData? course = item.course;
    final String title = item.title;
    final bool collection = item.isCollection;
    final String meta = course != null
        ? (collection ? '合集 · ${_courseProgressLabel(course)}' : '视频')
        : <String>[
            if (collection) '合集',
            if ((feed?.author ?? '').isNotEmpty) feed!.author,
          ].join(' · ');

    if (FrameJankMeter.enabled) {
      // 卡片自身的 build（含封面 provider 解析）单独计时，瀑布整体 span 看不到它。
      FrameJankMeter.spanAccum('lib.card', cardSw.elapsedMicroseconds);
    }
    return Material(
      color: AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          if (feed != null) {
            unawaited(openEnglishBrowsePreview(context, ref, item: feed));
            return;
          }
          if (course != null) onOpenCourse(course);
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            AspectRatio(
              aspectRatio: tall ? 0.78 : 1.05,
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  if (feed != null)
                    _FeedPosterCover(url: _effectiveFeedCover(feed))
                  else
                    EnsuringCoursePoster(
                      course: course!,
                      borderRadius: BorderRadius.zero,
                      fit: BoxFit.cover,
                    ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: <Color>[
                          Color(0x00000000),
                          Color(0x99000000),
                        ],
                      ),
                    ),
                  ),
                  if (collection)
                    const Positioned(
                      left: 8,
                      top: 8,
                      child: _LangChip(label: '合集', bilingual: false),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppDesignTokens.textPrimary,
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                      height: 1.25,
                    ),
                  ),
                  if (meta.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 4),
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppDesignTokens.textSecondary,
                        fontWeight: FontWeight.w600,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 工具行：只留工具与片单，不再做片源 Tab。
class _VideoToolsRow extends StatelessWidget {
  const _VideoToolsRow({
    required this.onDrama,
    required this.onDubbing,
    required this.onEarGrind,
    this.onFiles,
  });

  final VoidCallback onDrama;
  final VoidCallback onDubbing;
  final VoidCallback onEarGrind;
  final VoidCallback? onFiles;

  @override
  Widget build(BuildContext context) {
    final List<(IconData, String, VoidCallback)> items =
        <(IconData, String, VoidCallback)>[
          (Icons.local_movies_outlined, '美剧片单', onDrama),
          (Icons.record_voice_over_outlined, '配音', onDubbing),
          (Icons.headphones_outlined, '磨耳朵', onEarGrind),
          if (onFiles != null)
            (Icons.folder_outlined, '本地视频', onFiles!),
        ];
    return SizedBox(
      height: 64,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (BuildContext context, int index) {
          final (IconData icon, String label, VoidCallback onTap) =
              items[index];
          return Material(
            color: AppDesignTokens.appWhite,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: onTap,
              child: Container(
                width: 104,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppDesignTokens.borderGray),
                ),
                child: Row(
                  children: <Widget>[
                    Icon(icon, size: 18, color: AppDesignTokens.textSecondary),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: AppDesignTokens.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Exam season months: CET (6/12), 广东听说 (3), 考研 (12), 期中期末 (1/4/11).
/// Only used to emphasize the exam entry; content filtering is unchanged.
bool _isExamSeason(DateTime now) {
  const Set<int> months = <int>{1, 3, 4, 6, 11, 12};
  return months.contains(now.month);
}

class _MiniChip extends StatelessWidget {
  const _MiniChip({
    required this.label,
    required this.onTap,
    this.emphasized = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: emphasized
          ? AppDesignTokens.selectedSurface
          : AppDesignTokens.softGray,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: emphasized ? FontWeight.w800 : FontWeight.w700,
              color: emphasized
                  ? AppDesignTokens.brandGreenDark
                  : AppDesignTokens.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

String _courseProgressLabel(LibraryCourseData course) {
  final int total = course.episodes.length;
  int done = 0;
  int current = 0;
  for (int i = 0; i < total; i++) {
    final LibraryEpisodeItem ep = course.episodes[i];
    if (ep.completed) {
      done += 1;
    } else if (current == 0 && ep.progressPercent > 0) {
      current = i + 1;
    }
  }
  if (done >= total) return '已学完 $total 集';
  if (current > 0) return '第 $current/$total 集';
  if (done > 0) return '$done/$total 集';
  return '共 $total 集';
}

class _FeedPosterCover extends StatelessWidget {
  const _FeedPosterCover({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    if (!isDisplayableCover(url)) {
      return ColoredBox(
        color: AppDesignTokens.softGray,
        child: Icon(
          Icons.movie_outlined,
          color: AppDesignTokens.textSecondary,
          size: 36,
        ),
      );
    }
    return CoverImage(
      path: url,
      fit: BoxFit.cover,
      // Poster tile is ~110–140 logical px tall; decode near that size.
      cacheExtent: 160,
      errorBuilder: (_, __, ___) => ColoredBox(
        color: AppDesignTokens.softGray,
        child: Icon(
          Icons.movie_outlined,
          color: AppDesignTokens.textSecondary,
          size: 36,
        ),
      ),
    );
  }
}

class _LangChip extends StatelessWidget {
  const _LangChip({required this.label, required this.bilingual});

  final String label;
  final bool bilingual;

  @override
  Widget build(BuildContext context) {
    final Color bg = bilingual
        ? AppDesignTokens.brandGreenDark
        : Colors.black.withValues(alpha: 0.55);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w800,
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
