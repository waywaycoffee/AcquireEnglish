import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../community/data/english_browse_actions.dart';
import '../../../import_course/data/bilibili_cover_refresh.dart';
import '../../../import_course/data/bilibili_open_or_import.dart';
import '../../../shared/presentation/media/cover_image.dart';
import '../../../shared/presentation/pad/app_design_tokens.dart';
import '../../../sync/data/acquire_api_client.dart';
import '../../data/video_home_taxonomy.dart';
import '../library_mock_data.dart';
import 'ensuring_course_poster.dart';
import '../../../shared/presentation/pad/pad_top_bar.dart';
import 'video_home_categories_view.dart'
    show
        VideoHomeShelfItem,
        videoCourseSubtitleBadge,
        videoHomeShelfItemsFor;

/// Full filtered shelf for one [VideoHomeCategory] (home 「更多」).
class VideoCategoryShelfPage extends ConsumerWidget {
  const VideoCategoryShelfPage({
    required this.category,
    required this.courses,
    required this.feed,
    required this.onOpenCourse,
    super.key,
  });

  final VideoHomeCategory category;
  final List<LibraryCourseData> courses;
  final List<AcquireDailyFeedItemDto> feed;
  final ValueChanged<LibraryCourseData> onOpenCourse;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    AppDesignTokens.brightness = Theme.of(context).brightness;
    final List<VideoHomeShelfItem> items = videoHomeShelfItemsFor(
      category: category,
      feed: feed,
      courses: courses,
      limit: 80,
      allowCuratedFallback: true,
    );

    return Scaffold(
      backgroundColor: AppDesignTokens.softWhite,
      appBar: AppBar(
        leading: secondaryBackLeading(context),
        backgroundColor: AppDesignTokens.softWhite,
        foregroundColor: AppDesignTokens.textPrimary,
        elevation: 0,
        title: Text(
          category.title,
          style: TextStyle(
            color: AppDesignTokens.textPrimary,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      body: items.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  '这一栏暂时没有匹配的视频。\n换个关键词或先去设置兴趣试试。',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppDesignTokens.textSecondary,
                    fontWeight: FontWeight.w600,
                    height: 1.4,
                  ),
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              itemCount: items.length + 1,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (BuildContext context, int i) {
                if (i == 0) {
                  return Text(
                    category.subtitle,
                    style: TextStyle(
                      color: AppDesignTokens.textSecondary,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  );
                }
                final VideoHomeShelfItem item = items[i - 1];
                if (item.feed != null) {
                  return _FeedShelfRow(item: item.feed!);
                }
                final LibraryCourseData course = item.course!;
                return _CourseShelfRow(
                  course: course,
                  onOpen: () => onOpenCourse(course),
                );
              },
            ),
    );
  }
}

String _normalizeFeedCoverUrl(String? raw) {
  final String trimmed = (raw ?? '').trim();
  if (trimmed.startsWith('//')) return 'https:$trimmed';
  if (trimmed.startsWith('http://')) {
    return 'https://${trimmed.substring('http://'.length)}';
  }
  return trimmed;
}

String _formatDurationSec(double? sec) {
  if (sec == null || sec <= 0) return '';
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
    if (url.isNotEmpty) return url;
  }
  return '';
}

class _FeedShelfRow extends ConsumerWidget {
  const _FeedShelfRow({required this.item});

  final AcquireDailyFeedItemDto item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String duration = _formatDurationSec(item.durationSec);
    final String meta = <String>[
      if (item.author.isNotEmpty) item.author,
      if (duration.isNotEmpty) duration,
    ].join(' · ');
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
                  ],
                ),
              ),
              IconButton(
                tooltip: '下载合集全部视频',
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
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
        ),
      ),
    );
  }
}

class _CourseShelfRow extends ConsumerWidget {
  const _CourseShelfRow({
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
                  ],
                ),
              ),
              if (watchUrl.isNotEmpty)
                IconButton(
                  tooltip: '下载合集全部视频',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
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
