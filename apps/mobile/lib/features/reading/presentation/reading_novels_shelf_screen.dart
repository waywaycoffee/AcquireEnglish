import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../membership/domain/content_access.dart';
import '../../membership/presentation/access_tier_badge.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';
import '../data/reading_catalog.dart';
import '../data/reading_cover_cache.dart';
import '../data/reading_home_taxonomy.dart';
import '../domain/reading_doc.dart';
import 'reading_book_cover.dart';
import 'reading_catalog_download.dart';
import 'reading_library_provider.dart';

/// 小说分类页 — B overview shell + genre chips + standing covers.
class ReadingNovelsShelfScreen extends ConsumerStatefulWidget {
  const ReadingNovelsShelfScreen({super.key});

  @override
  ConsumerState<ReadingNovelsShelfScreen> createState() =>
      _ReadingNovelsShelfScreenState();
}

class _ReadingNovelsShelfScreenState
    extends ConsumerState<ReadingNovelsShelfScreen> {
  static const List<({String id, String label})> _genres =
      <({String id, String label})>[
    (id: 'all', label: '全部'),
    (id: 'fantasy', label: '奇幻'),
    (id: 'adventure', label: '冒险'),
    (id: 'mystery', label: '悬疑'),
    (id: 'romance', label: '爱情'),
  ];

  String _genre = 'all';
  String? _busyId;

  bool get _showHarry => _genre == 'all' || _genre == 'fantasy';

  List<ReadingCatalogEntry> get _classics {
    if (_genre == 'all') {
      return <ReadingCatalogEntry>[
        for (final ({
              String path,
              String title,
              String titleZh,
              String author,
            })
            book
            in allFeaturedStandardEbooks())
          featuredEntryFromSpec(book),
      ];
    }
    return featuredEntriesForGenre(_genre);
  }

  Future<void> _openEntry(ReadingCatalogEntry entry) async {
    if (_busyId != null) return;
    final ReadingLibraryState library = ref.read(readingLibraryProvider);
    ReadingDoc? existing = library.docById(entry.id);
    if (existing == null) {
      for (final ReadingDoc d in library.all) {
        if (d.title == entry.title ||
            d.id.contains(entry.path.replaceAll('/', '-'))) {
          existing = d;
          break;
        }
      }
    }
    if (existing != null) {
      if (!mounted) return;
      await context.push('/reading/${Uri.encodeComponent(existing.id)}');
      return;
    }
    setState(() => _busyId = entry.id);
    try {
      final ReadingDoc doc = await downloadReadingCatalogEntry(
        ref,
        kind: ReadingCatalogKind.standardebooks,
        entry: entry,
      );
      await ref.read(readingLibraryProvider.notifier).addDoc(
            doc,
            checkQuota: false,
          );
      if (!mounted) return;
      await context.push('/reading/${Uri.encodeComponent(doc.id)}');
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('打开失败：$e')),
      );
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ReadingLibraryState library = ref.watch(readingLibraryProvider);
    final ReadingDoc? continueDoc = library.continueDoc;
    final List<ReadingCatalogEntry> classics = _classics;
    final List<ReadingCatalogEntry> harry = _showHarry
        ? kContemporaryNovelEntries
        : const <ReadingCatalogEntry>[];

    return PadScaffold(
      currentDestination: AppNavDestination.reading,
      showContinueLearning: false,
      topBar: PadTopBar(
        title: '小说',
        description: '经典名著与英文读物',
        leading: PadBackButton(onPressed: () => context.pop()),
        actions: <Widget>[
          TextButton(
            onPressed: () => context.push('/reading/catalog?source=standardebooks'),
            child: Text(
              '书库',
              style: TextStyle(
                color: AppDesignTokens.navAccent,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
        children: <Widget>[
          if (continueDoc != null) ...<Widget>[
            Text(
              '继续阅读',
              style: TextStyle(
                color: AppDesignTokens.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            Material(
              color: AppDesignTokens.appWhite,
              borderRadius: BorderRadius.circular(16),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => context.push(
                  '/reading/${Uri.encodeComponent(continueDoc.id)}',
                ),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppDesignTokens.borderGray),
                  ),
                  child: Row(
                    children: <Widget>[
                      SizedBox(
                        width: 52,
                        child: ReadingBookCover(
                          title: continueDoc.displayTitle,
                          coverUrl: continueDoc.coverUrl.trim().isNotEmpty
                              ? continueDoc.coverUrl
                              : featuredReadingCoverRelativeForTitle(
                                    continueDoc.title,
                                  ) ??
                                  '',
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          continueDoc.displayTitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppDesignTokens.textPrimary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Text(
                        '继续',
                        style: TextStyle(
                          color: AppDesignTokens.navAccent,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 18),
          ],
          SizedBox(
            height: 36,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _genres.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (BuildContext context, int index) {
                final ({String id, String label}) g = _genres[index];
                final bool on = _genre == g.id;
                return ChoiceChip(
                  label: Text(g.label),
                  selected: on,
                  onSelected: (_) => setState(() => _genre = g.id),
                  selectedColor: AppDesignTokens.navAccent,
                  labelStyle: TextStyle(
                    color: on
                        ? AppDesignTokens.onAccent
                        : AppDesignTokens.textPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                  backgroundColor: AppDesignTokens.appWhite,
                  side: BorderSide(color: AppDesignTokens.borderGray),
                  showCheckmark: false,
                );
              },
            ),
          ),
          const SizedBox(height: 16),
          if (harry.isNotEmpty) ...<Widget>[
            Text(
              '哈利波特',
              style: TextStyle(
                color: AppDesignTokens.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '1–7 · 已有配音',
              style: TextStyle(
                color: AppDesignTokens.textSecondary,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 12),
            for (int i = 0; i < harry.length; i++) ...<Widget>[
              _NovelRow(
                entry: harry[i],
                paletteIndex: i,
                busy: _busyId == harry[i].id,
                onTap: () => unawaited(_openEntry(harry[i])),
              ),
              const SizedBox(height: 10),
            ],
            const SizedBox(height: 8),
          ],
          Text(
            '适合你',
            style: TextStyle(
              color: AppDesignTokens.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '难度刚刚好，每次多读懂一点',
            style: TextStyle(
              color: AppDesignTokens.textSecondary,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 12),
          if (classics.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 32),
              child: Text(
                '这一类暂时没有书',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppDesignTokens.textSecondary),
              ),
            )
          else
            for (int i = 0; i < classics.length; i++) ...<Widget>[
              _NovelRow(
                entry: classics[i],
                paletteIndex: harry.length + i,
                busy: _busyId == classics[i].id,
                onTap: () => unawaited(_openEntry(classics[i])),
              ),
              const SizedBox(height: 10),
            ],
        ],
      ),
    );
  }
}

class _NovelRow extends StatelessWidget {
  const _NovelRow({
    required this.entry,
    required this.paletteIndex,
    required this.busy,
    required this.onTap,
  });

  final ReadingCatalogEntry entry;
  final int paletteIndex;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final String cover =
        featuredReadingCoverRelativeForTitle(entry.title) ??
            featuredReadingCoverRelativeForTitle(entry.titleZh) ??
            '';
    final String meta = <String>[
      if (entry.level.isNotEmpty) entry.level,
      if (entry.subtitle.isNotEmpty) entry.subtitle,
    ].join(' · ');
    return Material(
      color: AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: busy ? null : onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppDesignTokens.borderGray),
          ),
          child: Row(
            children: <Widget>[
              SizedBox(
                width: 58,
                child: ReadingBookCover(
                  title: entry.title,
                  level: entry.level,
                  subtitle: entry.titleZh,
                  coverUrl: cover,
                  paletteIndex: paletteIndex,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        const AccessTierBadge(
                          tier: ResourceAccessTier.free,
                          compact: true,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            entry.displayTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppDesignTokens.textPrimary,
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (entry.titleZh.trim().isNotEmpty) ...<Widget>[
                      const SizedBox(height: 2),
                      Text(
                        entry.titleZh,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppDesignTokens.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                    if (meta.isNotEmpty ||
                        readingDocHasAudiobook(entry.id) ||
                        readingDocHasAudiobook(entry.stableDocId)) ...<Widget>[
                      const SizedBox(height: 4),
                      Text(
                        <String>[
                          if (readingDocHasAudiobook(entry.id) ||
                              readingDocHasAudiobook(entry.stableDocId))
                            kReadingAudiobookBadge,
                          if (meta.isNotEmpty) meta,
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: (readingDocHasAudiobook(entry.id) ||
                                  readingDocHasAudiobook(entry.stableDocId))
                              ? AppDesignTokens.brandGreenDark
                              : AppDesignTokens.textSecondary,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (busy)
                const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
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
