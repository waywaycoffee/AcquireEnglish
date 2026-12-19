import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../membership/domain/content_access.dart';
import '../../membership/presentation/access_tier_badge.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/shell_top_chrome.dart';
import '../../sync/data/acquire_api_client.dart';
import '../data/reading_catalog.dart';
import '../data/reading_cover_cache.dart';
import '../data/reading_home_taxonomy.dart';
import '../data/reading_iplus1.dart';
import '../data/reading_slice_store.dart';
import '../data/tapbook_catalog_cache.dart';
import '../domain/nce_textbook_catalog.dart';
import '../domain/reading_doc.dart';
import '../domain/tap_picture_book.dart';
import 'reading_book_cover.dart';
import 'reading_catalog_provider.dart';
import 'reading_daily_slice_card.dart';
import 'reading_iplus1_provider.dart';
import 'tap_picture_book_reader_screen.dart';

/// Primary reading landing: video-style **分类横滑封面墙** (category rows).
/// 立体书 look lives on [ReadingBookCover] cards only; wood oak shelf is cancelled.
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
  List<ReadingCatalogEntry> _starters = const <ReadingCatalogEntry>[];
  List<ReadingCatalogEntry> _onestop = const <ReadingCatalogEntry>[];
  List<ReadingCatalogEntry> _lit2go = const <ReadingCatalogEntry>[];
  List<ReadingCatalogEntry> _newsLevels = const <ReadingCatalogEntry>[];
  List<ReadingCatalogEntry> _freeKids = const <ReadingCatalogEntry>[];
  List<ReadingCatalogEntry> _bbc = const <ReadingCatalogEntry>[];
  List<ReadingCatalogEntry> _openStax = const <ReadingCatalogEntry>[];
  List<Map<String, dynamic>> _magazines = const <Map<String, dynamic>>[];
  bool _loadingCatalog = true;
  bool _pictureBooksReady = false;
  bool _magazinesReady = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadColumns());
    unawaited(_loadMagazines());
  }

  Future<void> _loadMagazines() async {
    try {
      final List<Map<String, dynamic>> cached = await TapbookCatalogCache.read();
      if (cached.isNotEmpty && mounted) {
        setState(() {
          _magazines = _magazinePreview(cached);
        });
      }
    } catch (_) {}
    try {
      final List<Map<String, dynamic>> rows = await ref
          .read(acquireApiClientProvider)
          .listReadingTapbooks();
      await TapbookCatalogCache.write(rows);
      if (!mounted) return;
      setState(() {
        _magazines = _magazinePreview(rows);
        _magazinesReady = true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _magazinesReady = true);
    }
  }

  List<Map<String, dynamic>> _magazinePreview(List<Map<String, dynamic>> rows) {
    final List<Map<String, dynamic>> magazines = rows
        .where(tapbookRowIsMagazine)
        .toList(growable: false);
    return magazines.length > 12 ? magazines.sublist(0, 12) : magazines;
  }

  Future<void> _openMagazine(String bookId) async {
    final String id = bookId.trim();
    if (id.isEmpty) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TapPictureBookReaderScreen(bookId: id),
      ),
    );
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
      final List<ReadingCatalogEntry> onestop = await client.listRoot(
        ReadingCatalogKind.onestop,
      );
      List<ReadingCatalogEntry> starters = const <ReadingCatalogEntry>[];
      try {
        starters = await client.listStarterEntries();
      } catch (_) {}
      List<ReadingCatalogEntry> nil = const <ReadingCatalogEntry>[];
      try {
        nil = await client.listRoot(ReadingCatalogKind.newsinlevels);
      } catch (_) {}
      List<ReadingCatalogEntry> bbc = const <ReadingCatalogEntry>[];
      try {
        bbc = await client.listRoot(ReadingCatalogKind.bbc);
      } catch (_) {}
      if (mounted) {
        setState(() {
          _featured = featured;
          _voa = voa;
          _onestop = onestop;
          _starters = starters;
          _newsLevels = nil;
          _bbc = bbc;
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
    try {
      final List<ReadingCatalogEntry> lit2go = await client.listRoot(
        ReadingCatalogKind.lit2go,
      );
      if (!mounted) return;
      setState(() {
        _lit2go = lit2go.length > 12 ? lit2go.sublist(0, 12) : lit2go;
      });
    } catch (_) {}
    try {
      final List<ReadingCatalogEntry> freeKids = await client.listRoot(
        ReadingCatalogKind.freekids,
      );
      if (!mounted) return;
      setState(() {
        _freeKids = freeKids.length > 12 ? freeKids.sublist(0, 12) : freeKids;
      });
    } catch (_) {}
    try {
      final List<ReadingCatalogEntry> openStax = await client.listRoot(
        ReadingCatalogKind.openstax,
      );
      if (!mounted) return;
      setState(() {
        _openStax = openStax.length > 12 ? openStax.sublist(0, 12) : openStax;
      });
    } catch (_) {}
  }

  List<ReadingDoc> get _audiobookDocs {
    final List<ReadingDoc> books = <ReadingDoc>[
      for (final ReadingDoc doc in widget.books)
        if (readingDocHasAudiobook(doc.id) &&
            !doc.id.startsWith('ebook-harry-potter-'))
          doc,
    ]..sort((ReadingDoc a, ReadingDoc b) =>
        a.displayTitle.compareTo(b.displayTitle));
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

  List<ReadingCatalogEntry> _genre(String genre) {
    final List<ReadingCatalogEntry> fromTaxonomy = featuredEntriesForGenre(
      genre,
    );
    if (fromTaxonomy.isNotEmpty) return fromTaxonomy;
    return _featured;
  }

  Widget _catalogSection({
    required String title,
    required List<ReadingCatalogEntry> entries,
    required ReadingCatalogKind kind,
    required String badge,
    VoidCallback? onMore,
    bool loading = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const SizedBox(height: 22),
        _SectionHeader(title: title, onMore: onMore),
        const SizedBox(height: 10),
        if (loading)
          const _ColumnLoading()
        else if (entries.isEmpty)
          Text(
            '这一栏暂时没有内容，点「更多」打开书库。',
            style: TextStyle(color: AppDesignTokens.textSecondary),
          )
        else
          _CatalogRow(
            entries: entries,
            kind: kind,
            badge: badge,
            downloadingId: widget.downloadingId,
            onOpen: widget.onOpenCatalog,
          ),
      ],
    );
  }

  Widget _magazineSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const SizedBox(height: 22),
        _SectionHeader(
          title: '杂志阅读',
          onMore: () => context.push('/reading/tapbooks?kind=magazine'),
        ),
        const SizedBox(height: 10),
        if (!_magazinesReady && _magazines.isEmpty)
          const _ColumnLoading()
        else if (_magazines.isEmpty)
          Text(
            '这一栏暂时没有内容，点「更多」打开杂志书架。',
            style: TextStyle(color: AppDesignTokens.textSecondary),
          )
        else
          SizedBox(
            height: 176,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _magazines.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (BuildContext context, int index) {
                final Map<String, dynamic> row = _magazines[index];
                final String bookId = '${row['book_id'] ?? ''}'.trim();
                final String title = tapbookMagazineTitle(row);
                final String cover = '${row['cover_url'] ?? ''}'.trim();
                return _PosterCard(
                  title: title,
                  badge: '杂志',
                  cover: ReadingBookCover(
                    title: title,
                    subtitle: '英文杂志',
                    coverUrl: cover,
                  ),
                  onTap: bookId.isEmpty
                      ? null
                      : () => unawaited(_openMagazine(bookId)),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _railHeader(ReadingDiscoverRail rail) {
    return Padding(
      padding: const EdgeInsets.only(top: 30),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 4,
            height: 36,
            margin: const EdgeInsets.only(right: 10, top: 2),
            decoration: BoxDecoration(
              color: AppDesignTokens.navAccent,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  rail.title,
                  style: TextStyle(
                    color: AppDesignTokens.textPrimary,
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                Text(
                  rail.subtitle,
                  style: TextStyle(
                    color: AppDesignTokens.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _openFolder(
    ReadingCatalogKind kind,
    String id,
    String title, {
    String? path,
  }) {
    widget.onOpenCatalog(
      kind,
      ReadingCatalogEntry(
        id: id,
        title: title,
        kind: ReadingCatalogEntryKind.folder,
        path: path ?? '',
      ),
    );
  }

  Widget _linkTile(String text, VoidCallback onTap, {Key? key}) {
    return Material(
      key: key,
      color: AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  text,
                  style: TextStyle(
                    color: AppDesignTokens.textPrimary,
                    fontWeight: FontWeight.w700,
                    height: 1.35,
                  ),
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

  List<Widget> _mineChildren({
    required List<ReadingDoc> readingNow,
    required bool studyPick,
    required Map<String, String> sliceBadges,
  }) {
    return <Widget>[
      if (!studyPick && readingNow.isNotEmpty) ...<Widget>[
        const _SectionHeader(title: '继续阅读'),
        const SizedBox(height: 10),
        _BookRow(
          books: readingNow,
          onOpen: widget.onOpenBook,
          onLongPress: widget.onLongPressBook,
          audioBadge: true,
          sliceBadges: sliceBadges,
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
          audioBadge: true,
          sliceBadges: sliceBadges,
        ),
    ];
  }

  List<Widget> _discoverChildren({
    required List<ReadingDoc> audioDocs,
    required Map<String, String> sliceBadges,
    required ReadingActiveSlice? serial,
    required List<ReadingDoc> iPlus1Docs,
  }) {
    final List<ReadingCatalogEntry> classics = _featured.isEmpty
        ? allFeaturedStandardEbooks()
              .map(featuredEntryFromSpec)
              .toList(growable: false)
        : _featured;
    return <Widget>[
      // 1 · 刚好 i+1 — ranked shelf docs, else the A1 starter pool.
      if (iPlus1Docs.isNotEmpty || _starters.isNotEmpty) ...<Widget>[
        _railHeader(ReadingDiscoverRail.iPlus1),
        const SizedBox(height: 10),
        if (iPlus1Docs.isNotEmpty)
          _BookRow(
            books: iPlus1Docs,
            onOpen: widget.onOpenBook,
            onLongPress: widget.onLongPressBook,
            badgeFor: (ReadingDoc _) => ReadingDiscoverRail.iPlus1.title,
            sliceBadges: sliceBadges,
          )
        else
          _CatalogRow(
            entries: _starters,
            kind: ReadingCatalogKind.standardebooks,
            badge: 'A1',
            downloadingId: widget.downloadingId,
            onOpen: widget.onOpenCatalog,
          ),
      ],
      // 2 · 今日片 — the serial the learner follows; else start one.
      // （词书连载漫剧已升为独立模块 `/serial-manga`，不再嵌在阅读首页。）
      _railHeader(ReadingDiscoverRail.serialToday),
      const SizedBox(height: 10),
      if (serial != null)
        const ReadingDailySliceCard()
      else ...<Widget>[
        Text(
          '选一本名著开始连载：每天读一片，读完做 3 道小题再解锁下一片。',
          style: TextStyle(
            color: AppDesignTokens.textSecondary,
            fontSize: 13,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 10),
        if (_loadingCatalog && _featured.isEmpty)
          const _ColumnLoading()
        else
          _CatalogRow(
            entries: classics,
            kind: ReadingCatalogKind.standardebooks,
            badge: '连载',
            downloadingId: widget.downloadingId,
            onOpen: widget.onOpenCatalog,
          ),
      ],
      // 4 · 每日一文 — rotating pick from the graded short-text pool.
      if (_onestop.isNotEmpty) ...<Widget>[
        _railHeader(ReadingDiscoverRail.dailyArticle),
        const SizedBox(height: 10),
        _CatalogRow(
          entries: rotateDaily(_onestop),
          kind: ReadingCatalogKind.onestop,
          badge: '今日',
          downloadingId: widget.downloadingId,
          onOpen: widget.onOpenCatalog,
        ),
      ],
      // 4 · 名著精读 (slice-aware: long books open as today's slice).
      _railHeader(ReadingDiscoverRail.classics),
      _catalogSection(
        title: '哈利波特',
        entries: kContemporaryNovelEntries,
        kind: ReadingCatalogKind.contemporary,
        badge: kReadingAudiobookBadge,
        onMore: () => context.push('/reading/novels'),
      ),
      _catalogSection(
        title: '名著精选',
        entries: classics,
        kind: ReadingCatalogKind.standardebooks,
        badge: '名著',
        loading: _loadingCatalog && _featured.isEmpty,
        onMore: _openFeaturedMore,
      ),
      _catalogSection(
        title: '奇幻冒险',
        entries: _genre('fantasy'),
        kind: ReadingCatalogKind.standardebooks,
        badge: '奇幻',
        onMore: _openFeaturedMore,
      ),
      _catalogSection(
        title: '探险航海',
        entries: _genre('adventure'),
        kind: ReadingCatalogKind.standardebooks,
        badge: '探险',
        onMore: _openFeaturedMore,
      ),
      _catalogSection(
        title: '侦探悬疑',
        entries: _genre('mystery'),
        kind: ReadingCatalogKind.standardebooks,
        badge: '悬疑',
        onMore: _openFeaturedMore,
      ),
      _catalogSection(
        title: '人文经典',
        entries: _genre('romance'),
        kind: ReadingCatalogKind.standardebooks,
        badge: '经典',
        onMore: _openFeaturedMore,
      ),
      // 5 · 故事 / 童话
      _railHeader(ReadingDiscoverRail.stories),
      _catalogSection(
        title: '儿童绘本',
        entries: _pictureBooks,
        kind: ReadingCatalogKind.bookdash,
        badge: 'A1',
        loading: !_pictureBooksReady,
        onMore: () =>
            _openFolder(ReadingCatalogKind.bookdash, 'bd:root', 'Book Dash'),
      ),
      _magazineSection(),
      _catalogSection(
        title: 'Free Kids Books',
        entries: _freeKids,
        kind: ReadingCatalogKind.freekids,
        badge: '儿童',
        loading: _loadingCatalog && _freeKids.isEmpty,
        onMore: () => _openFolder(
          ReadingCatalogKind.freekids,
          'fkb:root',
          'Free Kids Books',
        ),
      ),
      // 6 · 新闻 / 时文
      _railHeader(ReadingDiscoverRail.news),
      _catalogSection(
        title: '分级新闻',
        entries: _onestop,
        kind: ReadingCatalogKind.onestop,
        badge: '新闻',
        loading: _loadingCatalog && _onestop.isEmpty,
        onMore: () => _openFolder(
          ReadingCatalogKind.onestop,
          'onestop:root',
          'OneStopEnglish',
        ),
      ),
      _catalogSection(
        title: 'News in Levels',
        entries: _newsLevels,
        kind: ReadingCatalogKind.newsinlevels,
        badge: '分级',
        loading: _loadingCatalog && _newsLevels.isEmpty,
        onMore: () => _openFolder(
          ReadingCatalogKind.newsinlevels,
          'nil:root',
          'News in Levels',
        ),
      ),
      _catalogSection(
        title: 'VOA 慢速',
        entries: _voa,
        kind: ReadingCatalogKind.voa,
        badge: 'VOA',
        loading: _loadingCatalog && _voa.isEmpty,
        onMore: () => _openFolder(
          ReadingCatalogKind.voa,
          'voa:root',
          'VOA Learning English',
        ),
      ),
      _catalogSection(
        title: 'BBC Learning',
        entries: _bbc,
        kind: ReadingCatalogKind.bbc,
        badge: 'BBC',
        loading: _loadingCatalog && _bbc.isEmpty,
        onMore: () => _openFolder(
          ReadingCatalogKind.bbc,
          'bbc:root',
          'BBC Learning English',
        ),
      ),
      // 7 · 考试阅读 — existing exam reading hub.
      _railHeader(ReadingDiscoverRail.exam),
      const SizedBox(height: 10),
      _linkTile(
        '中考 / 高考 / 四六级阅读篇、技巧课与限时模考，进入应试 · 阅读。',
        () => context.push('/exam/reading'),
        key: const Key('reading-discover-exam'),
      ),
      // 8 · 有声读物
      _railHeader(ReadingDiscoverRail.audio),
      const SizedBox(height: 10),
      if (audioDocs.isNotEmpty)
        _BookRow(
          books: audioDocs,
          onOpen: widget.onOpenBook,
          onLongPress: widget.onLongPressBook,
          audioBadge: true,
          sliceBadges: sliceBadges,
        )
      else
        _CatalogRow(
          entries: kAudiobookCatalogEntries,
          kind: ReadingCatalogKind.standardebooks,
          badge: '有声',
          downloadingId: widget.downloadingId,
          onOpen: widget.onOpenCatalog,
        ),
      _catalogSection(
        title: 'Lit2Go 听读',
        entries: _lit2go,
        kind: ReadingCatalogKind.lit2go,
        badge: '名著',
        loading: _loadingCatalog && _lit2go.isEmpty,
        onMore: () =>
            _openFolder(ReadingCatalogKind.lit2go, 'lit2go:root', 'Lit2Go'),
      ),
      // 9 · K12 教材精选 + 新概念全四册
      _railHeader(ReadingDiscoverRail.k12),
      const SizedBox(height: 10),
      _linkTile(
        '人教 / 北师大 / 译林等课次音频教材。点这里按年级浏览。',
        () => context.push('/reading/textbooks'),
        key: const Key('reading-discover-k12'),
      ),
      const SizedBox(height: 12),
      _SectionHeader(
        title: '新概念英语全四册',
        onMore: () => context.push(
          '/reading/textbooks?stage=curriculum&grade=nce',
        ),
      ),
      const SizedBox(height: 10),
      SizedBox(
        height: 176,
        child: ListView.separated(
          key: const Key('reading-discover-nce'),
          scrollDirection: Axis.horizontal,
          itemCount: kNceTextbookBooks.length,
          separatorBuilder: (_, __) => const SizedBox(width: 12),
          itemBuilder: (BuildContext context, int index) {
            final NceTextbookBook book = kNceTextbookBooks[index];
            return SizedBox(
              width: 118,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => context.push(
                    '/reading/textbooks/nce/${book.bookNumber}',
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(
                        child: ReadingBookCover(
                          standing: false,
                          title: book.titleZh,
                          level: book.level,
                          paletteIndex: book.bookNumber + 1,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        book.titleZh,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: AppDesignTokens.textPrimary,
                          height: 1.25,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
      _catalogSection(
        title: 'OpenStax 教材',
        entries: _openStax,
        kind: ReadingCatalogKind.openstax,
        badge: '教材',
        loading: _loadingCatalog && _openStax.isEmpty,
        onMore: () =>
            _openFolder(ReadingCatalogKind.openstax, 'osx:root', 'OpenStax'),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final List<ReadingDoc> readingNow = _continueBooks;
    final List<ReadingDoc> audioDocs = _audiobookDocs;
    final bool studyPick = widget.selectForStudy;
    final Map<String, String> sliceBadges = ref.watch(
      readingSliceBadgesProvider,
    );
    final ReadingActiveSlice? serial = studyPick
        ? null
        : ref.watch(readingActiveSliceProvider);
    final List<ReadingDoc> iPlus1Docs = studyPick
        ? const <ReadingDoc>[]
        : <ReadingDoc>[
            for (final ReadingIPlus1Match m
                in ref.watch(readingIPlus1MatchesProvider).asData?.value ??
                    const <ReadingIPlus1Match>[])
              if (m.band == ReadingIPlus1Band.ideal) m.doc,
          ];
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
              : '分类横滑封面墙 · 有声 · 名著 · 绘本 · 杂志 · 分级新闻 · 教材',
          style: TextStyle(
            color: AppDesignTokens.textSecondary,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 18),
        ..._mineChildren(
          readingNow: readingNow,
          studyPick: studyPick,
          sliceBadges: sliceBadges,
        ),
        if (!studyPick) ...<Widget>[
          const SizedBox(height: 8),
          ..._discoverChildren(
            audioDocs: audioDocs,
            sliceBadges: sliceBadges,
            serial: serial,
            iPlus1Docs: iPlus1Docs,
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
    this.audioBadge = false,
    this.badgeFor,
    this.sliceBadges = const <String, String>{},
  });

  final List<ReadingDoc> books;
  final ValueChanged<ReadingDoc> onOpen;
  final ValueChanged<ReadingDoc> onLongPress;
  final bool audioBadge;
  final String Function(ReadingDoc doc)? badgeFor;

  /// docId → `12/48`; wins over level / 有声 badges.
  final Map<String, String> sliceBadges;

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
          final bool audio =
              audioBadge && readingDocHasAudiobook(doc.id);
          return _PosterCard(
            title: doc.displayTitle,
            badge: sliceBadges[doc.id] ??
                badgeFor?.call(doc) ??
                (audio
                    ? kReadingAudiobookBadge
                    : (doc.level.isEmpty ? '书' : doc.level)),
            accessTier: readingResourceTier(
              docId: doc.id,
              sourceType: doc.sourceType.name,
              sourceLabel: doc.sourceLabel,
            ),
            cover: ReadingBookCover(
              title: doc.displayTitle,
              level: doc.level,
              coverUrl: doc.coverUrl.trim().isNotEmpty
                  ? doc.coverUrl
                  : featuredReadingCoverRelativeForTitle(doc.title) ??
                      featuredReadingCoverRelativeForTitle(doc.titleZh) ??
                      '',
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
          final bool audio = readingDocHasAudiobook(entry.id) ||
              readingDocHasAudiobook(entry.stableDocId) ||
              entry.level == '有声';
          return _PosterCard(
            title: entry.displayTitle,
            badge: audio
                ? kReadingAudiobookBadge
                : (entry.level.isEmpty ? badge : entry.level),
            accessTier: readingResourceTier(
              docId: entry.stableDocId.isNotEmpty ? entry.stableDocId : entry.id,
            ),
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
    this.accessTier,
  });

  final String title;
  final String badge;
  final Widget cover;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool busy;
  final ResourceAccessTier? accessTier;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 118,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          borderRadius: BorderRadius.circular(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                // Leave room for the standing-book cast shadow (no hard clip).
                child: Padding(
                  padding: const EdgeInsets.only(right: 8, bottom: 4),
                  child: Stack(
                    clipBehavior: Clip.none,
                    fit: StackFit.expand,
                    children: <Widget>[
                      cover,
                      Positioned(
                        left: 8,
                        top: 6,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: badge == kReadingAudiobookBadge
                                ? AppDesignTokens.primaryBlueDark
                                : AppDesignTokens.brandGreenDark,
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
                      if (accessTier != null)
                        Positioned(
                          right: 6,
                          bottom: 6,
                          child: AccessTierBadge(
                            tier: accessTier!,
                            compact: true,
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
