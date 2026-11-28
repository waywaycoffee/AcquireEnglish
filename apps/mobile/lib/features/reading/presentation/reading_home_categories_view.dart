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

/// Reading home in the same column layout as the video home:
/// a title, then horizontal rows (shelf, classics, picture books, VOA).
class ReadingHomeCategoriesView extends ConsumerStatefulWidget {
  const ReadingHomeCategoriesView({
    required this.books,
    required this.progress,
    required this.onOpenBook,
    required this.onOpenCatalog,
    required this.onShowShelf,
    required this.onImport,
    required this.onSearch,
    this.downloadingId,
    super.key,
  });

  final List<ReadingDoc> books;
  final Map<String, ReadingProgress> progress;
  final ValueChanged<ReadingDoc> onOpenBook;
  final void Function(ReadingCatalogKind kind, ReadingCatalogEntry entry)
  onOpenCatalog;
  final VoidCallback onShowShelf;
  final VoidCallback onImport;
  final VoidCallback onSearch;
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

  @override
  Widget build(BuildContext context) {
    final List<ReadingDoc> readingNow = _continueBooks;
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
      children: <Widget>[
        ShellTopChrome(
          searchHint: '搜索阅读',
          onSearchTap: widget.onSearch,
        ),
        Text(
          '阅读',
          style: TextStyle(
            color: AppDesignTokens.textPrimary,
            fontSize: 28,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '书架 · 名著 · 绘本 · VOA',
          style: TextStyle(
            color: AppDesignTokens.textSecondary,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 18),
        if (readingNow.isNotEmpty) ...<Widget>[
          _SectionHeader(title: '继续阅读', onMore: widget.onShowShelf),
          const SizedBox(height: 10),
          _BookRow(
            books: readingNow,
            onOpen: widget.onOpenBook,
          ),
          const SizedBox(height: 22),
        ],
        _SectionHeader(title: '我的书架', onMore: widget.onShowShelf),
        const SizedBox(height: 10),
        if (widget.books.isEmpty)
          _EmptyShelfRow(onImport: widget.onImport, onCatalog: () {
            widget.onOpenCatalog(
              ReadingCatalogKind.standardebooks,
              const ReadingCatalogEntry(
                id: 'se:featured',
                title: '经典精选',
                kind: ReadingCatalogEntryKind.folder,
                path: 'featured',
              ),
            );
          })
        else
          _BookRow(books: widget.books, onOpen: widget.onOpenBook),
        const SizedBox(height: 22),
        _SectionHeader(
          title: '名著',
          onMore: () {
            widget.onOpenCatalog(
              ReadingCatalogKind.standardebooks,
              const ReadingCatalogEntry(
                id: 'se:featured',
                title: '经典精选',
                kind: ReadingCatalogEntryKind.folder,
                path: 'featured',
              ),
            );
          },
        ),
        const SizedBox(height: 10),
        if (_loadingCatalog)
          const _ColumnLoading()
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
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, required this.onMore});

  final String title;
  final VoidCallback onMore;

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
        TextButton(
          onPressed: onMore,
          child: Text(
            '更多',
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
  const _BookRow({required this.books, required this.onOpen});

  final List<ReadingDoc> books;
  final ValueChanged<ReadingDoc> onOpen;

  @override
  Widget build(BuildContext context) {
    final List<ReadingDoc> slice = books.length > 12
        ? books.sublist(0, 12)
        : books;
    return SizedBox(
      height: 176,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: slice.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (BuildContext context, int index) {
          final ReadingDoc doc = slice[index];
          return _PosterCard(
            title: doc.displayTitle,
            badge: doc.level.isEmpty ? '书架' : doc.level,
            cover: ReadingBookCover(
              title: doc.displayTitle,
              level: doc.level,
              coverUrl: doc.coverUrl,
            ),
            onTap: () => onOpen(doc),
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
    this.busy = false,
  });

  final String title;
  final String badge;
  final Widget cover;
  final VoidCallback? onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 112,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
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

class _EmptyShelfRow extends StatelessWidget {
  const _EmptyShelfRow({required this.onImport, required this.onCatalog});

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
