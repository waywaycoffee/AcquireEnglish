import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/shell_top_chrome.dart';
import '../data/reading_catalog.dart';
import '../data/reading_cover_cache.dart';
import '../domain/reading_doc.dart';
import 'reading_book_cover.dart';
import 'reading_catalog_screen.dart';

/// Reading home as video-style category rows: books as covers, no wood shelf.
class ReadingHomeCategoriesView extends ConsumerStatefulWidget {
  const ReadingHomeCategoriesView({
    required this.books,
    required this.progress,
    required this.onOpenBook,
    required this.onLongPressBook,
    required this.onOpenCatalog,
    required this.onImport,
    required this.onSearch,
    required this.onMoreActions,
    this.selectForStudy = false,
    this.downloadingId,
    super.key,
  });

  final List<ReadingDoc> books;
  final Map<String, ReadingProgress> progress;
  final ValueChanged<ReadingDoc> onOpenBook;
  final ValueChanged<ReadingDoc> onLongPressBook;
  final void Function(ReadingCatalogKind kind, ReadingCatalogEntry entry)
  onOpenCatalog;
  final VoidCallback onImport;
  final VoidCallback onSearch;
  final VoidCallback onMoreActions;
  final bool selectForStudy;
  final String? downloadingId;

  @override
  ConsumerState<ReadingHomeCategoriesView> createState() =>
      _ReadingHomeCategoriesViewState();
}

