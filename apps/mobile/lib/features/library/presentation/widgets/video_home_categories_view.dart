import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../community/data/english_browse_actions.dart';
import '../../../import_course/data/bilibili_cover_refresh.dart';
import '../../../import_course/data/bilibili_open_or_import.dart';
import '../../../import_course/presentation/bilibili_collection_reservation.dart';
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

/// Small list-row thumb — visible placeholder when URL missing or load fails.
class _VideoRowThumbnail extends StatelessWidget {
  const _VideoRowThumbnail({required this.coverPath});

  final String coverPath;

  @override
  Widget build(BuildContext context) {
    final String path = _normalizeFeedCoverUrl(coverPath);
    if (!isDisplayableCover(path)) {
      return const _VideoRowThumbnailPlaceholder();
    }
    return CoverImage(
      path: path,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => const _VideoRowThumbnailPlaceholder(),
    );
  }
}

class _VideoRowThumbnailPlaceholder extends StatelessWidget {
  const _VideoRowThumbnailPlaceholder();

  @override
  Widget build(BuildContext context) {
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

/// Video module home — search chrome, brand header, vertical i+1 list rows.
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
    super.key,
  });

  final List<LibraryCourseData> courses;
  final ValueChanged<LibraryCourseData> onOpenCourse;
  final ValueChanged<VideoHomeCategory> onMore;
  final VoidCallback onOpenShelves;
  final VoidCallback? onSearch;

  /// 本地文件 → `/library/local-files`.
  final VoidCallback? onOpenFiles;
  final VoidCallback? onOpenVip;

  /// `bilibili` | `youtube`.
  final ValueChanged<String>? onOpenChannel;

  List<LibraryCourseData> _librarySlice() {
    if (courses.isEmpty) {
      return const <LibraryCourseData>[];
    }
    return courses.take(8).toList(growable: false);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    AppDesignTokens.brightness = Theme.of(context).brightness;
    final List<AcquireDailyFeedItemDto> feed = ref.watch(dailyFeedProvider);
    final List<LibraryCourseData> libraryItems = _librarySlice();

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
            '精选 · B站 / YouTube 与本地文件',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              height: 1.3,
              color: AppDesignTokens.textSecondary,
            ),
          ),
          const SizedBox(height: 12),
          _ChannelStrip(
            onOpenShelfHub: onOpenShelves,
            onBilibili: () => onOpenChannel?.call('bilibili'),
            onYoutube: () => onOpenChannel?.call('youtube'),
          ),
          const SizedBox(height: 12),
          _VipStrip(onTap: onOpenVip),
          const SizedBox(height: 16),
          _CategoryChipStrip(
            categories: kVideoHomeCategories,
            onTap: onMore,
          ),
          const SizedBox(height: 18),
          _SectionHeader(
            title: 'i+1 视频',
            subtitle: '按你的水平推荐 · 全英原声优先',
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
            for (final AcquireDailyFeedItemDto item in feed.take(12))
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _FeedVideoListRow(item: item),
              ),
          const SizedBox(height: 18),
          _SectionHeader(
            title: '兴趣专栏',
            subtitle: '每栏固定 $kVideoColumnCollectionSlots 个全英合集（筹备中）',
          ),
          const SizedBox(height: 10),
          for (final VideoHomeCategory cat
              in videoCategoriesOfKind(VideoColumnKind.interest))
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _ColumnPlaceholderCard(
                category: cat,
                matched: courses.where(cat.match).take(3).toList(),
                onOpenCourse: onOpenCourse,
                onMore: () => onMore(cat),
              ),
            ),
          const SizedBox(height: 8),
          _SectionHeader(
            title: '技能专栏',
            subtitle: '演讲 · 口语 · 听力 · 发音 · 考试',
          ),
          const SizedBox(height: 10),
          for (final VideoHomeCategory cat
              in videoCategoriesOfKind(VideoColumnKind.skill))
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _ColumnPlaceholderCard(
                category: cat,
                matched: courses.where(cat.match).take(3).toList(),
                onOpenCourse: onOpenCourse,
                onMore: () => onMore(cat),
              ),
            ),
          const SizedBox(height: 8),
          _SectionHeader(
            title: '年级专栏',
            subtitle: '小学到职场成人 · 难度分轨',
          ),
          const SizedBox(height: 10),
          for (final VideoHomeCategory cat
              in videoCategoriesOfKind(VideoColumnKind.grade))
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _ColumnPlaceholderCard(
                category: cat,
                matched: courses.where(cat.match).take(3).toList(),
                onOpenCourse: onOpenCourse,
                onMore: () => onMore(cat),
              ),
            ),
          if (libraryItems.isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            _SectionHeader(
              title: '片库',
              subtitle: '已导入课程',
              actionLabel: '书架',
              onAction: onOpenShelves,
            ),
            const SizedBox(height: 10),
            for (final LibraryCourseData course in libraryItems)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _CourseVideoListRow(
                  course: course,
                  onOpen: () => onOpenCourse(course),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _CategoryChipStrip extends StatelessWidget {
  const _CategoryChipStrip({
    required this.categories,
    required this.onTap,
  });

  final List<VideoHomeCategory> categories;
  final ValueChanged<VideoHomeCategory> onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: categories.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (BuildContext context, int i) {
          final VideoHomeCategory cat = categories[i];
          return ActionChip(
            label: Text(
              cat.title,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 13,
                color: AppDesignTokens.textPrimary,
              ),
            ),
            backgroundColor: AppDesignTokens.appWhite,
            side: BorderSide(color: AppDesignTokens.borderGray),
            onPressed: () => onTap(cat),
          );
        },
      ),
    );
  }
}

class _ColumnPlaceholderCard extends StatelessWidget {
  const _ColumnPlaceholderCard({
    required this.category,
    required this.matched,
    required this.onOpenCourse,
    required this.onMore,
  });

  final VideoHomeCategory category;
  final List<LibraryCourseData> matched;
  final ValueChanged<LibraryCourseData> onOpenCourse;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onMore,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          category.title,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            color: AppDesignTokens.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          category.subtitle,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppDesignTokens.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    '${category.collectionSlots} 合集',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: AppDesignTokens.brandGreen,
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: AppDesignTokens.textSecondary,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (matched.isEmpty)
                Text(
                  '全英合集筹备中 · 稍后自动填充并预存软字幕',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppDesignTokens.textSecondary,
                  ),
                )
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: <Widget>[
                    for (final LibraryCourseData c in matched)
                      ActionChip(
                        label: Text(
                          c.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onPressed: () => onOpenCourse(c),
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
            child: Text(actionLabel!),
          ),
      ],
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
                  child: _VideoRowThumbnail(coverPath: item.coverUrl ?? ''),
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
  });

  /// 频道书架 › — opens the legacy shelf hub (not the active 「精选」 tab).
  final VoidCallback onOpenShelfHub;
  final VoidCallback onBilibili;
  final VoidCallback onYoutube;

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

/// VIP 磨耳朵精选 strip → ear-grind hub.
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
