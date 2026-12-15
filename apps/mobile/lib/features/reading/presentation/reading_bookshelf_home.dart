import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../navigation/presentation/navigation_destination.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shell/presentation/shell_page.dart';
import '../../word_guard/presentation/pet_companion.dart';
import '../data/reading_catalog.dart';
import '../data/reading_cover_cache.dart';
import '../data/reading_home_taxonomy.dart';
import '../data/reading_iplus1.dart';
import '../data/reading_stats.dart';
import '../data/reading_vocab_lists.dart';
import '../domain/reading_doc.dart';
import 'reading_book_cover.dart';
import 'reading_catalog_download.dart';
import 'reading_home_categories_view.dart';
import 'reading_iplus1_provider.dart';
import 'reading_library_provider.dart';
import 'reading_stats_row.dart';
import 'reading_vocab_lists_sheet.dart';

/// Bottom-bar「读读」landing — B「我的书架」overview (stats + continue + categories).
class ReadingBookshelfHome extends ConsumerWidget {
  const ReadingBookshelfHome({super.key});

  static const List<
    ({String label, String subtitle, String route, String coverHint})
  >
  _categories = <({String label, String subtitle, String route, String coverHint})>[
    (
      label: '小说',
      subtitle: '经典名著与英文读物',
      route: '/reading/novels',
      coverHint: kWizardOfOzCoverRelative,
    ),
    (
      label: '绘本',
      subtitle: '互动点读与跟读',
      route: '/reading/tapbooks?kind=picture',
      coverHint:
          '/media/reading/tapbooks/raz-a-a-fish-sees/v2-06b7a6ba2676/cover.jpg',
    ),
    (
      label: '杂志',
      subtitle: '国家地理等英文杂志',
      route: '/reading/tapbooks?kind=magazine',
      coverHint:
          '/media/reading/tapbooks/mag-national-geographic-kids-nationalgeographic-kids-201804/assets/page-001.jpg',
    ),
    (
      label: '课本',
      subtitle: '人教版等教材',
      route: '/reading/textbooks',
      coverHint: '/media/reading/k12/pep-y3-wuxin-g3-a/cover.jpg',
    ),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ReadingLibraryState library = ref.watch(readingLibraryProvider);
    final ReadingHubStats hub = computeReadingHubStats(library);
    final ReadingVocabLists lists = ref.watch(readingVocabListsProvider);
    final List<ReadingProgress> recent =
        library.progress.values
            .where((ReadingProgress p) => p.lastOpenedAt != null)
            .toList()
          ..sort(
            (ReadingProgress a, ReadingProgress b) =>
                b.lastOpenedAt!.compareTo(a.lastOpenedAt!),
          );
    final List<ReadingDoc> opened = recent
        .map((ReadingProgress p) => library.docById(p.docId))
        .whereType<ReadingDoc>()
        .take(12)
        .toList();
    void openBook(ReadingDoc doc) =>
        context.push('/reading/${Uri.encodeComponent(doc.id)}');
    final AsyncValue<List<ReadingIPlus1Match>> iPlus1 = ref.watch(
      readingIPlus1MatchesProvider,
    );
    final List<ReadingIPlus1Match> suited =
        iPlus1.asData?.value.take(3).toList(growable: false) ??
        const <ReadingIPlus1Match>[];

    return ShellPage(
      destination: AppNavDestination.reading,
      title: '我的书架',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const DoorPet(DoorPetMotion.read),
          IconButton(
            tooltip: '在线书库',
            onPressed: () => context.push('/reading/catalog'),
            icon: Icon(
              Icons.cloud_download_outlined,
              color: AppDesignTokens.textSecondary,
            ),
          ),
          IconButton(
            tooltip: '词表与导入',
            onPressed: () => showReadingVocabListsSheet(context, ref),
            icon: Icon(
              Icons.upload_file_outlined,
              color: AppDesignTokens.textSecondary,
            ),
          ),
        ],
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
        children: <Widget>[
          Text(
            '继续阅读',
            style: TextStyle(
              color: AppDesignTokens.textPrimary,
              fontSize: 17,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 10),
          if (opened.isEmpty)
            _EmptyContinueCard(onBrowse: () => context.push('/reading/novels'))
          else
            ReadingBookRow(
              books: opened,
              onOpen: openBook,
              badgeFor: (ReadingDoc doc) {
                final ReadingProgress progress = library.progressFor(doc.id)!;
                return progress.completed
                    ? '已读完'
                    : '${(progress.percent * 100).round()}%';
              },
            ),
          const SizedBox(height: 18),
          ListTile(
            key: const Key('reading-ai-drama'),
            leading: const Icon(Icons.movie_outlined),
            title: const Text('AI 漫剧'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/drama'),
          ),
          const SizedBox(height: 12),
          Text(
            '分类',
            style: TextStyle(
              color: AppDesignTokens.textPrimary,
              fontSize: 17,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 198,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _categories.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (BuildContext context, int i) => _CategoryTile(
                label: _categories[i].label,
                subtitle: _categories[i].subtitle,
                coverUrl: _categories[i].coverHint,
                paletteIndex: i,
                onTap: () => context.push(_categories[i].route),
              ),
            ),
          ),
          const SizedBox(height: 22),
          const _HarryPotterShelf(),
          if (suited.isNotEmpty) ...<Widget>[
            const SizedBox(height: 22),
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '适合你',
                    style: TextStyle(
                      color: AppDesignTokens.textPrimary,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => context.push('/reading/novels'),
                  child: Text(
                    '查看全部 >',
                    style: TextStyle(
                      color: AppDesignTokens.navAccent,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
            Text(
              '难度刚刚好，每次多读懂一点',
              style: TextStyle(
                color: AppDesignTokens.textSecondary,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 10),
            ReadingBookRow(
              books: suited
                  .map((ReadingIPlus1Match match) => match.doc)
                  .toList(),
              onOpen: openBook,
              badgeFor: (ReadingDoc doc) =>
                  '生词 ${(suited.firstWhere((ReadingIPlus1Match m) => m.doc.id == doc.id).unknownRate * 100).round()}%',
            ),
          ],
          const SizedBox(height: 20),
          DecoratedBox(
            decoration: BoxDecoration(
              color: AppDesignTokens.appWhite,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppDesignTokens.borderGray),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
              child: ReadingStatsRow(
                values: <String, int>{
                  '藏书': hub.docCount,
                  '已打开': hub.openedCount,
                  '读完': hub.completedCount,
                  '约读词': hub.wordsReadEstimate,
                  '已会词': lists.knownCount,
                  '重点词': lists.focusCount,
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyContinueCard extends StatelessWidget {
  const _EmptyContinueCard({required this.onBrowse});

  final VoidCallback onBrowse;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              '还没有在读的书',
              style: TextStyle(
                color: AppDesignTokens.textPrimary,
                fontWeight: FontWeight.w800,
                fontSize: 16,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '从小说或绘本挑一本，读过的会出现在这里',
              style: TextStyle(
                color: AppDesignTokens.textSecondary,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 46,
              child: FilledButton(
                onPressed: onBrowse,
                style: FilledButton.styleFrom(
                  backgroundColor: AppDesignTokens.navAccent,
                  foregroundColor: AppDesignTokens.onAccent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: const Text(
                  '去选书 →',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({
    required this.label,
    required this.subtitle,
    required this.coverUrl,
    required this.paletteIndex,
    required this.onTap,
  });

  final String label;
  final String subtitle;
  final String coverUrl;
  final int paletteIndex;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 118,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(right: 8, bottom: 4),
                child: ReadingBookCover(
                  title: label,
                  subtitle: subtitle,
                  coverUrl: coverUrl,
                  paletteIndex: paletteIndex,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              style: TextStyle(
                color: AppDesignTokens.textPrimary,
                fontWeight: FontWeight.w800,
                fontSize: 15,
              ),
            ),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppDesignTokens.textSecondary,
                fontSize: 11,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 我的书架直接列出 7 本，不用等下载进「我的书」才出现。
class _HarryPotterShelf extends ConsumerStatefulWidget {
  const _HarryPotterShelf();

  @override
  ConsumerState<_HarryPotterShelf> createState() => _HarryPotterShelfState();
}

class _HarryPotterShelfState extends ConsumerState<_HarryPotterShelf> {
  String? _busyId;

  Future<void> _open(ReadingCatalogEntry entry) async {
    if (_busyId != null) return;
    final ReadingLibraryState library = ref.read(readingLibraryProvider);
    ReadingDoc? existing = library.docById(entry.id);
    existing ??= library.docById(entry.stableDocId);
    if (existing != null && existing.hasBody) {
      if (!mounted) return;
      await context.push('/reading/${Uri.encodeComponent(existing.id)}');
      return;
    }
    setState(() => _busyId = entry.id);
    try {
      final ReadingDoc doc = await downloadReadingCatalogEntry(
        ref,
        kind: ReadingCatalogKind.contemporary,
        entry: entry,
      );
      await ref.read(readingLibraryProvider.notifier).addDoc(
            doc,
            checkQuota: false,
          );
      if (!mounted) return;
      await context.push('/reading/${Uri.encodeComponent(doc.id)}');
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('打开失败：$error')),
      );
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          '哈利波特',
          style: TextStyle(
            color: AppDesignTokens.textPrimary,
            fontSize: 17,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '1–7 · 已有配音',
          style: TextStyle(color: AppDesignTokens.textSecondary, fontSize: 12),
        ),
        const SizedBox(height: 10),
        for (final ReadingCatalogEntry book in kContemporaryNovelEntries)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: AppDesignTokens.appWhite,
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: _busyId == null ? () => unawaited(_open(book)) : null,
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Row(
                    children: <Widget>[
                      SizedBox(
                        width: 48,
                        height: 68,
                        child: ReadingBookCover(
                          title: book.title,
                          subtitle: book.titleZh,
                          coverUrl:
                              featuredReadingCoverRelativeForTitle(book.title) ??
                              featuredReadingCoverRelativeForTitle(
                                book.titleZh,
                              ) ??
                              '',
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              book.titleZh.trim().isEmpty
                                  ? book.displayTitle
                                  : book.titleZh,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: AppDesignTokens.textPrimary,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '$kReadingAudiobookBadge · ${book.level}',
                              style: TextStyle(
                                color: AppDesignTokens.textSecondary,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (_busyId == book.id)
                        const SizedBox(
                          width: 18,
                          height: 18,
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
            ),
          ),
      ],
    );
  }
}
