import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../community/data/english_browse_actions.dart';
import '../../../library/domain/episode_local_ready.dart';
import '../../../library/presentation/library_catalog_provider.dart';
import '../../../library/presentation/library_mock_data.dart';
import '../../../reading/domain/reading_doc.dart';
import '../../../reading/presentation/reading_book_cover.dart';
import '../../../settings/presentation/learning_preferences_screen.dart';
import '../../../shared/presentation/media/cover_image.dart';
import '../../../shared/presentation/pad/app_design_tokens.dart';
import '../../../sync/data/acquire_api_client.dart';
import '../../../sync/presentation/daily_feed_provider.dart';

/// Prefer feed items that already match catalog softsubs / bilingual titles.
List<AcquireDailyFeedItemDto> _prioritizeSubtitleReadyFeed({
  required List<AcquireDailyFeedItemDto> feed,
  required List<LibraryCourseData> courses,
  required int limit,
}) {
  int catalogBoost(AcquireDailyFeedItemDto item) {
    final String bv = item.bvid.trim().toUpperCase();
    final String watch = item.watchUrl.trim().toUpperCase();
    for (final LibraryCourseData course in courses) {
      for (final LibraryEpisodeItem episode in course.episodes) {
        if (episode.videoMissing) continue;
        final String blob =
            '${course.id} ${episode.id} ${episode.videoAsset ?? ''} ${episode.sourceUrl ?? ''}'
                .toUpperCase();
        final bool hit = (bv.isNotEmpty && blob.contains(bv)) ||
            (watch.isNotEmpty && blob.contains(watch));
        if (!hit) continue;
        return episodePlayReadinessScore(course, episode);
      }
    }
    return 0;
  }

  final List<AcquireDailyFeedItemDto> sorted =
      List<AcquireDailyFeedItemDto>.of(feed);
  sorted.sort((AcquireDailyFeedItemDto a, AcquireDailyFeedItemDto b) {
    final int aScore = catalogBoost(a) +
        feedPlayReadinessScore(
          title: a.title,
          description: a.description ?? '',
          tags: a.tags,
        );
    final int bScore = catalogBoost(b) +
        feedPlayReadinessScore(
          title: b.title,
          description: b.description ?? '',
          tags: b.tags,
        );
    final int byReady = bScore.compareTo(aScore);
    if (byReady != 0) return byReady;
    return a.title.compareTo(b.title);
  });
  return sorted.take(limit).toList(growable: false);
}

int _recommendSignature = 0;
List<AcquireDailyFeedItemDto> _recommendCache = const <AcquireDailyFeedItemDto>[];

/// 推荐列表的打分会遍历整份片库的每一集做子串匹配，成本随片库规模线性上涨，
/// 而播放进度每几秒就让片库列表换新一次。这里按"feed 结构 + 片库结构"签名
/// 做记忆化：签名不变就直接复用上次结果，进度 tick 不再重算。
List<AcquireDailyFeedItemDto> _memoPrioritizedFeed({
  required List<AcquireDailyFeedItemDto> feed,
  required List<LibraryCourseData> courses,
  required int limit,
}) {
  int hash = 19;
  hash = hash * 31 + limit;
  for (final AcquireDailyFeedItemDto item in feed) {
    hash = (hash * 31 +
            item.id.hashCode +
            item.title.length +
            (item.coverUrl ?? '').length) &
        0x3fffffff;
  }
  hash = (hash * 31 + catalogStructureSignature(courses)) & 0x3fffffff;
  if (hash == _recommendSignature) return _recommendCache;
  final List<AcquireDailyFeedItemDto> computed = _prioritizeSubtitleReadyFeed(
    feed: feed,
    courses: courses,
    limit: limit,
  );
  _recommendSignature = hash;
  _recommendCache = computed;
  return computed;
}

/// Home 「推荐」tab — videos / books / courses (approved mock).
class HomeRecommendTabBody extends ConsumerWidget {
  const HomeRecommendTabBody({
    super.key,
    required this.books,
    this.videoLimit = 8,
  });

