import 'package:flutter/material.dart';

import '../../../shared/presentation/pad/app_design_tokens.dart';
import '../library_mock_data.dart';
import 'library_course_poster.dart';

/// Pencil video-home: fixed vertical category rows + bilingual badges.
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

const List<VideoHomeCategory> kVideoHomeCategories = <VideoHomeCategory>[
  VideoHomeCategory(
    id: 'daily',
    title: '每日精选',
    match: _matchDaily,
  ),
  VideoHomeCategory(
    id: 'oral',
    title: '口语实战',
    match: _matchOral,
  ),
  VideoHomeCategory(
    id: 'ted',
    title: 'TED / 演讲',
    match: _matchTed,
  ),
  VideoHomeCategory(
    id: 'news',
    title: '新闻听力',
    match: _matchNews,
  ),
  VideoHomeCategory(
    id: 'pron',
    title: '发音课',
    match: _matchPron,
  ),
  VideoHomeCategory(
    id: 'series',
    title: '课程连载',
    match: _matchSeries,
  ),
  VideoHomeCategory(
    id: 'clips',
    title: '影视片段',
    match: _matchClips,
  ),
];

String _hay(LibraryCourseData c) =>
    '${c.title} ${c.description} ${c.category} ${c.sourceLabel}'.toLowerCase();

bool _matchTed(LibraryCourseData c) {
  final String h = _hay(c);
  return h.contains('ted') || h.contains('演讲') || h.contains('talk');
}

bool _matchOral(LibraryCourseData c) {
  final String h = _hay(c);
  return h.contains('口语') ||
      h.contains('对话') ||
      h.contains('conversation') ||
      h.contains('dialogue') ||
      h.contains('vlog') ||
      h.contains('情景');
}

bool _matchNews(LibraryCourseData c) {
  final String h = _hay(c);
  return h.contains('新闻') ||
      h.contains('news') ||
      h.contains('voa') ||
      h.contains('bbc');
}

bool _matchPron(LibraryCourseData c) {
  final String h = _hay(c);
  return h.contains('发音') ||
      h.contains('pronounc') ||
      h.contains('音标') ||
      h.contains('phonics');
}

bool _matchSeries(LibraryCourseData c) => c.totalEpisodes >= 3;

bool _matchClips(LibraryCourseData c) {
  final String h = _hay(c);
  return h.contains('影视') ||
      h.contains('片段') ||
      h.contains('剧') ||
      h.contains('movie') ||
      h.contains('film') ||
      h.contains('clip');
}

bool _matchDaily(LibraryCourseData c) => true;

List<LibraryCourseData> coursesForVideoCategory({
  required VideoHomeCategory category,
  required List<LibraryCourseData> all,
  required Set<String> claimed,
  int limit = 4,
}) {
  final List<LibraryCourseData> hit = <LibraryCourseData>[];
  for (final LibraryCourseData course in all) {
    if (claimed.contains(course.id)) continue;
    if (!category.match(course)) continue;
    hit.add(course);
    if (hit.length >= limit) break;
  }
  if (hit.isEmpty && category.id == 'daily') {
    for (final LibraryCourseData course in all) {
      if (claimed.contains(course.id)) continue;
      hit.add(course);
      if (hit.length >= limit) break;
    }
  }
  return hit;
}

bool courseLooksBilingual(LibraryCourseData course) {
  if (course.episodes.isEmpty) {
    return course.spokenLanguage == 'auto' || course.spokenLanguage.isEmpty;
  }
  return course.episodes.any(
    (LibraryEpisodeItem e) => e.hasChineseSubtitles && e.hasEnglishSubtitles,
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
  if (course.episodes.isEmpty && courseLooksBilingual(course)) return '双语';
  return null;
}

/// Casual-browse destinations. Official catalog stays on this home.
enum VideoCasualBrowseChannel { bilibili, youtube, drama }

/// Approved Pencil video home: dual-column categories + 本地文件 chrome.
/// 随便逛 is additive; it does not replace the curated rows.
class VideoHomeCategoriesView extends StatelessWidget {
  const VideoHomeCategoriesView({
    required this.courses,
    required this.onOpenCourse,
    required this.onMore,
    this.onSearch,
    this.onOpenFiles,
    this.onBrowseChannel,
    super.key,
  });

  final List<LibraryCourseData> courses;
  final ValueChanged<LibraryCourseData> onOpenCourse;
  final ValueChanged<VideoHomeCategory> onMore;
  final VoidCallback? onSearch;
  final VoidCallback? onOpenFiles;
  final ValueChanged<VideoCasualBrowseChannel>? onBrowseChannel;

  @override
  Widget build(BuildContext context) {
    AppDesignTokens.brightness = Theme.of(context).brightness;
    final Set<String> claimed = <String>{};
    final List<(VideoHomeCategory, List<LibraryCourseData>)> rows =
        <(VideoHomeCategory, List<LibraryCourseData>)>[];
    for (final VideoHomeCategory cat in kVideoHomeCategories) {
      final List<LibraryCourseData> slice = coursesForVideoCategory(
        category: cat,
        all: courses,
        claimed: claimed,
      );
      if (cat.id != 'daily') {
        for (final LibraryCourseData c in slice) {
          claimed.add(c.id);
        }
      }
      if (slice.isNotEmpty) {
        rows.add((cat, slice));
      }
    }

    return CustomScrollView(
      slivers: <Widget>[
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                _HomeChrome(onSearch: onSearch, onOpenFiles: onOpenFiles),
                const SizedBox(height: 14),
                _CasualBrowseStrip(onBrowseChannel: onBrowseChannel),
                const SizedBox(height: 18),
              ],
            ),
          ),
        ),
        if (rows.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 96),
              child: Text(
                '还没有视频。点右上角「本地文件」导入，或从随便逛打开 B站 / YouTube / 美剧。',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppDesignTokens.textSecondary),
              ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
            sliver: SliverList.separated(
              itemCount: rows.length,
              separatorBuilder: (_, __) => const SizedBox(height: 22),
              itemBuilder: (BuildContext context, int index) {
                final (VideoHomeCategory cat, List<LibraryCourseData> slice) =
                    rows[index];
                return _CategoryBlock(
                  title: cat.title,
                  courses: slice,
                  onMore: () => onMore(cat),
                  onOpenCourse: onOpenCourse,
                );
              },
            ),
          ),
      ],
    );
  }
}

