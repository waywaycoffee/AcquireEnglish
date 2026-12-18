import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../navigation/presentation/navigation_destination.dart';
import '../../shared/presentation/pad/arcade_hub_theme.dart';
import '../../shell/presentation/shell_page.dart';
import '../../shared/presentation/pad/pencil_hub.dart';
import '../../word_guard/presentation/pet_companion.dart';
import '../data/reading_catalog.dart';
import '../data/reading_cover_cache.dart';
import '../data/reading_iplus1.dart';
import '../data/reading_home_taxonomy.dart';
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

  static const List<({String label, String subtitle, String route})>
  _categories = <({String label, String subtitle, String route})>[
    (label: '小说', subtitle: '经典名著与英文读物', route: '/reading/novels'),
    (label: '绘本', subtitle: '互动点读与跟读', route: '/reading/tapbooks?kind=picture'),
    (
      label: '杂志',
      subtitle: '国家地理等英文杂志',
      route: '/reading/tapbooks?kind=magazine',
    ),
    (label: '课本', subtitle: '人教版等教材', route: '/reading/textbooks'),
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
    final ReadingDoc? preview = opened.isNotEmpty
        ? opened.first
        : (library.builtin.isNotEmpty ? library.builtin.first : null);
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
          IconButton(
            tooltip: '在线书库',
            onPressed: () => context.push('/reading/catalog'),
            icon: Icon(
              Icons.cloud_download_outlined,
              color: context.arcade.mist,
            ),
          ),
          IconButton(
            tooltip: '词表与导入',
            onPressed: () => showReadingVocabListsSheet(context, ref),
            icon: Icon(Icons.upload_file_outlined, color: context.arcade.mist),
          ),
        ],
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
        children: <Widget>[
          PencilGrid(
            actions: <HubAction>[
              hubLink(
                context,
                '在线书库',
                Icons.cloud_download_outlined,
                '/reading/catalog',
              ),
              hubLink(
                context,
                'AI 漫剧',
                Icons.auto_stories_outlined,
                '/reading/serial-manga',
              ),
              hubLink(
                context,
                '素材课程',
                Icons.folder_open_outlined,
                '/material-courses',
              ),
              (
                label: '词表导入',
                icon: Icons.upload_file_outlined,
                open: () => showReadingVocabListsSheet(context, ref),
              ),
            ],
          ),
          const SizedBox(height: 16),
          PencilHero(
            title: opened.isEmpty ? '找一本喜欢的书' : '继续阅读',
            subtitle: preview?.title ?? '读过的书会出现在这里',
            previewIcon: Icons.menu_book_outlined,
            coverPath: preview?.coverUrl ?? '',
            action: preview == null ? '去选小说' : '打开阅读',
            onPressed: () {
              if (preview == null) {
                context.push('/reading/novels');
              } else {
                openBook(preview);
              }
            },
            tint: HubTint.purple,
            height: 156,
            petMotion: DoorPetMotion.read,
          ),
          const PencilHeading('分类书架'),
          for (final category in _categories)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Material(
                color: context.arcade.panel,
                borderRadius: BorderRadius.circular(16),
                child: ListTile(
                  leading: Icon(
                    Icons.menu_book_outlined,
                    color: context.arcade.coral,
                  ),
                  title: Text(category.label),
                  subtitle: Text(category.subtitle),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push(category.route),
                ),
              ),
            ),
          if (opened.isNotEmpty) ...<Widget>[
            const PencilHeading('最近读过'),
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
          ],
          Material(
            color: context.arcade.panel,
            borderRadius: BorderRadius.circular(16),
            child: ListTile(
              key: const Key('reading-ai-drama'),
              leading: const Icon(Icons.movie_outlined),
              title: const Text('剧集视频'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push('/drama'),
            ),
          ),
          const _HarryPotterShelf(),
          if (suited.isNotEmpty) ...<Widget>[
            const SizedBox(height: 22),
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '适合你',
                    style: TextStyle(
                      color: context.arcade.snow,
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
                      color: context.arcade.coral,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
            Text(
              '难度刚刚好，每次多读懂一点',
              style: TextStyle(color: context.arcade.mist, fontSize: 12),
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
              color: context.arcade.panel,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: context.arcade.edge),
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
      await ref
          .read(readingLibraryProvider.notifier)
          .addDoc(doc, checkQuota: false);
      if (!mounted) return;
      await context.push('/reading/${Uri.encodeComponent(doc.id)}');
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('打开失败：$error')));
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
            color: context.arcade.snow,
            fontSize: 17,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '1–7 · 已有配音',
          style: TextStyle(color: context.arcade.mist, fontSize: 12),
        ),
        const SizedBox(height: 10),
        for (final ReadingCatalogEntry book in kContemporaryNovelEntries)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: context.arcade.panel,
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
                              featuredReadingCoverRelativeForTitle(
                                book.title,
                              ) ??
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
                                color: context.arcade.snow,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '$kReadingAudiobookBadge · ${book.level}',
                              style: TextStyle(
                                color: context.arcade.mist,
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
                          color: context.arcade.mist,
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
