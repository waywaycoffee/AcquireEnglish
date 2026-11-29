import 'package:flutter/material.dart';

import '../../../shared/presentation/pad/app_design_tokens.dart';
import '../library_mock_data.dart';

class VideoHomeCategory {
  const VideoHomeCategory({
    required this.id,
    required this.title,
    required this.match,
  });

  final String id;
  final String title;
  final bool Function(LibraryCourseData course) match;
}

final List<VideoHomeCategory> kVideoHomeCategories = <VideoHomeCategory>[
  VideoHomeCategory(
    id: 'daily',
    title: '每日精选',
    match: (_) => true,
  ),
  VideoHomeCategory(
    id: 'ted',
    title: 'TED',
    match: (LibraryCourseData c) {
      final String h = '${c.title} ${c.description} ${c.category}'.toLowerCase();
      return h.contains('ted');
    },
  ),
  VideoHomeCategory(
    id: 'oral',
    title: '口语实战',
    match: (LibraryCourseData c) {
      final String h = '${c.title} ${c.description} ${c.category}'.toLowerCase();
      return h.contains('oral') ||
          h.contains('dialogue') ||
          h.contains('conversation') ||
          h.contains('口语') ||
          h.contains('对话');
    },
  ),
  VideoHomeCategory(
    id: 'bilingual',
    title: '双语精选',
    match: (LibraryCourseData c) {
      final String h = '${c.title} ${c.description}'.toLowerCase();
      return h.contains('双语') || h.contains('bilingual');
    },
  ),
];

/// Frame 01 video home — horizontal category rails.
class VideoHomeCategoriesView extends StatelessWidget {
  const VideoHomeCategoriesView({
    required this.courses,
    required this.onOpenCourse,
    required this.onMore,
    required this.onOpenShelves,
    super.key,
  });

  final List<LibraryCourseData> courses;
  final ValueChanged<LibraryCourseData> onOpenCourse;
  final ValueChanged<VideoHomeCategory> onMore;
  final VoidCallback onOpenShelves;

  List<LibraryCourseData> _slice(VideoHomeCategory cat) {
    final List<LibraryCourseData> hit = courses.where(cat.match).toList();
    if (hit.isEmpty) {
      return courses.take(8).toList(growable: false);
    }
    return hit.take(12).toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    AppDesignTokens.brightness = Theme.of(context).brightness;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
      children: <Widget>[
        Material(
          color: AppDesignTokens.appWhite,
          borderRadius: BorderRadius.circular(16),
          child: ListTile(
            leading: Icon(Icons.grid_view_rounded, color: AppDesignTokens.navAccent),
            title: Text(
              '按频道书架浏览',
              style: TextStyle(
                color: AppDesignTokens.textPrimary,
                fontWeight: FontWeight.w800,
              ),
            ),
            subtitle: Text(
              'B站 · 油管 · 美剧 · 配音',
              style: TextStyle(color: AppDesignTokens.textSecondary),
            ),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: onOpenShelves,
          ),
        ),
        const SizedBox(height: 14),
        for (final VideoHomeCategory cat in kVideoHomeCategories) ...<Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  cat.title,
                  style: TextStyle(
                    color: AppDesignTokens.textPrimary,
                    fontWeight: FontWeight.w900,
                    fontSize: 17,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => onMore(cat),
                child: const Text('更多'),
              ),
            ],
          ),
          SizedBox(
            height: 168,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _slice(cat).length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (BuildContext context, int i) {
                final LibraryCourseData course = _slice(cat)[i];
                return _VideoHomeCard(
                  course: course,
                  onTap: () => onOpenCourse(course),
                );
              },
            ),
          ),
          const SizedBox(height: 12),
        ],
      ],
    );
  }
}

class _VideoHomeCard extends StatelessWidget {
  const _VideoHomeCard({required this.course, required this.onTap});

  final LibraryCourseData course;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 220,
      child: Material(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Expanded(
                child: ClipRRect(
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(14),
                  ),
                  child: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      ColoredBox(
                        color: AppDesignTokens.borderGray.withValues(alpha: 0.35),
                        child: course.coverImage.isEmpty
                            ? Icon(
                                Icons.movie_outlined,
                                color: AppDesignTokens.textSecondary,
                              )
                            : Image.network(
                                course.coverImage,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => Icon(
                                  Icons.movie_outlined,
                                  color: AppDesignTokens.textSecondary,
                                ),
                              ),
                      ),
                      Positioned(
                        left: 8,
                        top: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: AppDesignTokens.brandTeal,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Text(
                            '双语',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                child: Text(
                  course.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppDesignTokens.textPrimary,
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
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
