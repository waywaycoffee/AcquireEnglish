import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../home/presentation/learning_dashboard_provider.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../shell/presentation/arcade.dart';
import '../../shell/presentation/shell_page.dart';
import '../../shell/presentation/shortcut_group.dart';
import '../data/reading_catalog.dart';
import '../data/reading_cover_cache.dart';
import '../data/reading_home_taxonomy.dart';
import '../data/reading_iplus1.dart';
import '../data/reading_stats.dart';
import '../data/reading_vocab_lists.dart';
import '../domain/reading_doc.dart';
import 'reading_book_cover.dart';
import 'reading_catalog_download.dart';
import 'reading_iplus1_provider.dart';
import 'reading_library_provider.dart';
import 'reading_vocab_lists_sheet.dart';

/// Bottom-bar「读读」landing — B「我的书架」overview (stats + continue + categories).
class ReadingBookshelfHome extends ConsumerWidget {
  const ReadingBookshelfHome({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final LearningDailyRecord today = ref.watch(learningActivityProvider).today;
    final int seconds = today.readingStudyMilliseconds ~/ 1000;
    final ReadingLibraryState library = ref.watch(readingLibraryProvider);
    final ReadingHubStats hub = computeReadingHubStats(library);
    final ReadingVocabLists lists = ref.watch(readingVocabListsProvider);
    final ReadingDoc? continueDoc = library.continueDoc;
    final AsyncValue<List<ReadingIPlus1Match>> iPlus1 = ref.watch(
      readingIPlus1MatchesProvider,
    );
    final List<ReadingIPlus1Match> suited =
        iPlus1.asData?.value.take(3).toList(growable: false) ??
        const <ReadingIPlus1Match>[];

    final List<ReadingDoc> recent =
        library.all
            .where(
              (ReadingDoc d) => library.progressFor(d.id)?.lastOpenedAt != null,
            )
            .toList()
          ..sort(
            (ReadingDoc a, ReadingDoc b) => library
                .progressFor(b.id)!
                .lastOpenedAt!
                .compareTo(library.progressFor(a.id)!.lastOpenedAt!),
          );
    final double percent = continueDoc == null
        ? 0
        : library.progressFor(continueDoc.id)?.percent ?? 0;
    void open(ReadingDoc doc) =>
        context.push('/reading/${Uri.encodeComponent(doc.id)}');
    return ShellPage(
      destination: AppNavDestination.reading,
      title: '读读',
      trailing: IconButton(
        tooltip: '书库与导入',
        color: context.arcade.mist,
        icon: const Icon(Icons.upload_file_outlined),
        onPressed: () => context.push('/reading?view=library'),
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: <Widget>[
          ArcadeHero(
            petMotion: DoorPetMotion.read,
            tag: continueDoc == null ? '开始阅读' : '在读',
            color: context.arcade.lilac,
            title: continueDoc?.displayTitle ?? '挑一本喜欢的书',
            subtitle: continueDoc == null ? '从小说、绘本或课本开始阅读' : '已为你保留阅读位置',
            action: continueDoc == null ? '在线选书' : '继续阅读',
            image: 'growth-level-4.webp',
            onTap: () => continueDoc == null
                ? context.push('/reading/catalog')
                : open(continueDoc),
            caption: '阅读进度',
            status: '${(percent * 100).round()}%',
            value: percent,
            note: today.readArticleKeys.isNotEmpty || seconds >= 120
                ? '阅读已完成 · 今日阅读 ${seconds ~/ 60} 分 ${seconds % 60} 秒 · 重点词 ${lists.focusCount} 个'
                : '已读 $seconds 秒 · 读完一篇或再读 ${120 - seconds} 秒',
          ),
          const _HarryPotterShelf(),
          ArcadeTitle(
            '我的书架',
            hint:
                '${hub.docCount} 本 · 已读完 ${hub.completedCount} 本 · 约 ${hub.wordsReadEstimate} 词',
          ),
          ArcadePanel(
            padding: 6,
            child: Column(
              children: <Widget>[
                if (recent.isEmpty)
                  ArcadeRow(
                    icon: Icons.library_books_outlined,
                    label: '书库与导入',
                    detail: '从本地文件添加读物',
                    onTap: () => context.push('/reading?view=library'),
                  ),
                for (final ReadingDoc doc in recent.take(2))
                  ArcadeRow(
                    icon: Icons.menu_book,
                    label: doc.displayTitle,
                    detail:
                        '已读 ${((library.progressFor(doc.id)?.percent ?? 0) * 100).round()}%',
                    onTap: () => open(doc),
                    end: SizedBox(
                      width: 90,
                      child: ArcadeMeter(
                        library.progressFor(doc.id)?.percent ?? 0,
                        height: 6,
                        color: context.arcade.lilac,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          ShortcutGroup(
            title: '全部分区',
            items: <DoorShortcut>[
              const DoorShortcut(
                Icons.auto_stories_outlined,
                '小说',
                '/reading/novels',
              ),
              const DoorShortcut(
                Icons.cloud_download_outlined,
                '在线书库',
                '/reading/catalog',
              ),
              const DoorShortcut(
                Icons.movie_outlined,
                'AI 漫剧',
                '/serial-manga',
              ),
              const DoorShortcut(
                Icons.folder_open_outlined,
                '素材课程',
                '/material-courses',
              ),
              DoorShortcut.action(
                Icons.list_alt_rounded,
                '词表导入',
                () => showReadingVocabListsSheet(context, ref),
              ),
              const DoorShortcut(
                Icons.image_outlined,
                '绘本',
                '/reading/tapbooks?kind=picture',
              ),
              const DoorShortcut(
                Icons.newspaper,
                '杂志',
                '/reading/tapbooks?kind=magazine',
              ),
              const DoorShortcut(Icons.menu_book, '课本', '/reading/textbooks'),
            ],
          ),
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
            for (final ReadingIPlus1Match match in suited) ...<Widget>[
              _SuitedRow(
                doc: match.doc,
                newRate: match.unknownRate,
                onTap: () => context.push(
                  '/reading/${Uri.encodeComponent(match.doc.id)}',
                ),
              ),
              const SizedBox(height: 10),
            ],
          ],
        ],
      ),
    );
  }
}

/// 读读首页直接列出哈利波特，不用再进「小说」分类找。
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
        kind: ReadingCatalogKind.standardebooks,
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
        const ArcadeTitle('哈利波特', hint: '点一本就开始读'),
        ArcadePanel(
          padding: 6,
          child: Column(
            children: <Widget>[
              for (final ReadingCatalogEntry book in kContemporaryNovelEntries)
                ArcadeRow(
                  icon: Icons.menu_book,
                  color: context.arcade.lilac,
                  label: book.titleZh.trim().isEmpty
                      ? book.displayTitle
                      : book.titleZh,
                  detail: <String>[
                    kReadingAudiobookBadge,
                    if (book.level.isNotEmpty) book.level,
                  ].join(' · '),
                  onTap: () => unawaited(_open(book)),
                  end: _busyId == book.id
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(
                          Icons.chevron_right_rounded,
                          color: context.arcade.mist,
                        ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SuitedRow extends StatelessWidget {
  const _SuitedRow({
    required this.doc,
    required this.newRate,
    required this.onTap,
  });

  final ReadingDoc doc;
  final double newRate;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final String level = doc.level.trim();
    final String meta = <String>[
      if (level.isNotEmpty) level,
      if (doc.wordCount > 0) '${doc.wordCount} 词',
      '生词率 ${(newRate * 100).toStringAsFixed(1)}%',
    ].join(' · ');
    return Material(
      color: context.arcade.panel,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: context.arcade.edge),
          ),
          child: Row(
            children: <Widget>[
              SizedBox(
                width: 56,
                child: ReadingBookCover(
                  title: doc.displayTitle,
                  level: level,
                  coverUrl: doc.coverUrl.trim().isNotEmpty
                      ? doc.coverUrl
                      : featuredReadingCoverRelativeForTitle(doc.title) ?? '',
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      doc.displayTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.arcade.snow,
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                    if (doc.titleZh.trim().isNotEmpty &&
                        doc.titleZh.trim() != doc.title.trim()) ...<Widget>[
                      const SizedBox(height: 2),
                      Text(
                        doc.titleZh,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: context.arcade.mist,
                          fontSize: 12,
                        ),
                      ),
                    ],
                    const SizedBox(height: 4),
                    Text(
                      meta,
                      style: TextStyle(
                        color: context.arcade.mist,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: context.arcade.mist),
            ],
          ),
        ),
      ),
    );
  }
}
