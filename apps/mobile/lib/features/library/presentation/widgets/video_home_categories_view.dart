import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../community/data/english_browse_actions.dart';
import '../../../import_course/data/bilibili_cover_refresh.dart';
import '../../../import_course/data/bilibili_open_or_import.dart';
import '../../../import_course/presentation/bilibili_collection_reservation.dart';
import '../../../onboarding/presentation/onboarding_provider.dart';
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
  final bool exclusive =
      category.kind == VideoColumnKind.interest ||
      category.kind == VideoColumnKind.skill;

  final List<AcquireDailyFeedItemDto> feedHits = feed.where((
    AcquireDailyFeedItemDto item,
  ) {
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
    if (deduped.length >= limit) break;
  }
  return deduped;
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
    required this.onOpenShelves,
    this.onSearch,
    this.onOpenFiles,
    this.onOpenVip,
    this.onOpenChannel,
    this.onOpenFunDub,
    super.key,
  });

  final List<LibraryCourseData> courses;
  final ValueChanged<LibraryCourseData> onOpenCourse;
  final ValueChanged<VideoHomeCategory> onMore;
  final VoidCallback onOpenShelves;
  final VoidCallback? onSearch;
  final VoidCallback? onOpenFiles;
  final VoidCallback? onOpenVip;
  final ValueChanged<String>? onOpenChannel;

  /// 趣配音 · DubClip hub.
  final VoidCallback? onOpenFunDub;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    AppDesignTokens.brightness = Theme.of(context).brightness;
    final List<AcquireDailyFeedItemDto> feed = ref.watch(dailyFeedProvider);
    final profile = ref.watch(onboardingProvider);
    final List<VideoHomeCategory> rails = videoHomeFeaturedRails(
      interestIds: profile.interestIds,
    );

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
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
            '精选',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              height: 1.3,
              color: AppDesignTokens.textSecondary,
            ),
          ),
          const SizedBox(height: 18),
          _BrowseFreelySection(
            onBilibili: () => onOpenChannel?.call('bilibili'),
            onYoutube: () => onOpenChannel?.call('youtube'),
            onDrama: () => onOpenChannel?.call('drama'),
            onOpenShelves: onOpenShelves,
            onOpenFunDub: onOpenFunDub,
            onOpenVip: onOpenVip,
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
          for (final VideoHomeCategory cat in rails) ...<Widget>[
            Builder(
              builder: (BuildContext context) {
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
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    const SizedBox(height: 22),
                    _SectionHeader(
                      title: cat.title,
                      subtitle: cat.kind == VideoColumnKind.interest
                          ? cat.subtitle
                          : '',
                      actionLabel: '更多',
                      onAction: () => onMore(cat),
                    ),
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
                          itemCount: items.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(width: 12),
                          itemBuilder: (BuildContext context, int index) {
                            final VideoHomeShelfItem item = items[index];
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
          ],
        ],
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

/// 「随便逛」— B站 / YouTube / 美剧 entry tiles (does not replace 精选 rails).
class _BrowseFreelySection extends StatelessWidget {
  const _BrowseFreelySection({
    required this.onBilibili,
    required this.onYoutube,
    required this.onDrama,
    required this.onOpenShelves,
    this.onOpenFunDub,
    this.onOpenVip,
  });

  final VoidCallback onBilibili;
  final VoidCallback onYoutube;
  final VoidCallback onDrama;
  final VoidCallback onOpenShelves;
  final VoidCallback? onOpenFunDub;
  final VoidCallback? onOpenVip;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          '随便逛',
          style: TextStyle(
            color: AppDesignTokens.textPrimary,
            fontWeight: FontWeight.w900,
            fontSize: 18,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '不影响精选片库，打开即可浏览',
          style: TextStyle(
            color: AppDesignTokens.textSecondary,
            fontWeight: FontWeight.w600,
            fontSize: 12,
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: <Widget>[
            Expanded(
              child: _BrowseTile(
                label: 'B站',
                icon: Icons.play_circle_filled_rounded,
                onTap: onBilibili,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _BrowseTile(
                label: 'YouTube',
                icon: Icons.play_circle_outline_rounded,
                onTap: onYoutube,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _BrowseTile(
                label: '美剧',
                icon: Icons.tv_rounded,
                onTap: onDrama,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _FeatureEntryCard(
          title: '频道书架',
          subtitle: '按来源浏览片库 · B站 / YouTube / 美剧合集',
          icon: Icons.shelves,
          iconBg: AppDesignTokens.navAccentSoft,
          iconColor: AppDesignTokens.navAccent,
          onTap: onOpenShelves,
        ),
        if (onOpenFunDub != null) ...<Widget>[
          const SizedBox(height: 10),
          _FeatureEntryCard(
            title: '趣配音',
            subtitle: '1–3 分钟片段跟读 · 完成可分享朋友圈',
            icon: Icons.mic_none_rounded,
            iconBg: AppDesignTokens.skyLight,
            iconColor: AppDesignTokens.primaryBlueDark,
            onTap: onOpenFunDub!,
          ),
        ],
        if (onOpenVip != null) ...<Widget>[
          const SizedBox(height: 10),
          _FeatureEntryCard(
            title: 'VIP 磨耳朵',
            subtitle: '循环精听 · 后台播放 · 每日更新',
            icon: Icons.headphones_rounded,
            iconBg: AppDesignTokens.navAccent.withValues(alpha: 0.18),
            iconColor: AppDesignTokens.navAccent,
            badge: 'VIP',
            onTap: onOpenVip!,
          ),
        ],
      ],
    );
  }
}

class _FeatureEntryCard extends StatelessWidget {
  const _FeatureEntryCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.iconBg,
    required this.iconColor,
    required this.onTap,
    this.badge,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Color iconBg;
  final Color iconColor;
  final VoidCallback onTap;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: badge != null
                  ? AppDesignTokens.navAccent.withValues(alpha: 0.45)
                  : AppDesignTokens.borderGray,
            ),
          ),
          child: Row(
            children: <Widget>[
              DecoratedBox(
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: SizedBox(
                  width: 48,
                  height: 48,
                  child: Icon(icon, color: iconColor, size: 26),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        if (badge != null) ...<Widget>[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: AppDesignTokens.navAccent,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              badge!,
                              style: TextStyle(
                                color: AppDesignTokens.onAccent,
                                fontSize: 11,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Flexible(
                          child: Text(
                            title,
                            style: TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 16,
                              color: AppDesignTokens.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        height: 1.35,
                        color: AppDesignTokens.textSecondary,
                      ),
                    ),
                  ],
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

class _BrowseTile extends StatelessWidget {
  const _BrowseTile({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color fill = Color.alphaBlend(
      AppDesignTokens.navAccent.withValues(alpha: 0.22),
      AppDesignTokens.appWhite,
    );
    return Material(
      color: fill,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(
          height: 78,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(icon, size: 28, color: AppDesignTokens.navAccent),
              const SizedBox(height: 6),
              Text(
                label,
                style: TextStyle(
                  color: AppDesignTokens.textPrimary,
                  fontWeight: FontWeight.w800,
                  fontSize: 13,
                ),
              ),
            ],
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
                _FeedPosterCover(url: _normalizeFeedCoverUrl(f.coverUrl))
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
                child: _LangChip(label: badge, bilingual: bilingual),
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

class _ChannelStrip extends StatelessWidget {
  const _ChannelStrip({
    required this.onOpenShelfHub,
    required this.onBilibili,
    required this.onYoutube,
    this.onOpenFunDub,
  });

  /// 频道书架 › — opens the legacy shelf hub (not the active 「精选」 tab).
  final VoidCallback onOpenShelfHub;
  final VoidCallback onBilibili;
  final VoidCallback onYoutube;
  final VoidCallback? onOpenFunDub;

  @override
  Widget build(BuildContext context) {
    Widget item(String label, VoidCallback onTap, {bool active = false}) {
      return InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          child: Text(
            label,
            style: TextStyle(
              color: active
                  ? AppDesignTokens.textPrimary
                  : AppDesignTokens.textSecondary,
              fontWeight: active ? FontWeight.w900 : FontWeight.w700,
              fontSize: 14,
            ),
          ),
        ),
      );
    }

    Widget dot() => Text(
          '·',
          style: TextStyle(color: AppDesignTokens.textSecondary),
        );

    return Row(
      children: <Widget>[
        item('精选', () {}, active: true),
        dot(),
        item('B站', onBilibili),
        Text(
          ' / ',
          style: TextStyle(color: AppDesignTokens.textSecondary),
        ),
        item('YouTube', onYoutube),
        if (onOpenFunDub != null) ...<Widget>[
          dot(),
          item('趣配音', onOpenFunDub!),
        ],
        const Spacer(),
        InkWell(
          onTap: onOpenShelfHub,
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Text(
              '频道书架 ›',
              style: TextStyle(
                color: AppDesignTokens.navAccent,
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Home-row CTA for 趣配音 (watched-video clip hub).
class _FunDubEntryCard extends StatelessWidget {
  const _FunDubEntryCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppDesignTokens.borderGray),
          ),
          child: Row(
            children: <Widget>[
              DecoratedBox(
                decoration: BoxDecoration(
                  color: AppDesignTokens.skyLight,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const SizedBox(
                  width: 44,
                  height: 44,
                  child: Icon(
                    Icons.mic_none_rounded,
                    color: AppDesignTokens.primaryBlueDark,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '趣配音',
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 15,
                        color: AppDesignTokens.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '爱快英语 · 1–3 分钟片段跟读 · 完成可分享朋友圈',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppDesignTokens.textSecondary,
                      ),
                    ),
                  ],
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
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'VIP 磨耳朵精选',
                      style: TextStyle(
                        color: AppDesignTokens.textPrimary,
                        fontWeight: FontWeight.w900,
                        fontSize: 15,
                      ),
                    ),
                    Text(
                      '循环精听 · 后台播放 · 每日更新',
                      style: TextStyle(
                        color: AppDesignTokens.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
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
