import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../navigation/presentation/navigation_destination.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shell/presentation/shell_page.dart';
import '../data/reading_cover_cache.dart';
import '../data/reading_iplus1.dart';
import '../data/reading_stats.dart';
import '../data/reading_vocab_lists.dart';
import '../domain/reading_doc.dart';
import 'reading_book_cover.dart';
import 'reading_iplus1_provider.dart';
import 'reading_library_provider.dart';
import 'reading_stats_row.dart';
import 'reading_vocab_lists_sheet.dart';

/// Bottom-bar「读读」landing — B「我的书架」overview (stats + continue + categories).
class ReadingBookshelfHome extends ConsumerWidget {
  const ReadingBookshelfHome({super.key});

  static const List<({String label, String subtitle, String route, String coverHint})>
      _categories =
      <({String label, String subtitle, String route, String coverHint})>[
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
    final ReadingDoc? continueDoc = library.continueDoc;
    final AsyncValue<List<ReadingIPlus1Match>> iPlus1 =
        ref.watch(readingIPlus1MatchesProvider);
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
            '把喜欢的故事，慢慢读进生活',
            style: TextStyle(
              color: AppDesignTokens.textSecondary,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 14),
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
          const SizedBox(height: 20),
          Text(
            '继续阅读',
            style: TextStyle(
              color: AppDesignTokens.textPrimary,
              fontSize: 17,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 10),
          if (continueDoc == null)
            _EmptyContinueCard(
              onBrowse: () => context.push('/reading/novels'),
            )
          else
            _ContinueCard(
              doc: continueDoc,
              onContinue: () => context.push(
                '/reading/${Uri.encodeComponent(continueDoc.id)}',
              ),
            ),
          const SizedBox(height: 22),
          Text(
            '分类',
            style: TextStyle(
              color: AppDesignTokens.textPrimary,
              fontSize: 17,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 10),
          GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: 2,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 0.78,
            children: <Widget>[
              for (int i = 0; i < _categories.length; i++)
                _CategoryTile(
                  label: _categories[i].label,
                  subtitle: _categories[i].subtitle,
                  coverUrl: _categories[i].coverHint,
                  paletteIndex: i,
                  onTap: () => context.push(_categories[i].route),
                ),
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

class _ContinueCard extends StatelessWidget {
  const _ContinueCard({
    required this.doc,
    required this.onContinue,
  });

  final ReadingDoc doc;
  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    final String level = doc.level.trim();
    final int words = doc.wordCount;
    final String meta = <String>[
      if (level.isNotEmpty) level,
      if (words > 0) '约 $words 词',
    ].join(' · ');
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            SizedBox(
              width: 72,
              child: ReadingBookCover(
                title: doc.displayTitle,
                level: level,
                coverUrl: doc.coverUrl.trim().isNotEmpty
                    ? doc.coverUrl
                    : featuredReadingCoverRelativeForTitle(doc.title) ??
                        featuredReadingCoverRelativeForTitle(doc.titleZh) ??
                        '',
                paletteIndex: 0,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    doc.displayTitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppDesignTokens.textPrimary,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (meta.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 4),
                    Text(
                      meta,
                      style: TextStyle(
                        color: AppDesignTokens.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  const SizedBox(height: 6),
                  Text(
                    '已为你保留阅读位置',
                    style: TextStyle(
                      color: AppDesignTokens.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    height: 44,
                    child: FilledButton(
                      onPressed: onContinue,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppDesignTokens.navAccent,
                        foregroundColor: AppDesignTokens.onAccent,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: const Text(
                        '继续阅读 →',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ],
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
    return Material(
      color: AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppDesignTokens.borderGray),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 88),
                    child: ReadingBookCover(
                      title: label,
                      subtitle: subtitle,
                      coverUrl: coverUrl,
                      paletteIndex: paletteIndex,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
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
      ),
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
      color: AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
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
                        color: AppDesignTokens.textPrimary,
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
                          color: AppDesignTokens.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                    const SizedBox(height: 4),
                    Text(
                      meta,
                      style: TextStyle(
                        color: AppDesignTokens.textSecondary,
                        fontSize: 11,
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
