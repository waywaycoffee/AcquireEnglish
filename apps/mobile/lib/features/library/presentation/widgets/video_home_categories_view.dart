import 'dart:async';
import 'dart:developer' as dev;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../community/data/english_browse_actions.dart';
import '../../../shared/presentation/media/cover_disk_cache.dart';
import '../../../sync/data/video_catalog_index.dart';
import '../../data/authorized_cover_paths.dart';
import '../../../import_course/data/bilibili_cover_refresh.dart';
import '../../../import_course/data/bilibili_open_or_import.dart';
import '../../../import_course/presentation/bilibili_collection_reservation.dart';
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
import 'video_source_badge.dart';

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
  if (deduped.length <= limit) return deduped;
  return deduped.take(limit).toList(growable: false);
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

String _courseWatchUrl(LibraryCourseData course) {
  for (final LibraryEpisodeItem ep in course.episodes) {
    final String url = (ep.sourceUrl ?? '').trim();
    if (url.isNotEmpty) {
      return url;
    }
  }
  return '';
}

/// Video module home — taxonomy rails; feed + 片库 share the same matchers.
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

    // Header (chrome + title + tools [+ empty]) then one row per rail.
    // Eager ListView(children: …) used to mount every horizontal poster at
    // once and stampede frame-cover through a single API worker.
    const int headerCount = 1;
    final int itemCount = headerCount + rails.length;

    return SafeArea(
      bottom: false,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
        cacheExtent: 720,
        itemCount: itemCount,
        itemBuilder: (BuildContext context, int index) {
          if (index == 0) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                ShellTopChrome(
                  searchHint: '搜索视频',
                  filesLabeled: true,
                  onSearchTap: onSearch,
                  onFilesTap: onOpenFiles,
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
                  '今日更新 · 课程 · 追更 · 兴趣 · 推荐',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    height: 1.3,
                    color: AppDesignTokens.textSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                _VideoToolsRow(
                  onDrama: () => onOpenChannel?.call('drama'),
                  onDubbing: () => onOpenChannel?.call('dubbing'),
                  onEarGrind: () => onOpenChannel?.call('ear'),
                  onFiles: onOpenFiles,
                ),
                if (feed.isEmpty) ...<Widget>[
                  const SizedBox(height: 18),
                  _EmptyFeedCard(
                    onOpenPrefs: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const LearningPreferencesScreen(),
                        ),
                      );
                    },
                  ),
                ],
              ],
            );
          }

          final VideoHomeCategory cat = rails[index - headerCount];
          final List<VideoHomeShelfItem> items = videoHomeShelfItemsFor(
            category: cat,
            feed: feed,
            courses: courses,
            limit: 10,
            allowCuratedFallback: true,
          );
          // Keep interest rails visible even when the feed is thin —
          // users expect their chosen topics on the home.
          if (items.isEmpty &&
              cat.kind != VideoColumnKind.curated &&
              cat.kind != VideoColumnKind.interest) {
            return const SizedBox.shrink();
          }
          final bool isCourseRail = cat.kind == VideoColumnKind.course;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (cat.id == firstInterestId)
                Padding(
                  padding: const EdgeInsets.only(top: 24, bottom: 2),
                  child: Row(
                    children: <Widget>[
                      Text(
                        '你的兴趣频道',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: AppDesignTokens.textPrimary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '已按所选排序 · 可随时调整',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppDesignTokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 22),
              _SectionHeader(
                title: cat.title,
                subtitle: cat.subtitle,
                actionLabel: isCourseRail ? '全部课程' : '更多',
                onAction: () => onMore(cat),
              ),
              if (isCourseRail) ...<Widget>[
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerLeft,
                  child: _MiniChip(
                    label: isExamSeason
                        ? '考季 · 考试专项（四六级 / 雅思 / 托福）'
                        : '考试专项 · 四六级 / 雅思 / 托福',
                    emphasized: isExamSeason,
                    onTap: () {
                      final VideoHomeCategory? exam = videoCategoryById('exam');
                      if (exam != null) onMore(exam);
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
                SizedBox(
                  height: 148,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    cacheExtent: 480,
                    addAutomaticKeepAlives: false,
                    itemCount: items.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 12),
                    itemBuilder: (BuildContext context, int posterIndex) {
                      final VideoHomeShelfItem item = items[posterIndex];
                      if (item.feed != null) {
                        return _PosterCard.feed(item.feed!);
                      }
                      return _PosterCard.course(
                        item.course!,
                        onOpen: () => onOpenCourse(item.course!),
                      );
                    },
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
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
      crossAxisAlignment: CrossAxisAlignment.center,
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
                  fontSize: 18,
                ),
              ),
              if (subtitle.trim().isNotEmpty) ...<Widget>[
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
            ],
          ),
        ),
        if (actionLabel != null)
          TextButton(
            onPressed: onAction,
            style: TextButton.styleFrom(
              foregroundColor: AppDesignTokens.textSecondary,
              visualDensity: VisualDensity.compact,
            ),
            child: Text(
              actionLabel!,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
            ),
          ),
      ],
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

class _PosterCard extends ConsumerWidget {
  const _PosterCard.feed(this.feed)
      : course = null,
        onOpen = null;

  const _PosterCard.course(this.course, {required this.onOpen}) : feed = null;

  final AcquireDailyFeedItemDto? feed;
  final LibraryCourseData? course;
  final VoidCallback? onOpen;

  static const double width = 210;
  static const double height = 148;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AcquireDailyFeedItemDto? f = feed;
    final LibraryCourseData? c = course;
    final String title = f?.title ?? libraryCourseDisplayTitle(c!);
    final String badge = f != null
        ? videoFeedSubtitleBadge(f)
        : (videoCourseSubtitleBadge(c!) ?? '仅英');
    final bool bilingual = badge == '双语';

    return SizedBox(
      width: width,
      height: height,
      child: Material(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            if (f != null) {
              unawaited(openEnglishBrowsePreview(context, ref, item: f));
              return;
            }
            onOpen?.call();
          },
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              if (f != null)
                _FeedPosterCover(url: _effectiveFeedCover(f))
              else
                EnsuringCoursePoster(
                  course: c!,
                  borderRadius: BorderRadius.zero,
                  fit: BoxFit.cover,
                ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: <Color>[
                      Color(0x22000000),
                      Color(0x00000000),
                      Color(0xCC000000),
                    ],
                    stops: <double>[0, 0.45, 1],
                  ),
                ),
              ),
              Positioned(
                left: 10,
                top: 10,
                child: Row(
                  children: <Widget>[
                    _LangChip(label: badge, bilingual: bilingual),
                    const SizedBox(width: 6),
                    if (f != null)
                      VideoSourceBadge.raw(source: f.source, onDark: true)
                    else
                      VideoSourceBadge(course: c!, onDark: true),
                  ],
                ),
              ),
              if (c != null && c.episodes.isNotEmpty)
                Positioned(
                  right: 10,
                  top: 10,
                  child: _LangChip(
                    label: _courseProgressLabel(c),
                    bilingual: false,
                  ),
                ),
              Positioned(
                left: 12,
                right: 12,
                bottom: 12,
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                    height: 1.25,
                    shadows: <Shadow>[
                      Shadow(blurRadius: 8, color: Color(0x88000000)),
                    ],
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

class _FeedVideoListRow extends ConsumerWidget {
  const _FeedVideoListRow({required this.item});

  final AcquireDailyFeedItemDto item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String duration = _formatDurationSec(item.durationSec);
    final bool verified = item.tags.contains('抽样英语原声');
    final String voiceStatus = verified ? '英语原声' : '原声待确认';
    final List<String> metaBits = <String>[
      if (item.author.isNotEmpty) item.author,
      if (duration.isNotEmpty) duration,
      ...item.tags.where(
        (String t) =>
            t != '抽样英语原声' &&
            t != '原声待确认' &&
            t != '英语原声' &&
            t != 'followed',
      ),
    ];
    final String meta = metaBits.join(' · ');
    final String cover = _normalizeFeedCoverUrl(item.coverUrl);

    return Material(
      color: AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => unawaited(
          openEnglishBrowsePreview(context, ref, item: item),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 6, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 64,
                  height: 64,
                  child: isDisplayableCover(cover)
                      ? CoverImage(
                          path: cover,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => ColoredBox(
                            color: AppDesignTokens.borderGray
                                .withValues(alpha: 0.45),
                            child: Icon(
                              Icons.movie_outlined,
                              color: AppDesignTokens.textSecondary,
                            ),
                          ),
                        )
                      : ColoredBox(
                          color: AppDesignTokens.borderGray
                              .withValues(alpha: 0.45),
                          child: Icon(
                            Icons.movie_outlined,
                            color: AppDesignTokens.textSecondary,
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppDesignTokens.textPrimary,
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: <Widget>[
                        VideoSourceBadge.raw(source: item.source),
                        if (meta.isNotEmpty) ...<Widget>[
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              meta,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: AppDesignTokens.textSecondary,
                                fontWeight: FontWeight.w600,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '$voiceStatus · 点此试看本集',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: verified
                            ? AppDesignTokens.brandGreen
                            : AppDesignTokens.textSecondary,
                        fontWeight: FontWeight.w600,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  BilibiliCollectionReservation(
                    key: ValueKey<String>('video-home-reserve-${item.watchUrl}'),
                    source: item.watchUrl,
                  ),
                  IconButton(
                    tooltip: '下载合集全部视频',
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 36,
                      minHeight: 36,
                    ),
                    icon: Icon(
                      Icons.download_rounded,
                      color: AppDesignTokens.textPrimary,
                    ),
                    onPressed: () {
                      unawaited(
                        downloadBilibiliCollectionForWatchUrl(
                          context,
                          ref,
                          watchUrl: item.watchUrl,
                        ),
                      );
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CourseVideoListRow extends ConsumerWidget {
  const _CourseVideoListRow({
    required this.course,
    required this.onOpen,
  });

  final LibraryCourseData course;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String watchUrl = _courseWatchUrl(course);
    final String? badge = videoCourseSubtitleBadge(course);
    final String meta = <String>[
      if (course.sourceLabel.trim().isNotEmpty) course.sourceLabel,
      if (course.level.trim().isNotEmpty) course.level,
      if (course.episodes.isNotEmpty) '${course.episodes.length} 集',
      if (badge != null) badge,
    ].join(' · ');

    return Material(
      color: AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 6, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 64,
                  height: 64,
                  child: EnsuringCoursePoster(
                    course: course,
                    borderRadius: BorderRadius.circular(10),
                    fit: BoxFit.cover,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      libraryCourseDisplayTitle(course),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppDesignTokens.textPrimary,
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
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
                          fontSize: 12,
                        ),
                      ),
                    ],
                    const SizedBox(height: 4),
                    Text(
                      '点此进入学习',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppDesignTokens.textSecondary,
                        fontWeight: FontWeight.w600,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              if (watchUrl.isNotEmpty)
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    BilibiliCollectionReservation(
                      key: ValueKey<String>('video-home-course-$watchUrl'),
                      source: watchUrl,
                    ),
                    IconButton(
                      tooltip: '下载合集全部视频',
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 36,
                        minHeight: 36,
                      ),
                      icon: Icon(
                        Icons.download_rounded,
                        color: AppDesignTokens.textPrimary,
                      ),
                      onPressed: () {
                        unawaited(
                          downloadBilibiliCollectionForWatchUrl(
                            context,
                            ref,
                            watchUrl: watchUrl,
                          ),
                        );
                      },
                    ),
                  ],
                )
              else
                Icon(
                  Icons.chevron_right_rounded,
                  color: AppDesignTokens.textSecondary,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