class _HomeChrome extends StatelessWidget {
  const _HomeChrome({this.onSearch, this.onOpenFiles});

  final VoidCallback? onSearch;
  final VoidCallback? onOpenFiles;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '视频',
                style: TextStyle(
                  color: AppDesignTokens.textPrimary,
                  fontSize: 30,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.4,
                  height: 1.1,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '精选',
                style: TextStyle(
                  color: AppDesignTokens.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        IconButton(
          key: const ValueKey<String>('video-home-search'),
          tooltip: '搜索视频',
          onPressed: onSearch,
          icon: Icon(
            Icons.search_rounded,
            color: AppDesignTokens.textPrimary,
          ),
        ),
        Tooltip(
          message: '本地文件',
          child: InkWell(
            key: const ValueKey<String>('video-home-files'),
            onTap: onOpenFiles,
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 4, 4),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    Icons.folder_outlined,
                    size: 22,
                    color: AppDesignTokens.textPrimary,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '本地文件',
                    style: TextStyle(
                      color: AppDesignTokens.textSecondary,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _CasualBrowseStrip extends StatelessWidget {
  const _CasualBrowseStrip({this.onBrowseChannel});

  final ValueChanged<VideoCasualBrowseChannel>? onBrowseChannel;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          '随便逛',
          style: TextStyle(
            color: AppDesignTokens.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '不影响精选片库，打开即可浏览',
          style: TextStyle(
            color: AppDesignTokens.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: <Widget>[
            Expanded(
              child: _BrowseTile(
                key: const ValueKey<String>('video-home-browse-bilibili'),
                label: 'B站',
                icon: Icons.smart_display_outlined,
                onTap: () =>
                    onBrowseChannel?.call(VideoCasualBrowseChannel.bilibili),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _BrowseTile(
                key: const ValueKey<String>('video-home-browse-youtube'),
                label: 'YouTube',
                icon: Icons.play_circle_outline_rounded,
                onTap: () =>
                    onBrowseChannel?.call(VideoCasualBrowseChannel.youtube),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _BrowseTile(
                key: const ValueKey<String>('video-home-browse-drama'),
                label: '美剧',
                icon: Icons.tv_outlined,
                onTap: () =>
                    onBrowseChannel?.call(VideoCasualBrowseChannel.drama),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _BrowseTile extends StatelessWidget {
  const _BrowseTile({
    required this.label,
    required this.icon,
    required this.onTap,
    super.key,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppDesignTokens.navAccentSoft,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Column(
            children: <Widget>[
              Icon(icon, color: AppDesignTokens.navAccent, size: 22),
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

class _CategoryBlock extends StatelessWidget {
  const _CategoryBlock({
    required this.title,
    required this.courses,
    required this.onMore,
    required this.onOpenCourse,
  });

  final String title;
  final List<LibraryCourseData> courses;
  final VoidCallback onMore;
  final ValueChanged<LibraryCourseData> onOpenCourse;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  color: AppDesignTokens.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            TextButton(
              onPressed: onMore,
              style: TextButton.styleFrom(
                foregroundColor: AppDesignTokens.textSecondary,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text(
                '更多',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            const double gap = 12;
            final double cardW = (constraints.maxWidth - gap) / 2;
            final double cardH = cardW * 9 / 16;
            final List<LibraryCourseData> shown = courses.take(4).toList();
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: <Widget>[
                for (final LibraryCourseData course in shown)
                  SizedBox(
                    width: cardW,
                    height: cardH,
                    child: _VideoHomeCard(
                      course: course,
                      onTap: () => onOpenCourse(course),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _VideoHomeCard extends StatelessWidget {
  const _VideoHomeCard({
    required this.course,
    required this.onTap,
  });

  final LibraryCourseData course;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final String? badge = videoCourseSubtitleBadge(course);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              LibraryCoursePoster(
                title: libraryCourseDisplayTitle(course),
                path: course.coverImage,
                borderRadius: BorderRadius.circular(14),
              ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.center,
                    end: Alignment.bottomCenter,
                    colors: <Color>[
                      Color(0x00000000),
                      Color(0xCC000000),
                    ],
                  ),
                ),
              ),
              if (badge != null)
                Positioned(
                  left: 8,
                  top: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: badge == '双语'
                          ? const Color(0xFF22C55E)
                          : const Color(0xFF6B7280),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      badge,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              Positioned(
                left: 10,
                right: 10,
                bottom: 10,
                child: Text(
                  libraryCourseDisplayTitle(course),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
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
