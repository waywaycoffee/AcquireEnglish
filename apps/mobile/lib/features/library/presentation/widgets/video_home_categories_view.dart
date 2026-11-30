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
    match: (_) => false,
  ),
  VideoHomeCategory(
    id: 'ted',
    title: 'TED / 演讲',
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

/// Frame 01 video home — chrome, VIP strip, 2-up category rails.
class VideoHomeCategoriesView extends StatelessWidget {
  const VideoHomeCategoriesView({
    required this.courses,
    required this.onOpenCourse,
    required this.onMore,
    required this.onOpenShelves,
    this.onSearch,
    this.onOpenFiles,
    this.onOpenVip,
    this.onOpenChannel,
    this.dailyFeedBvids = const <String>{},
    super.key,
  });

  final List<LibraryCourseData> courses;
  final Set<String> dailyFeedBvids;
  final ValueChanged<LibraryCourseData> onOpenCourse;
  final ValueChanged<VideoHomeCategory> onMore;
  final VoidCallback onOpenShelves;
  final VoidCallback? onSearch;

  /// 本地文件 → `/library/local-files`.
  final VoidCallback? onOpenFiles;
  final VoidCallback? onOpenVip;

  /// `bilibili` | `youtube`.
  final ValueChanged<String>? onOpenChannel;

  bool _courseInDailyPool(LibraryCourseData course) {
    if (dailyFeedBvids.isEmpty) return false;
    for (final LibraryEpisodeItem ep in course.episodes) {
      final String blob =
          '${ep.id} ${ep.sourceUrl} ${ep.title}'.toUpperCase();
      for (final String bvid in dailyFeedBvids) {
        final String key = bvid.trim().toUpperCase();
        if (key.isNotEmpty && blob.contains(key)) {
          return true;
        }
      }
    }
    return false;
  }

  List<LibraryCourseData> _slice(VideoHomeCategory cat) {
    if (cat.id == 'daily') {
      final List<LibraryCourseData> feedHit =
          courses.where(_courseInDailyPool).toList(growable: false);
      if (feedHit.isNotEmpty) {
        return feedHit.take(12).toList(growable: false);
      }
      return courses.take(8).toList(growable: false);
    }
    final List<LibraryCourseData> hit = courses.where(cat.match).toList();
    if (hit.isEmpty) {
      return courses.take(8).toList(growable: false);
    }
    return hit.take(12).toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    AppDesignTokens.brightness = Theme.of(context).brightness;
    final double screenW = MediaQuery.sizeOf(context).width;
    // 2-up on phones; wider layouts keep ~3-4 cards in view.
    final double cardW = screenW < 600
        ? (screenW - 16 * 2 - 12) / 2
        : 240.0;
    final double cardH = cardW * 9 / 16;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
      children: <Widget>[
        _HomeChrome(onSearch: onSearch, onOpenFiles: onOpenFiles),
        const SizedBox(height: 8),
        _ChannelStrip(
          onFeatured: onOpenShelves,
          onBilibili: () => onOpenChannel?.call('bilibili'),
          onYoutube: () => onOpenChannel?.call('youtube'),
        ),
        const SizedBox(height: 12),
        _VipStrip(onTap: onOpenVip),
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
            height: cardH,
            child: Builder(
              builder: (BuildContext context) {
                final List<LibraryCourseData> items = _slice(cat);
                return ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 12),
                  itemBuilder: (BuildContext context, int i) => _VideoHomeCard(
                    width: cardW,
                    course: items[i],
                    onTap: () => onOpenCourse(items[i]),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 14),
        ],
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
      children: <Widget>[
        Expanded(
          child: Material(
            color: AppDesignTokens.appWhite,
            borderRadius: BorderRadius.circular(22),
            child: InkWell(
              key: const ValueKey<String>('video-home-search'),
              borderRadius: BorderRadius.circular(22),
              onTap: onSearch,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                child: Row(
                  children: <Widget>[
                    Icon(
                      Icons.search_rounded,
                      size: 20,
                      color: AppDesignTokens.textSecondary,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '搜索视频',
                      style: TextStyle(
                        color: AppDesignTokens.textSecondary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Tooltip(
          message: '本地文件',
          child: InkWell(
            key: const ValueKey<String>('video-home-files'),
            onTap: onOpenFiles,
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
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

class _ChannelStrip extends StatelessWidget {
  const _ChannelStrip({
    required this.onFeatured,
    required this.onBilibili,
    required this.onYoutube,
  });

  final VoidCallback onFeatured;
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
        item('精选', onFeatured, active: true),
        dot(),
        item('B站', onBilibili),
        Text(
          ' / ',
          style: TextStyle(color: AppDesignTokens.textSecondary),
        ),
        item('YouTube', onYoutube),
        const Spacer(),
        InkWell(
          onTap: onFeatured,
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
                child: const Text(
                  'VIP',
                  style: TextStyle(
                    color: Colors.white,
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

class _VideoHomeCard extends StatelessWidget {
  const _VideoHomeCard({
    required this.width,
    required this.course,
    required this.onTap,
  });

  final double width;
  final LibraryCourseData course;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final String? badge = videoCourseSubtitleBadge(course);
    return SizedBox(
      width: width,
      child: Material(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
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
              // Scrim so the title stays readable on any thumbnail.
              const Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 64,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: <Color>[Color(0x00000000), Color(0xCC000000)],
                    ),
                  ),
                ),
              ),
              if (badge != null)
                Positioned(
                  left: 8,
                  top: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: badge == '双语'
                          ? AppDesignTokens.brandTeal
                          : const Color(0xFF6B7280),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      badge,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              Positioned(
                left: 8,
                right: 8,
                bottom: 8,
                child: Text(
                  course.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                    height: 1.2,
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
