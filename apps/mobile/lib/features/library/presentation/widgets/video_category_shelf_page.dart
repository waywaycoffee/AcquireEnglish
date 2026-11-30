import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../community/data/english_browse_actions.dart';
import '../../../shared/presentation/pad/app_design_tokens.dart';
import '../../../sync/data/acquire_api_client.dart';
import '../library_mock_data.dart';
import 'ensuring_course_poster.dart';
import 'video_home_categories_view.dart';

/// Filtered shelf for one [VideoHomeCategory] — feed + courses share taxonomy.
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
    final Color ink = AppDesignTokens.textPrimary;
    final Color muted = AppDesignTokens.textSecondary;
    final Color accent = AppDesignTokens.navAccent;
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
        backgroundColor: AppDesignTokens.softWhite,
        foregroundColor: ink,
        elevation: 0,
        title: Text(
          category.title,
          style: TextStyle(color: ink, fontWeight: FontWeight.w800),
        ),
      ),
      body: items.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  '这一栏暂时没有匹配内容，稍后再来或换个分类。',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: muted, fontWeight: FontWeight.w600),
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              itemCount: items.length + 1,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (BuildContext context, int index) {
                if (index == 0) {
                  return Text(
                    category.subtitle,
                    style: TextStyle(
                      color: muted,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  );
                }
                final VideoHomeShelfItem item = items[index - 1];
                final AcquireDailyFeedItemDto? feedItem = item.feed;
                final LibraryCourseData? course = item.course;
                return Material(
                  color: AppDesignTokens.appWhite,
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () {
                      if (course != null) {
                        onOpenCourse(course);
                        return;
                      }
                      if (feedItem != null) {
                        openEnglishBrowsePreview(
                          context,
                          ref,
                          item: feedItem,
                        );
                      }
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: <Widget>[
                          ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: SizedBox(
                              width: 96,
                              height: 64,
                              child: course != null
                                  ? EnsuringCoursePoster(
                                      course: course,
                                      borderRadius: BorderRadius.circular(10),
                                    )
                                  : ColoredBox(
                                      color: AppDesignTokens.softGray,
                                      child: Icon(
                                        Icons.play_circle_outline,
                                        color: accent,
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
                                    color: ink,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 14,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  feedItem != null ? '推荐' : '片库',
                                  style: TextStyle(
                                    color: muted,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(Icons.chevron_right_rounded, color: muted),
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
