import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../navigation/presentation/navigation_destination.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';
import '../../sync/data/acquire_api_client.dart';
import '../data/tapbook_catalog_cache.dart';
import '../data/tapbook_progress_store.dart';
import '../domain/tap_picture_book.dart';
import 'reading_book_cover.dart';
import 'tap_picture_book_reader_screen.dart';

class TapPictureBookShelfScreen extends ConsumerStatefulWidget {
  const TapPictureBookShelfScreen({
    this.asModule = false,
    this.kind = 'picture',
    super.key,
  });

  final bool asModule;

  /// `picture` = 绘本（排除杂志）；`magazine` = 杂志（仅 mag / category=magazine）。
  final String kind;

  bool get isMagazineShelf => kind == 'magazine';

  @override
  ConsumerState<TapPictureBookShelfScreen> createState() =>
      _TapPictureBookShelfScreenState();
}

class _TapPictureBookShelfScreenState
    extends ConsumerState<TapPictureBookShelfScreen> {
  static const String _allSeriesId = 'all';
  static const String _scienceSeriesId = 'science';
  static const String _razSeriesId = 'raz';

  List<Map<String, dynamic>> _books = const <Map<String, dynamic>>[];
  String _selectedSeriesId = _razSeriesId;
  String? _selectedCategory;
  String? _selectedRazLevel;
  String? _lastBookId;
  int _lastPage = 0;
  String? _error;
  bool _loading = true;
  bool _refreshing = false;
  Timer? _autoRetryTimer;
  int _autoRetryTick = 0;

  @override
  void initState() {
    super.initState();
    if (widget.isMagazineShelf) {
      _selectedSeriesId = _allSeriesId;
    }
    unawaited(_bootstrap());
  }

  @override
  void dispose() {
    _autoRetryTimer?.cancel();
    super.dispose();
  }

  void _scheduleAutoRetryIfNeeded() {
    _autoRetryTimer?.cancel();
    if (!mounted || _books.isNotEmpty || _error == null || _loading) {
      return;
    }
    // Keep trying while the shelf is open so recovery does not require a
    // cold restart once ECS/API comes back.
    _autoRetryTimer = Timer(const Duration(seconds: 12), () {
      if (!mounted || _books.isNotEmpty || _loading || _refreshing) return;
      _autoRetryTick += 1;
      unawaited(_load(showSpinner: false));
    });
  }

  /// 目录整包约 1MB（1600 本）。缓存还新鲜时不再请求，避免每次进书架都
  /// 走一遍完整下载 + 解析；超过该窗口、下拉刷新或自动重试仍会拉取。
  static const Duration _catalogFreshFor = Duration(minutes: 10);

  Future<void> _bootstrap() async {
    final List<Object?> warmed = await Future.wait<Object?>(<Future<Object?>>[
      TapbookCatalogCache.read(),
      TapbookProgressStore.read(),
      TapbookCatalogCache.savedAt(),
    ]);
    if (!mounted) return;
    final List<Map<String, dynamic>> cached =
        warmed[0]! as List<Map<String, dynamic>>;
    final TapbookProgress progress = warmed[1]! as TapbookProgress;
    final DateTime? savedAt = warmed[2] as DateTime?;
    if (cached.isNotEmpty) {
      _applyBooks(cached, progress: progress, clearError: true);
      final bool fresh =
          savedAt != null &&
          DateTime.now().difference(savedAt) < _catalogFreshFor;
      if (fresh) {
        return;
      }
    } else {
      setState(() {
        _lastBookId = progress.bookId;
        _lastPage = progress.pageIndex;
      });
    }
    await _load(showSpinner: cached.isEmpty);
  }

  void _applyBooks(
    List<Map<String, dynamic>> rows, {
    TapbookProgress? progress,
    bool clearError = false,
  }) {
    final List<Map<String, dynamic>> filtered = rows
        .where(
          (Map<String, dynamic> row) => widget.isMagazineShelf
              ? _isMagazine(row)
              : !_isMagazine(row),
        )
        .toList(growable: false);
    final bool hasRaz = filtered.any(
      (Map<String, dynamic> row) => _seriesIdFor(row) == _razSeriesId,
    );
    final bool hasScience = filtered.any(
      (Map<String, dynamic> row) => _seriesIdFor(row) == _scienceSeriesId,
    );
    setState(() {
      _books = filtered;
      if (progress != null) {
        _lastBookId = progress.bookId;
        _lastPage = progress.pageIndex;
      }
      if (widget.isMagazineShelf) {
        if (_selectedSeriesId != _allSeriesId &&
            !filtered.any(
              (Map<String, dynamic> row) =>
                  _seriesIdFor(row) == _selectedSeriesId,
            )) {
          _selectedSeriesId = _allSeriesId;
        }
      } else if (_selectedSeriesId == _razSeriesId && !hasRaz) {
        _selectedSeriesId = hasScience ? _scienceSeriesId : _allSeriesId;
      } else if (_selectedSeriesId == _scienceSeriesId && !hasScience) {
        _selectedSeriesId = hasRaz ? _razSeriesId : _allSeriesId;
      }
      _loading = false;
      _refreshing = false;
      if (clearError) {
        _error = null;
      }
    });
  }

  Future<void> _load({bool showSpinner = true}) async {
    if (showSpinner && _books.isEmpty) {
      setState(() {
        _loading = true;
        _error = null;
      });
    } else {
      setState(() {
        _refreshing = true;
        // Keep the empty-shelf error visible during background auto-retry so
        // the UI does not briefly flip to「暂无点读绘本」.
        if (_books.isNotEmpty) {
          _error = null;
        }
      });
    }
    try {
      final List<Map<String, dynamic>> rows = await ref
          .read(acquireApiClientProvider)
          .listReadingTapbooks();
      final TapbookProgress progress = await TapbookProgressStore.read();
      if (!mounted) return;
      // Await so a successful first load survives an immediate process kill.
      await TapbookCatalogCache.write(rows);
      if (!mounted) return;
      _autoRetryTimer?.cancel();
      _applyBooks(rows, progress: progress, clearError: true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _refreshing = false;
        // Keep cached shelf visible; only hard-fail when nothing to show.
        if (_books.isEmpty) {
          _error = widget.isMagazineShelf
              ? '杂志目录加载较慢或暂不可用，请稍后重试'
              : '绘本目录加载较慢或暂不可用，请稍后重试';
        } else {
          _error = null;
        }
      });
      _scheduleAutoRetryIfNeeded();
    }
  }

  Future<void> _open(String bookId) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TapPictureBookReaderScreen(bookId: bookId),
      ),
    );
    if (!mounted) return;
    final TapbookProgress progress = await TapbookProgressStore.read();
    if (!mounted) return;
    setState(() {
      _lastBookId = progress.bookId;
      _lastPage = progress.pageIndex;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.asModule) {
      return PadScaffold(
        currentDestination: AppNavDestination.tapReading,
        showContinueLearning: false,
        topBar: PadTopBar(
          title: widget.isMagazineShelf ? '杂志' : '绘本',
          description: widget.isMagazineShelf
              ? '国家地理等英文杂志 · ${_books.isEmpty ? '加载中' : '${_books.length} 本'}'
              : '互动点读与跟读 · ${_books.isEmpty ? '加载中' : '${_books.length} 本'}',
          leading: padSidebarRevealLeading(ref),
          actions: <Widget>[
            IconButton(
              tooltip: '按系列选书',
              icon: const Icon(Icons.grid_view_rounded),
              color: AppDesignTokens.textSecondary,
              onPressed: _books.isEmpty
                  ? null
                  : () => _openSeriesPicker(_catalogGroups()),
            ),
          ],
        ),
        body: _buildBody(),
      );
    }
    return Scaffold(
      backgroundColor: AppDesignTokens.softWhite,
      appBar: AppBar(
        backgroundColor: AppDesignTokens.softWhite,
        foregroundColor: AppDesignTokens.textPrimary,
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              widget.isMagazineShelf ? '杂志' : '绘本',
              style: TextStyle(
                color: AppDesignTokens.textPrimary,
                fontWeight: FontWeight.w800,
                fontSize: 18,
              ),
            ),
            Text(
              widget.isMagazineShelf ? '国家地理等英文杂志' : '互动点读与跟读',
              style: TextStyle(
                color: AppDesignTokens.textSecondary,
                fontWeight: FontWeight.w600,
                fontSize: 12,
              ),
            ),
          ],
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.pop(),
        ),
        actions: <Widget>[
          IconButton(
            tooltip: '按系列选书',
            icon: const Icon(Icons.grid_view_rounded),
            onPressed: () => _openSeriesPicker(_catalogGroups()),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const CircularProgressIndicator(color: AppDesignTokens.brandGreen),
            const SizedBox(height: 16),
            Text(
              widget.isMagazineShelf ? '正在加载杂志书架…' : '正在加载绘本书架…',
              style: TextStyle(color: AppDesignTokens.textSecondary),
            ),
          ],
        ),
      );
    }
    if (_error != null && _books.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                Icons.cloud_off_outlined,
                size: 36,
                color: AppDesignTokens.textSecondary,
              ),
              const SizedBox(height: 12),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: TextStyle(color: AppDesignTokens.textSecondary),
              ),
              const SizedBox(height: 8),
              Text(
                _refreshing
                    ? '正在自动重试…'
                    : (_autoRetryTick > 0
                          ? '已自动重试 $_autoRetryTick 次 · 也可手动刷新'
                          : '将自动重试；也可手动刷新'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppDesignTokens.textSecondary,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _refreshing
                    ? null
                    : () => unawaited(_load(showSpinner: true)),
                style: FilledButton.styleFrom(
                  backgroundColor: AppDesignTokens.brandGreen,
                  foregroundColor: AppDesignTokens.onAccent,
                ),
                child: Text(_refreshing ? '重试中…' : '重试'),
              ),
            ],
          ),
        ),
      );
    }
    if (_books.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            widget.isMagazineShelf
                ? '暂无杂志。请确认 OSS / API 已入库 National Geographic 等杂志后刷新。'
                : '暂无点读绘本。请在本机用 tools/reading/tapbook_* 脚本入库后刷新。',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppDesignTokens.textSecondary),
          ),
        ),
      );
    }
    final List<_TapSeriesGroup> catalog = _catalogGroups();
    return Stack(
      children: <Widget>[
        LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            if (constraints.maxWidth >= 840) {
              return _buildTabletBody(constraints, catalog);
            }
            return _buildPhoneBody(constraints, catalog);
          },
        ),
        if (_refreshing)
          Positioned(
            top: 8,
            right: 16,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: AppDesignTokens.appWhite,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: AppDesignTokens.borderGray),
              ),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                child: SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppDesignTokens.brandGreen,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildPhoneBody(
    BoxConstraints constraints,
    List<_TapSeriesGroup> catalog,
  ) {
    final double availableWidth = constraints.maxWidth - 32;
    final int columns = constraints.maxWidth < 330 ? 1 : 2;
    final double tileWidth = (availableWidth - 12 * (columns - 1)) / columns;
    final _TapSeriesGroup active = _activeGroup(catalog);
    return RefreshIndicator(
      color: AppDesignTokens.brandGreen,
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: <Widget>[
          _buildSeriesStrip(catalog),
          if (active.id == _scienceSeriesId) ...<Widget>[
            const SizedBox(height: 8),
            _buildCategoryStrip(active),
          ],
          if (active.id == _razSeriesId && _selectedRazLevel != null) ...<Widget>[
            const SizedBox(height: 8),
            _buildRazLevelStrip(active),
          ],
          const SizedBox(height: 12),
          if (!(active.id == _razSeriesId && _selectedRazLevel == null))
            _buildContinueCard(active),
          if (!(active.id == _razSeriesId && _selectedRazLevel == null))
            const SizedBox(height: 18),
          ..._buildSections(active, catalog, tileWidth),
          Text(
            '已入库 ${_books.length} 本 · 下拉刷新',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppDesignTokens.textSecondary,
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTabletBody(
    BoxConstraints constraints,
    List<_TapSeriesGroup> catalog,
  ) {
    final _TapSeriesGroup active = _activeGroup(catalog);
    final double mainWidth = constraints.maxWidth - 248;
    final double availableWidth = mainWidth - 32;
    final double tileWidth = (availableWidth - 12 * 2) / 3;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Container(
          width: 220,
          margin: const EdgeInsets.fromLTRB(16, 4, 0, 16),
          decoration: BoxDecoration(
            color: AppDesignTokens.appWhite,
            borderRadius: BorderRadius.circular(22),
          ),
          child: _buildSeriesRail(catalog),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: RefreshIndicator(
            color: AppDesignTokens.brandGreen,
            onRefresh: _load,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(8, 4, 16, 24),
              children: <Widget>[
                _buildTabletHeader(active),
                if (active.id == _scienceSeriesId) ...<Widget>[
                  _buildCategoryStrip(active),
                  const SizedBox(height: 12),
                ],
                if (active.id == _razSeriesId &&
                    _selectedRazLevel != null) ...<Widget>[
                  _buildRazLevelStrip(active),
                  const SizedBox(height: 12),
                ],
                if (!(active.id == _razSeriesId && _selectedRazLevel == null))
                  _buildContinueCard(active),
                ..._buildSections(
                  active,
                  catalog,
                  tileWidth,
                  showSeriesHeader: false,
                ),
                Text(
                  '已入库 ${_books.length} 本 · 下拉刷新',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppDesignTokens.textSecondary,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTabletHeader(_TapSeriesGroup active) {
    final String title = active.id == _scienceSeriesId
        ? (_selectedCategory ?? '全部主题')
        : (active.id == _razSeriesId
              ? (_selectedRazLevel != null
                    ? 'Level ${_selectedRazLevel!}'
                    : '按级别选书')
              : active.label);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            active.label,
            style: const TextStyle(
              color: AppDesignTokens.brandGreen,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: AppDesignTokens.textPrimary,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                '${active.count} 本',
                style: TextStyle(
                  color: AppDesignTokens.textSecondary,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSeriesStrip(List<_TapSeriesGroup> catalog) {
    final List<_TapSeriesGroup> items = <_TapSeriesGroup>[
      _TapSeriesGroup(
        id: _allSeriesId,
        label: '全部',
        books: _books,
        accent: AppDesignTokens.brandGreen,
      ),
      ...catalog,
    ];
    return SizedBox(
      height: 36,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (BuildContext context, int index) {
          final _TapSeriesGroup item = items[index];
          return _buildFilterChip(
            label: item.label,
            count: item.count > 0 ? item.count : null,
            selected: item.id == _selectedSeriesId,
            onTap: () => _selectSeries(item.id),
          );
        },
      ),
    );
  }

  Widget _buildCategoryStrip(_TapSeriesGroup active) {
    return SizedBox(
      height: 32,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: active.categories.length + 1,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (BuildContext context, int index) {
          if (index == 0) {
            return _buildFilterChip(
              label: '全部主题',
              count: active.count,
              selected: _selectedCategory == null,
              compact: true,
              onTap: () => setState(() => _selectedCategory = null),
            );
          }
          final _TapCategoryGroup category = active.categories[index - 1];
          return _buildFilterChip(
            label: category.label,
            count: category.books.length,
            selected: _selectedCategory == category.label,
            compact: true,
            onTap: () => setState(() => _selectedCategory = category.label),
          );
        },
      ),
    );
  }

  /// Breadcrumb strip while inside a RAZ level folder.
  Widget _buildRazLevelStrip(_TapSeriesGroup active) {
    final List<_TapLevelGroup> levels = active.levels;
    if (levels.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 32,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: levels.length + 1,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (BuildContext context, int index) {
          if (index == 0) {
            return _buildFilterChip(
              label: '级别文件夹',
              count: active.count,
              selected: false,
              compact: true,
              onTap: () => setState(() => _selectedRazLevel = null),
            );
          }
          final _TapLevelGroup level = levels[index - 1];
          return _buildFilterChip(
            label: level.label,
            count: level.books.length,
            selected: _selectedRazLevel == level.label,
            compact: true,
            onTap: () => setState(() => _selectedRazLevel = level.label),
          );
        },
      ),
    );
  }

  Widget _buildFilterChip({
    required String label,
    required int? count,
    required bool selected,
    required VoidCallback onTap,
    bool compact = false,
  }) {
    return Material(
      color: selected ? AppDesignTokens.brandGreen : AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(999),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 12 : 14,
            vertical: compact ? 7 : 9,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                label,
                style: TextStyle(
                  color: selected
                      ? Colors.white
                      : AppDesignTokens.textSecondary,
                  fontSize: compact ? 11 : 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (count != null) ...<Widget>[
                const SizedBox(width: 6),
                Text(
                  '$count',
                  style: TextStyle(
                    color: selected
                        ? Colors.white
                        : AppDesignTokens.textSecondary,
                    fontSize: compact ? 10 : 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSeriesRail(List<_TapSeriesGroup> catalog) {
    final List<_TapSeriesGroup> items = <_TapSeriesGroup>[
      _TapSeriesGroup(
        id: _allSeriesId,
        label: '全部系列',
        books: _books,
        accent: AppDesignTokens.brandGreen,
      ),
      ...catalog,
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 16, 12, 16),
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
          child: Text(
            '系列',
            style: TextStyle(
              color: AppDesignTokens.textSecondary,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        for (final _TapSeriesGroup item in items)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Material(
              color: item.id == _selectedSeriesId
                  ? AppDesignTokens.brandGreen
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => _selectSeries(item.id),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 11,
                  ),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          item.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: item.id == _selectedSeriesId
                                ? Colors.white
                                : AppDesignTokens.textPrimary,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Text(
                        item.count > 0 ? '${item.count}' : '—',
                        style: TextStyle(
                          color: item.id == _selectedSeriesId
                              ? Colors.white
                              : AppDesignTokens.textSecondary,
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        const SizedBox(height: 8),
        Divider(color: AppDesignTokens.borderGray, height: 18),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
          child: Text(
            '已入库 ${_books.length} 本',
            style: TextStyle(
              color: AppDesignTokens.textSecondary,
              fontSize: 10,
            ),
          ),
        ),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            minHeight: 5,
            value: _books.isEmpty ? 0 : 0.8,
            backgroundColor: AppDesignTokens.softGray,
            color: AppDesignTokens.brandGreen,
          ),
        ),
      ],
    );
  }

  Widget _buildContinueCard(_TapSeriesGroup active) {
    final Map<String, dynamic>? book = _continueBook(active);
    if (book == null) return const SizedBox.shrink();
    final String bookId = _bookId(book);
    final String title = _bookTitle(book);
    final String cover = _coverUrl(book);
    final int pages = _pageCount(book);
    final int page = pages <= 0 ? 0 : _lastPage.clamp(0, pages - 1);
    final bool hasProgress = _lastBookId == bookId;
    final String seriesId = _seriesIdFor(book);
    final String seriesLabel = seriesId == _scienceSeriesId
        ? _categoryFor(book)
        : _labelForSeriesId(seriesId);
    return Material(
      color: AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: bookId.isEmpty ? null : () => _open(bookId),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: <Widget>[
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: cover.isNotEmpty
                    ? Image.network(
                        cover,
                        width: 52,
                        height: 74,
                        // 缩略图按显示尺寸解码：整页图 ~1111x1717，直接解一张
                        // 就是 7MB+ 位图，几十张卡片足以把书架拖到卡顿。
                        cacheWidth: 160,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => _coverFallback(52, 74),
                      )
                    : _coverFallback(52, 74),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      hasProgress ? '继续上次' : '今日推荐',
                      style: const TextStyle(
                        color: AppDesignTokens.brandGreen,
                        fontSize: 9,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppDesignTokens.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      <String>[
                        seriesLabel,
                        if (pages > 0) '$pages 页',
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppDesignTokens.textSecondary,
                        fontSize: 10,
                      ),
                    ),
                    if (hasProgress && pages > 0) ...<Widget>[
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: LinearProgressIndicator(
                          minHeight: 5,
                          value: (page + 1) / pages,
                          backgroundColor: AppDesignTokens.softGray,
                          color: AppDesignTokens.brandGreen,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '上次读到第 ${page + 1} 页',
                        style: TextStyle(
                          color: AppDesignTokens.textSecondary,
                          fontSize: 9,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                hasProgress ? '继续 >' : '开始 >',
                style: const TextStyle(
                  color: AppDesignTokens.brandGreen,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildSections(
    _TapSeriesGroup active,
    List<_TapSeriesGroup> catalog,
    double tileWidth, {
    bool showSeriesHeader = true,
  }) {
    if (active.books.isEmpty) {
      return <Widget>[_buildEmptySeries(active)];
    }
    if (active.id == _allSeriesId) {
      return <Widget>[
        for (final _TapSeriesGroup group in catalog)
          if (group.books.isNotEmpty)
            ..._buildSection(
              title: group.label,
              books: group.books,
              tileWidth: tileWidth,
            ),
      ];
    }
    if (active.id == _scienceSeriesId) {
      if (_selectedCategory != null) {
        final List<Map<String, dynamic>> books = active.books.where((
          Map<String, dynamic> book,
        ) {
          return _categoryFor(book) == _selectedCategory;
        }).toList();
        return _buildSection(
          title: _selectedCategory!,
          books: books,
          tileWidth: tileWidth,
        );
      }
      return <Widget>[
        for (final _TapCategoryGroup category in active.categories)
          ..._buildSection(
            title: category.label,
            books: category.books,
            tileWidth: tileWidth,
            category: category.label,
          ),
      ];
    }
    if (active.id == _razSeriesId) {
      if (_selectedRazLevel != null) {
        final List<Map<String, dynamic>> books = active.books.where((
          Map<String, dynamic> book,
        ) {
          return TapRazLevels.display(TapRazLevels.levelOfRow(book)) ==
              _selectedRazLevel;
        }).toList();
        return _buildSection(
          title: 'Level $_selectedRazLevel',
          books: books,
          tileWidth: tileWidth,
        );
      }
      return <Widget>[_buildRazLevelFolderGrid(active, tileWidth)];
    }
    return _buildSection(
      title: showSeriesHeader
          ? active.label
          : (widget.isMagazineShelf ? '全部杂志' : '全部绘本'),
      books: active.books,
      tileWidth: tileWidth,
    );
  }

  Widget _buildRazLevelFolderGrid(_TapSeriesGroup active, double tileWidth) {
    final List<_TapLevelGroup> levels = active.levels;
    if (levels.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 48),
        child: Text(
          '暂无 RAZ 级别数据',
          textAlign: TextAlign.center,
          style: TextStyle(color: AppDesignTokens.textSecondary, fontSize: 13),
        ),
      );
    }
    // Folder cards are taller (cover + label); derive height from width.
    final double folderWidth = tileWidth;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(0, 0, 0, 12),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  '级别文件夹',
                  style: TextStyle(
                    color: AppDesignTokens.textPrimary,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                '${levels.length} 级 · ${active.count} 本',
                style: TextStyle(
                  color: AppDesignTokens.textSecondary,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
        Wrap(
          spacing: 12,
          runSpacing: 14,
          children: <Widget>[
            for (final _TapLevelGroup level in levels)
              SizedBox(
                width: folderWidth,
                child: _buildRazLevelFolder(level),
              ),
          ],
        ),
        const SizedBox(height: 24),
      ],
    );
  }

  Widget _buildRazLevelFolder(_TapLevelGroup level) {
    final String cover = level.books
        .map(_coverUrl)
        .firstWhere((String url) => url.isNotEmpty, orElse: () => '');
    final List<String> stack = level.books
        .map(_coverUrl)
        .where((String url) => url.isNotEmpty)
        .take(3)
        .toList();
    return Material(
      color: AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => setState(() => _selectedRazLevel = level.label),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            AspectRatio(
              aspectRatio: 1.15,
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  if (cover.isNotEmpty)
                    Image.network(
                      cover,
                      cacheWidth: 480,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => _coverFallback(),
                    )
                  else
                    _coverFallback(),
                  Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: <Color>[
                          Colors.black.withValues(alpha: 0.05),
                          Colors.black.withValues(alpha: 0.55),
                        ],
                      ),
                    ),
                  ),
                  if (stack.length > 1)
                    Positioned(
                      right: 8,
                      top: 8,
                      child: Row(
                        children: <Widget>[
                          for (int i = 1; i < stack.length; i++)
                            Padding(
                              padding: const EdgeInsets.only(left: 4),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: Image.network(
                                  stack[i],
                                  width: 28,
                                  height: 36,
                                  cacheWidth: 96,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) =>
                                      const SizedBox.shrink(),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  Positioned(
                    left: 10,
                    bottom: 10,
                    right: 10,
                    child: Row(
                      children: <Widget>[
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: AppDesignTokens.brandGreen,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            'Level ${level.label}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const Spacer(),
                        Icon(
                          Icons.folder_open_rounded,
                          color: Colors.white.withValues(alpha: 0.92),
                          size: 20,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Level ${level.label}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppDesignTokens.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${level.books.length} 本绘本 · 点进文件夹',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppDesignTokens.textSecondary,
                      fontSize: 10,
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

  List<Widget> _buildSection({
    required String title,
    required List<Map<String, dynamic>> books,
    required double tileWidth,
    String? category,
    String? razLevel,
  }) {
    return <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(0, 0, 0, 10),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  color: AppDesignTokens.textPrimary,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Text(
              '${books.length} 本',
              style: TextStyle(
                color: AppDesignTokens.textSecondary,
                fontSize: 11,
              ),
            ),
            if (category != null && _selectedCategory == null) ...<Widget>[
              const SizedBox(width: 10),
              InkWell(
                onTap: () => setState(() => _selectedCategory = category),
                child: const Text(
                  '只看这栏 >',
                  style: TextStyle(
                    color: AppDesignTokens.brandGreen,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
            if (razLevel != null && _selectedRazLevel == null) ...<Widget>[
              const SizedBox(width: 10),
              InkWell(
                onTap: () => setState(() => _selectedRazLevel = razLevel),
                child: const Text(
                  '只看这级 >',
                  style: TextStyle(
                    color: AppDesignTokens.brandGreen,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      Wrap(
        spacing: 12,
        runSpacing: 12,
        children: <Widget>[
          for (final Map<String, dynamic> book in books)
            SizedBox(width: tileWidth, child: _buildBook(book)),
        ],
      ),
      const SizedBox(height: 24),
    ];
  }

  Widget _buildEmptySeries(_TapSeriesGroup active) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 56, horizontal: 24),
      child: Column(
        children: <Widget>[
          Icon(
            Icons.auto_stories_outlined,
            size: 36,
            color: AppDesignTokens.textSecondary,
          ),
          const SizedBox(height: 12),
          Text(
            widget.isMagazineShelf
                ? '「${active.label}」还没有杂志'
                : '「${active.label}」还没有绘本',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppDesignTokens.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '把该系列书目导入后，会自动出现在这里。',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppDesignTokens.textSecondary,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 18),
          OutlinedButton(
            onPressed: () => _selectSeries(_scienceSeriesId),
            child: const Text('去看科普系列'),
          ),
        ],
      ),
    );
  }

  Widget _buildBook(Map<String, dynamic> row) {
    final String bookId = _bookId(row);
    final String title = _bookTitle(row);
    final String cover = _coverUrl(row);
    final String level = TapRazLevels.display(TapRazLevels.levelOfRow(row));
    final int pages = _pageCount(row);
    final String seriesId = _seriesIdFor(row);
    final String metaLabel = seriesId == _scienceSeriesId
        ? _categoryFor(row)
        : _labelForSeriesId(seriesId);
    return Material(
      color: AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: bookId.isEmpty ? null : () => _open(bookId),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            AspectRatio(
              aspectRatio: 0.85,
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
                    child: ReadingBookCover(
                      title: title,
                      level: level,
                      coverUrl: cover,
                    ),
                  ),
                  if (level.isNotEmpty)
                    Positioned(
                      left: 14,
                      top: 14,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Text(
                          level,
                          style: const TextStyle(
                            color: AppDesignTokens.brandGreen,
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  SizedBox(
                    height: 38,
                    child: Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppDesignTokens.textPrimary,
                        fontSize: 13,
                        height: 1.35,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    pages > 0 ? '$metaLabel · $pages 页' : metaLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppDesignTokens.textSecondary,
                      fontSize: 9,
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

  Widget _coverFallback([double width = double.infinity, double height = 100]) {
    return Container(
      width: width,
      height: height,
      color: AppDesignTokens.softGray,
      alignment: Alignment.center,
      child: Icon(
        Icons.menu_book_outlined,
        color: AppDesignTokens.textSecondary,
      ),
    );
  }

  Future<void> _openSeriesPicker(List<_TapSeriesGroup> catalog) async {
    final String? selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) {
        return FractionallySizedBox(
          heightFactor: 0.86,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: AppDesignTokens.softWhite,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(24),
                  ),
                ),
                child: SafeArea(
                  top: false,
                  child: Column(
                    children: <Widget>[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
                        child: Row(
                          children: <Widget>[
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    '按系列选书',
                                    style: TextStyle(
                                      color: AppDesignTokens.textPrimary,
                                      fontSize: 22,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${catalog.length} 个系列 · ${_books.length} 本',
                                    style: TextStyle(
                                      color: AppDesignTokens.textSecondary,
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.close),
                              color: AppDesignTokens.textSecondary,
                              onPressed: () => Navigator.of(sheetContext).pop(),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: GridView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 2,
                                crossAxisSpacing: 12,
                                mainAxisSpacing: 12,
                                childAspectRatio: 171 / 152,
                              ),
                          itemCount: catalog.length,
                          itemBuilder: (BuildContext context, int index) {
                            final _TapSeriesGroup series = catalog[index];
                            return _buildSeriesCard(
                              series,
                              selected: series.id == _selectedSeriesId,
                              onTap: () =>
                                  Navigator.of(sheetContext).pop(series.id),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
    if (selected != null && mounted) {
      _selectSeries(selected);
    }
  }

  Widget _buildSeriesCard(
    _TapSeriesGroup series, {
    required bool selected,
    required VoidCallback onTap,
  }) {
    final Color tint = Color.alphaBlend(
      series.accent.withValues(alpha: 0.14),
      AppDesignTokens.appWhite,
    );
    final bool available = series.books.isNotEmpty;
    final List<String> covers = series.books
        .map(_coverUrl)
        .where((String url) => url.isNotEmpty)
        .take(3)
        .toList();
    return Material(
      color: tint,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: series.accent,
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      series.label.characters.first,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          series.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppDesignTokens.textPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          available ? '${series.count} 本 · 已接入' : '待接入',
                          style: TextStyle(
                            color: AppDesignTokens.textSecondary,
                            fontSize: 9,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (selected)
                    Icon(Icons.check_circle, color: series.accent, size: 16),
                ],
              ),
              const Spacer(),
              SizedBox(
                height: 56,
                child: Row(
                  children: <Widget>[
                    if (covers.isNotEmpty)
                      for (int i = 0; i < covers.length; i++)
                        Padding(
                          padding: const EdgeInsets.only(right: 10),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Image.network(
                              covers[i],
                              width: 44,
                              height: 56,
                              cacheWidth: 144,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) =>
                                  _seriesSpine(series, i),
                            ),
                          ),
                        )
                    else
                      for (int i = 0; i < 3; i++)
                        Padding(
                          padding: const EdgeInsets.only(right: 10),
                          child: _seriesSpine(series, i),
                        ),
                    const Spacer(),
                    Text(
                      '>',
                      style: TextStyle(
                        color: series.accent,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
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

  Widget _seriesSpine(_TapSeriesGroup series, int index) {
    const Map<String, List<String>> marks = <String, List<String>>{
      'science': <String>['科', '02', '03'],
      'book-dash': <String>['BD', '02', '03'],
      'raz': <String>['RAZ', '02', '03'],
      'oxford': <String>['ORT', '02', '03'],
      'liao': <String>['廖', '02', '03'],
      'heinemann': <String>['HM', '02', '03'],
    };
    final List<String> labels =
        marks[series.id] ?? <String>[series.label.characters.first, '02', '03'];
    return Container(
      width: 44,
      height: 56,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: series.accent,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        labels[index.clamp(0, labels.length - 1)],
        style: const TextStyle(
          color: Colors.white,
          fontSize: 10,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  void _selectSeries(String id) {
    setState(() {
      _selectedSeriesId = id;
      _selectedCategory = null;
      _selectedRazLevel = null;
    });
  }

  _TapSeriesGroup _activeGroup(List<_TapSeriesGroup> catalog) {
    if (_selectedSeriesId == _allSeriesId) {
      return _TapSeriesGroup(
        id: _allSeriesId,
        label: '全部系列',
        books: _books,
        accent: AppDesignTokens.brandGreen,
      );
    }
    for (final _TapSeriesGroup group in catalog) {
      if (group.id == _selectedSeriesId) return group;
    }
    return catalog.isEmpty
        ? const _TapSeriesGroup(
            id: _scienceSeriesId,
            label: '科普系列',
            books: <Map<String, dynamic>>[],
            accent: AppDesignTokens.brandGreen,
          )
        : catalog.first;
  }

  List<_TapSeriesGroup> _catalogGroups() {
    final List<_TapSeriesGroup> actual = _rawGroups();
    if (widget.isMagazineShelf) {
      actual.sort(
        (_TapSeriesGroup a, _TapSeriesGroup b) => b.count.compareTo(a.count),
      );
      return actual;
    }
    final List<_TapSeriesGroup> ordered = <_TapSeriesGroup>[];
    for (final String id in const <String>[
      _razSeriesId,
      _scienceSeriesId,
      'book-dash',
      'oxford',
      'liao',
      'heinemann',
    ]) {
      ordered.add(
        actual.firstWhere(
          (_TapSeriesGroup group) => group.id == id,
          orElse: () => _TapSeriesGroup(
            id: id,
            label: _labelForSeriesId(id),
            books: const <Map<String, dynamic>>[],
            accent: _accentForSeriesId(id),
          ),
        ),
      );
    }
    for (final _TapSeriesGroup group in actual) {
      if (!ordered.any((_TapSeriesGroup item) => item.id == group.id)) {
        ordered.add(group);
      }
    }
    return ordered;
  }

  List<_TapSeriesGroup> _rawGroups() {
    final Map<String, List<Map<String, dynamic>>> bySeries =
        <String, List<Map<String, dynamic>>>{};
    for (final Map<String, dynamic> book in _books) {
      final String id = _seriesIdFor(book);
      (bySeries[id] ??= <Map<String, dynamic>>[]).add(book);
    }
    return <_TapSeriesGroup>[
      for (final MapEntry<String, List<Map<String, dynamic>>> entry
          in bySeries.entries)
        _TapSeriesGroup(
          id: entry.key,
          label: _labelForSeriesId(entry.key),
          books: entry.value,
          accent: _accentForSeriesId(entry.key),
          categories: entry.key == _scienceSeriesId
              ? _buildCategories(entry.value)
              : const <_TapCategoryGroup>[],
          levels: entry.key == _razSeriesId
              ? _buildRazLevels(entry.value)
              : const <_TapLevelGroup>[],
        ),
    ];
  }

  List<_TapLevelGroup> _buildRazLevels(List<Map<String, dynamic>> books) {
    final Map<String, List<Map<String, dynamic>>> byLevel =
        <String, List<Map<String, dynamic>>>{};
    for (final Map<String, dynamic> book in books) {
      final String label =
          TapRazLevels.display(TapRazLevels.levelOfRow(book));
      if (label.isEmpty) continue;
      (byLevel[label] ??= <Map<String, dynamic>>[]).add(book);
    }
    final List<String> ordered = TapRazLevels.sortedUnique(byLevel.keys);
    return <_TapLevelGroup>[
      for (final String label in ordered)
        _TapLevelGroup(label: label, books: byLevel[label]!),
    ];
  }

  List<_TapCategoryGroup> _buildCategories(List<Map<String, dynamic>> books) {
    final Map<String, List<Map<String, dynamic>>> byCategory =
        <String, List<Map<String, dynamic>>>{};
    for (final Map<String, dynamic> book in books) {
      final String category = _categoryFor(book);
      (byCategory[category] ??= <Map<String, dynamic>>[]).add(book);
    }
    const List<String> order = <String>[
      '自然与天气',
      '植物与生长',
      '人体与健康',
      '动物与生命',
      '交通与日常科学',
      '环境与生态',
    ];
    final List<_TapCategoryGroup> result = <_TapCategoryGroup>[
      for (final String label in order)
        if (byCategory[label] != null)
          _TapCategoryGroup(label: label, books: byCategory[label]!),
    ];
    for (final MapEntry<String, List<Map<String, dynamic>>> entry
        in byCategory.entries) {
      if (!order.contains(entry.key)) {
        result.add(_TapCategoryGroup(label: entry.key, books: entry.value));
      }
    }
    return result;
  }

  Map<String, dynamic>? _continueBook(_TapSeriesGroup active) {
    if (_books.isEmpty || active.books.isEmpty) return null;
    if (_lastBookId != null) {
      for (final Map<String, dynamic> book in _books) {
        if (_bookId(book) == _lastBookId) return book;
      }
    }
    if (active.books.isNotEmpty) return active.books.first;
    return _books.first;
  }

  static String _bookId(Map<String, dynamic> row) =>
      '${row['book_id'] ?? ''}'.trim();

  static String _bookTitle(Map<String, dynamic> row) {
    final String id = _bookId(row);
    return '${row['title'] ?? id}'.trim();
  }

  static String _coverUrl(Map<String, dynamic> row) =>
      '${row['cover_url'] ?? ''}'.trim();

  static int _pageCount(Map<String, dynamic> row) =>
      (row['page_count'] as num?)?.toInt() ?? 0;

  static bool _isMagazine(Map<String, dynamic> row) {
    final String id = _bookId(row);
    final String category = '${row['category'] ?? ''}'.trim().toLowerCase();
    if (id.startsWith('mag-')) return true;
    if (category == 'magazine' ||
        category.contains('杂志') ||
        category.contains('magazine')) {
      return true;
    }
    return false;
  }

  static String _seriesIdFor(Map<String, dynamic> row) {
    final String id = _bookId(row);
    final String series = '${row['series'] ?? ''}'.trim();
    final String lower = series.toLowerCase();
    if (_isMagazine(row)) {
      if (series.isEmpty) return 'magazine';
      return 'raw:$series';
    }
    if (id.startsWith('tap-science-') || series.startsWith('100天科普')) {
      return _scienceSeriesId;
    }
    if (lower == 'book-dash' || lower.contains('book dash')) {
      return 'book-dash';
    }
    if (lower.contains('raz') ||
        id.startsWith('tap-raz-') ||
        id.startsWith('raz-')) {
      return _razSeriesId;
    }
    if (lower.contains('oxford') || lower.contains('牛津')) return 'oxford';
    if (lower.contains('廖彩杏') || lower.contains('liao')) return 'liao';
    if (lower.contains('heinemann') || lower.contains('海尼曼')) {
      return 'heinemann';
    }
    if (series.isEmpty) return 'other';
    return 'raw:$series';
  }

  static String _categoryFor(Map<String, dynamic> row) {
    final String series = '${row['series'] ?? ''}'.trim();
    final List<String> parts = series.split('·');
    if (parts.length > 1) {
      final String category = parts.last.trim();
      if (category.isNotEmpty) return category;
    }
    return '科普';
  }

  static String _labelForSeriesId(String id) {
    switch (id) {
      case _scienceSeriesId:
        return '科普系列';
      case 'book-dash':
        return 'Book Dash';
      case _razSeriesId:
        return 'RAZ 系列';
      case 'oxford':
        return '牛津树系列';
      case 'liao':
        return '廖彩杏书单';
      case 'heinemann':
        return '海尼曼';
      case 'magazine':
        return '英文杂志';
      case 'other':
        return '其他绘本';
      case _allSeriesId:
        return '全部系列';
      default:
        return id.startsWith('raw:') ? id.substring(4) : id;
    }
  }

  static Color _accentForSeriesId(String id) {
    switch (id) {
      case _scienceSeriesId:
        return AppDesignTokens.brandGreen;
      case 'book-dash':
        return const Color(0xFFB07CE8);
      case _razSeriesId:
        return const Color(0xFF4DBAF0);
      case 'oxford':
        return const Color(0xFFF0A24D);
      case 'liao':
        return const Color(0xFFF07C9C);
      case 'heinemann':
        return const Color(0xFF63B47A);
      default:
        return AppDesignTokens.textSecondary;
    }
  }
}

class _TapSeriesGroup {
  const _TapSeriesGroup({
    required this.id,
    required this.label,
    required this.books,
    required this.accent,
    this.categories = const <_TapCategoryGroup>[],
    this.levels = const <_TapLevelGroup>[],
  });

  final String id;
  final String label;
  final List<Map<String, dynamic>> books;
  final Color accent;
  final List<_TapCategoryGroup> categories;
  final List<_TapLevelGroup> levels;

  int get count => books.length;
}

class _TapCategoryGroup {
  const _TapCategoryGroup({required this.label, required this.books});

  final String label;
  final List<Map<String, dynamic>> books;
}

class _TapLevelGroup {
  const _TapLevelGroup({required this.label, required this.books});

  final String label;
  final List<Map<String, dynamic>> books;
}