  final List<ReadingDoc> books;
  final int videoLimit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Color ink = AppDesignTokens.textPrimary;
    final Color muted = AppDesignTokens.textSecondary;
    final Color accent = AppDesignTokens.navAccent;
    final Color card = AppDesignTokens.appWhite;
    final Color border = AppDesignTokens.borderGray;
    final List<LibraryCourseData> courses = ref.watch(libraryCatalogProvider);
    final List<AcquireDailyFeedItemDto> feed = _memoPrioritizedFeed(
      feed: ref.watch(dailyFeedProvider),
      courses: courses,
      limit: videoLimit,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _SectionHead(
          title: '推荐视频',
          ink: ink,
          muted: muted,
          onTap: () => context.go('/library'),
        ),
        const SizedBox(height: 10),
        if (feed.isEmpty)
          _EmptyRecommendCard(
            card: card,
            border: border,
            muted: muted,
            accent: accent,
            message: '设置兴趣后，这里会推荐适合你水平的英语视频。',
            actionLabel: '去设置兴趣',
            onAction: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const LearningPreferencesScreen(),
                ),
              );
            },
          )
        else
          SizedBox(
            height: 168,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: feed.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (BuildContext context, int i) {
                final AcquireDailyFeedItemDto item = feed[i];
                return _RecommendVideoCard(
                  item: item,
                  card: card,
                  border: border,
                  ink: ink,
                  muted: muted,
                  accent: accent,
                  onTap: () => unawaited(
                    openEnglishBrowsePreview(context, ref, item: item),
                  ),
                );
              },
            ),
          ),
        const SizedBox(height: 22),
        _SectionHead(
          title: '推荐书籍',
          ink: ink,
          muted: muted,
          onTap: () => context.push('/reading'),
        ),
        const SizedBox(height: 10),
        if (books.isEmpty)
          _EmptyRecommendCard(
            card: card,
            border: border,
            muted: muted,
            accent: accent,
            message: '暂时没有匹配读物，去书库挑一本吧。',
            actionLabel: '打开阅读书库',
            onAction: () => context.push('/reading'),
          )
        else
          SizedBox(
            height: 196,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: books.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (BuildContext context, int i) {
                final ReadingDoc doc = books[i];
                return _RecommendBookCard(
                  doc: doc,
                  index: i,
                  card: card,
                  border: border,
                  ink: ink,
                  muted: muted,
                  onTap: () => context.push(
                    '/reading/${Uri.encodeComponent(doc.id)}',
                  ),
                );
              },
            ),
          ),
        const SizedBox(height: 22),
        _SectionHead(
          title: '推荐课程',
          ink: ink,
          muted: muted,
          onTap: () => context.push('/courses/british-ipa'),
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (BuildContext context, BoxConstraints c) {
            final double gap = 10;
            final double tileW = (c.maxWidth - gap) / 2;
            const List<
                ({
                  String title,
                  String subtitle,
                  IconData icon,
                  String route,
                })> courses = <({
              String title,
              String subtitle,
              IconData icon,
              String route,
            })>[
              (
                title: '国际音标',
                subtitle: 'BBC跟读 + 基础练习',
                icon: Icons.menu_book_rounded,
                route: '/courses/british-ipa',
              ),
              (
                title: '美式音标',
                subtitle: '慢速跟读 · 20 音',
                icon: Icons.explore_outlined,
                route: '/courses/american-ipa',
              ),
              (
                title: '自然拼读',
                subtitle: 'Nessy跟读 + 基础练习',
                icon: Icons.person_outline_rounded,
                route: '/courses/phonics',
              ),
              (
                title: '应用语块',
                subtitle: '整句学，直接用',
                icon: Icons.public_rounded,
                route: '/learn/chunks',
              ),
            ];
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: <Widget>[
                for (final ({
                  String title,
                  String subtitle,
                  IconData icon,
                  String route,
                }) course in courses)
                  SizedBox(
                    width: tileW,
                    child: _RecommendCourseTile(
                      title: course.title,
                      subtitle: course.subtitle,
                      icon: course.icon,
                      card: card,
                      border: border,
                      ink: ink,
                      muted: muted,
                      accent: accent,
                      onTap: () => context.push(course.route),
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

class _SectionHead extends StatelessWidget {
  const _SectionHead({
    required this.title,
    required this.ink,
    required this.muted,
    required this.onTap,
  });

  final String title;
  final Color ink;
  final Color muted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Row(
        children: <Widget>[
          Text(
            title,
            style: TextStyle(
              color: ink,
              fontSize: 16,
              fontWeight: FontWeight.w800,
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: muted, size: 20),
        ],
      ),
    );
  }
}

class _EmptyRecommendCard extends StatelessWidget {
  const _EmptyRecommendCard({
    required this.card,
    required this.border,
    required this.muted,
    required this.accent,
    required this.message,
    required this.actionLabel,
    required this.onAction,
  });

  final Color card;
  final Color border;
  final Color muted;
  final Color accent;
  final String message;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            message,
            style: TextStyle(
              color: muted,
              fontSize: 13,
              fontWeight: FontWeight.w600,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: onAction,
            style: TextButton.styleFrom(
              foregroundColor: accent,
              padding: EdgeInsets.zero,
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(
              actionLabel,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }
}

class _RecommendVideoCard extends StatelessWidget {
  const _RecommendVideoCard({
    required this.item,
    required this.card,
    required this.border,
    required this.ink,
    required this.muted,
    required this.accent,
    required this.onTap,
  });

  final AcquireDailyFeedItemDto item;
  final Color card;
  final Color border;
  final Color ink;
  final Color muted;
  final Color accent;
  final VoidCallback onTap;

  String get _tag {
    if (item.tags.isNotEmpty) return item.tags.first;
    return '推荐';
  }

  String get _subtitle {
    if (item.author.trim().isNotEmpty) return item.author.trim();
    if (item.tags.length > 1) return item.tags[1];
    return '日常对话';
  }

  @override
  Widget build(BuildContext context) {
    final String cover = (item.coverUrl ?? '').trim();
    return SizedBox(
      width: 148,
      child: Material(
        color: card,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Expanded(
                  child: ClipRRect(
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(13),
                    ),
                    child: Stack(
                      fit: StackFit.expand,
                      children: <Widget>[
                        if (cover.isEmpty)
                          ColoredBox(
                            color: accent.withValues(alpha: 0.12),
                            child: Icon(
                              Icons.play_circle_outline_rounded,
                              color: accent.withValues(alpha: 0.7),
                              size: 36,
                            ),
                          )
                        else
                          CoverImage(
                            path: cover,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => ColoredBox(
                              color: accent.withValues(alpha: 0.12),
                              child: Icon(
                                Icons.play_circle_outline_rounded,
                                color: accent,
                              ),
                            ),
                          ),
                        Center(
                          child: Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.45),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.play_arrow_rounded,
                              color: Colors.white,
                              size: 22,
                            ),
                          ),
                        ),
                        Positioned(
                          left: 8,
                          top: 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.55),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              _tag,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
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
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: ink,
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: muted,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RecommendBookCard extends StatelessWidget {
  const _RecommendBookCard({
    required this.doc,
    required this.index,
    required this.card,
    required this.border,
    required this.ink,
    required this.muted,
    required this.onTap,
  });

  final ReadingDoc doc;
  final int index;
  final Color card;
  final Color border;
  final Color ink;
  final Color muted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 118,
      child: Material(
        color: card,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: ReadingBookCover(
                        title: doc.displayTitle,
                        coverUrl: doc.coverUrl,
                        standing: false,
                        paletteIndex: index,
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        doc.displayTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: ink,
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        doc.level.trim().isEmpty ? '推荐读物' : doc.level,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: muted,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RecommendCourseTile extends StatelessWidget {
  const _RecommendCourseTile({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.card,
    required this.border,
    required this.ink,
    required this.muted,
    required this.accent,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Color card;
  final Color border;
  final Color ink;
  final Color muted;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: card,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Ink(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: border),
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: accent, size: 22),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: ink,
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: muted,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