class _ReadingHomeCategoriesViewState
    extends ConsumerState<ReadingHomeCategoriesView> {
  List<ReadingCatalogEntry> _featured = const <ReadingCatalogEntry>[];
  List<ReadingCatalogEntry> _pictureBooks = const <ReadingCatalogEntry>[];
  List<ReadingCatalogEntry> _voa = const <ReadingCatalogEntry>[];
  bool _loadingCatalog = true;
  bool _pictureBooksReady = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadColumns());
  }

  Future<void> _loadColumns() async {
    final ReadingCatalogClient client = ref.read(
      readingCatalogClientProvider,
    );
    try {
      final List<ReadingCatalogEntry> featured = await client.listPath(
        kind: ReadingCatalogKind.standardebooks,
        path: 'featured',
      );
      final List<ReadingCatalogEntry> voa = await client.listRoot(
        ReadingCatalogKind.voa,
      );
      if (mounted) {
        setState(() {
          _featured = featured;
          _voa = voa;
          _loadingCatalog = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingCatalog = false);
    }
    try {
      final List<ReadingCatalogEntry> books = await client.listRoot(
        ReadingCatalogKind.bookdash,
      );
      if (!mounted) return;
      setState(() {
        _pictureBooks = books.length > 12 ? books.sublist(0, 12) : books;
        _pictureBooksReady = true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _pictureBooksReady = true);
    }
  }

  List<ReadingDoc> get _harryPotterBooks {
    final List<ReadingDoc> books = <ReadingDoc>[
      for (final ReadingDoc doc in widget.books)
        if (doc.id.startsWith('ebook-harry-potter-') ||
            (doc.courseId ?? '') == 'harry-potter' ||
            doc.titleZh.contains('哈利') ||
            doc.title.toLowerCase().contains('harry potter'))
          doc,
    ];
    books.sort((ReadingDoc a, ReadingDoc b) {
      final int ai = int.tryParse(a.episodeId ?? '') ?? 0;
      final int bi = int.tryParse(b.episodeId ?? '') ?? 0;
      if (ai != bi) return ai.compareTo(bi);
      return a.displayTitle.compareTo(b.displayTitle);
    });
    return books;
  }

  List<ReadingDoc> get _continueBooks {
    final List<ReadingDoc> reading = <ReadingDoc>[
      for (final ReadingDoc doc in widget.books)
        if (_isInProgress(doc)) doc,
    ]..sort((ReadingDoc a, ReadingDoc b) {
      final DateTime aTime =
          widget.progress[a.id]?.lastOpenedAt ??
          DateTime.fromMillisecondsSinceEpoch(0);
      final DateTime bTime =
          widget.progress[b.id]?.lastOpenedAt ??
          DateTime.fromMillisecondsSinceEpoch(0);
      return bTime.compareTo(aTime);
    });
    return reading;
  }

  bool _isInProgress(ReadingDoc doc) {
    final ReadingProgress? progress = widget.progress[doc.id];
    if (progress == null || progress.completed) return false;
    return progress.percent > 0 && progress.percent < 1;
  }

  void _openFeaturedMore() {
    widget.onOpenCatalog(
      ReadingCatalogKind.standardebooks,
      const ReadingCatalogEntry(
        id: 'se:featured',
        title: '经典精选',
        kind: ReadingCatalogEntryKind.folder,
        path: 'featured',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<ReadingDoc> readingNow = _continueBooks;
    final bool studyPick = widget.selectForStudy;
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
      children: <Widget>[
        ShellTopChrome(
          searchHint: '搜索阅读',
          onSearchTap: widget.onSearch,
        ),
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                studyPick ? '选一本书' : '阅读',
                style: TextStyle(
                  color: AppDesignTokens.textPrimary,
                  fontSize: 28,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            IconButton(
              tooltip: '导入与更多',
              onPressed: widget.onMoreActions,
              icon: Icon(
                Icons.more_horiz_rounded,
                color: AppDesignTokens.textPrimary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          studyPick
              ? '点封面加入今日计划'
              : '我的书 · 哈利波特 · 名著 · 绘本 · VOA',
          style: TextStyle(
            color: AppDesignTokens.textSecondary,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 18),
        if (!studyPick && readingNow.isNotEmpty) ...<Widget>[
          const _SectionHeader(title: '继续阅读'),
          const SizedBox(height: 10),
          _BookRow(
            books: readingNow,
            onOpen: widget.onOpenBook,
            onLongPress: widget.onLongPressBook,
          ),
          const SizedBox(height: 22),
        ],
        _SectionHeader(
          title: '我的书',
          onMore: widget.onImport,
          moreLabel: '导入',
        ),
        const SizedBox(height: 10),
        if (widget.books.isEmpty)
          _EmptyBooksRow(
            onImport: widget.onImport,
            onCatalog: _openFeaturedMore,
          )
        else
          _BookRow(
            books: widget.books,
            onOpen: widget.onOpenBook,
            onLongPress: widget.onLongPressBook,
          ),
        if (!studyPick) ...<Widget>[
          if (_harryPotterBooks.isNotEmpty) ...<Widget>[
            const SizedBox(height: 22),
            const _SectionHeader(title: '哈利波特'),
            const SizedBox(height: 10),
            _BookRow(
              books: _harryPotterBooks,
              onOpen: widget.onOpenBook,
              onLongPress: widget.onLongPressBook,
            ),
          ],
          const SizedBox(height: 22),
          _SectionHeader(title: '名著', onMore: _openFeaturedMore),
          const SizedBox(height: 10),
          if (_loadingCatalog)
            const _ColumnLoading()
          else if (_featured.isEmpty)
            Text(
              '名著目录暂时打不开，点「更多」再试。',
              style: TextStyle(color: AppDesignTokens.textSecondary),
            )
          else
            _CatalogRow(
              entries: _featured,
              kind: ReadingCatalogKind.standardebooks,
              badge: '名著',
              downloadingId: widget.downloadingId,
              onOpen: widget.onOpenCatalog,
            ),
          const SizedBox(height: 22),
          _SectionHeader(
            title: '绘本',
            onMore: () {
              widget.onOpenCatalog(
                ReadingCatalogKind.bookdash,
                const ReadingCatalogEntry(
                  id: 'bd:root',
                  title: 'Book Dash',
                  kind: ReadingCatalogEntryKind.folder,
                ),
              );
            },
          ),
          const SizedBox(height: 10),
          if (!_pictureBooksReady)
            const _ColumnLoading()
          else if (_pictureBooks.isEmpty)
            Text(
              '绘本目录暂时打不开，点「更多」再试。',
              style: TextStyle(color: AppDesignTokens.textSecondary),
            )
          else
            _CatalogRow(
              entries: _pictureBooks,
              kind: ReadingCatalogKind.bookdash,
              badge: 'A1',
              downloadingId: widget.downloadingId,
              onOpen: widget.onOpenCatalog,
            ),
          const SizedBox(height: 22),
          _SectionHeader(
            title: 'VOA 短文',
            onMore: () {
              widget.onOpenCatalog(
                ReadingCatalogKind.voa,
                const ReadingCatalogEntry(
                  id: 'voa:root',
                  title: 'VOA Learning English',
                  kind: ReadingCatalogEntryKind.folder,
                ),
              );
            },
          ),
          const SizedBox(height: 10),
          if (_voa.isEmpty)
            const _ColumnLoading()
          else
            _CatalogRow(
              entries: _voa,
              kind: ReadingCatalogKind.voa,
              badge: 'VOA',
              downloadingId: widget.downloadingId,
              onOpen: widget.onOpenCatalog,
            ),
        ],
      ],
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    this.onMore,
    this.moreLabel = '更多',
  });

  final String title;
  final VoidCallback? onMore;
  final String moreLabel;

  @override
  Widget build(BuildContext context) {
    return Row(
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
        if (onMore != null)
          TextButton(
            onPressed: onMore,
            child: Text(
              moreLabel,
              style: TextStyle(
                color: AppDesignTokens.textSecondary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
      ],
    );
  }
}

class _BookRow extends StatelessWidget {
  const _BookRow({
    required this.books,
    required this.onOpen,
    required this.onLongPress,
  });

  final List<ReadingDoc> books;
  final ValueChanged<ReadingDoc> onOpen;
  final ValueChanged<ReadingDoc> onLongPress;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 176,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: books.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (BuildContext context, int index) {
          final ReadingDoc doc = books[index];
          return _PosterCard(
            title: doc.displayTitle,
            badge: doc.level.isEmpty ? '书' : doc.level,
            cover: ReadingBookCover(
              title: doc.displayTitle,
              level: doc.level,
              coverUrl: doc.coverUrl,
            ),
            onTap: () => onOpen(doc),
            onLongPress: () => onLongPress(doc),
          );
        },
      ),
    );
  }
}

class _CatalogRow extends StatelessWidget {
  const _CatalogRow({
    required this.entries,
    required this.kind,
    required this.badge,
    required this.onOpen,
    this.downloadingId,
  });

  final List<ReadingCatalogEntry> entries;
  final ReadingCatalogKind kind;
  final String badge;
  final void Function(ReadingCatalogKind kind, ReadingCatalogEntry entry)
  onOpen;
  final String? downloadingId;

  @override
  Widget build(BuildContext context) {
    final List<ReadingCatalogEntry> slice = entries.length > 12
        ? entries.sublist(0, 12)
        : entries;
    return SizedBox(
      height: 176,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: slice.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (BuildContext context, int index) {
          final ReadingCatalogEntry entry = slice[index];
          final String cover =
              featuredReadingCoverRelativeForTitle(entry.title) ?? '';
          final bool busy = downloadingId == entry.id;
          return _PosterCard(
            title: entry.displayTitle,
            badge: entry.level.isEmpty ? badge : entry.level,
            busy: busy,
            cover: ReadingBookCover(
              title: entry.displayTitle,
              level: entry.level,
              subtitle: entry.subtitle,
              coverUrl: cover,
            ),
            onTap: busy ? null : () => onOpen(kind, entry),
          );
        },
      ),
    );
  }
}

class _PosterCard extends StatelessWidget {
  const _PosterCard({
    required this.title,
    required this.badge,
    required this.cover,
    required this.onTap,
    this.onLongPress,
    this.busy = false,
  });

  final String title;
  final String badge;
  final Widget cover;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 112,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          borderRadius: BorderRadius.circular(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      cover,
                      Positioned(
                        left: 6,
                        top: 6,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: AppDesignTokens.brandGreenDark,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            badge,
                            style: const TextStyle(
                              color: AppDesignTokens.onAccent,
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                      if (busy)
                        const ColoredBox(
                          color: Color(0x66000000),
                          child: Center(
                            child: SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: AppDesignTokens.textPrimary,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  height: 1.2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyBooksRow extends StatelessWidget {
  const _EmptyBooksRow({required this.onImport, required this.onCatalog});

  final VoidCallback onImport;
  final VoidCallback onCatalog;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 88,
      child: Row(
        children: <Widget>[
          Expanded(child: _ActionTile(label: '导入本地书', onTap: onImport)),
          const SizedBox(width: 12),
          Expanded(child: _ActionTile(label: '去在线书库', onTap: onCatalog)),
        ],
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              color: AppDesignTokens.textPrimary,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }
}

class _ColumnLoading extends StatelessWidget {
  const _ColumnLoading();

  @override
  Widget build(BuildContext context) {
    return const SizedBox(
      height: 176,
      child: Align(
        alignment: Alignment.centerLeft,
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      ),
    );
  }
}
