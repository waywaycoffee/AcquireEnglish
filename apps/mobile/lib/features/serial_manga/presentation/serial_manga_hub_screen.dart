import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../authentication/presentation/auth_session.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';
import '../../sync/data/acquire_api_client.dart';
import '../../words/domain/syllabus_book.dart';
import '../../words/presentation/syllabus_books_provider.dart';
import '../data/shared_novel_catalog_cache.dart';
import '../domain/shared_vocab_novel.dart';
import 'shared_novel_genre_sheet.dart';
import 'shared_novel_reader_screen.dart';

/// `/serial-manga` — shared vocab novels by genre (book × genre once).
class SerialMangaHubScreen extends ConsumerStatefulWidget {
  const SerialMangaHubScreen({super.key});

  @override
  ConsumerState<SerialMangaHubScreen> createState() =>
      _SerialMangaHubScreenState();
}

class _SerialMangaHubScreenState extends ConsumerState<SerialMangaHubScreen> {
  List<SharedNovelGenreItem> _items = const <SharedNovelGenreItem>[];
  bool _loading = true;
  bool _refreshing = false;
  String? _error;
  Timer? _poll;
  String? _bookId;

  @override
  void initState() {
    super.initState();
    unawaited(_bootstrap());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    final SyllabusBook? book = ref.read(syllabusBooksProvider).activeBook;
    if (book == null) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '请先在词汇页选择一本词书，再来看漫剧小说。';
      });
      return;
    }
    if (!ref.read(authSessionProvider).isLoggedIn) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '请先登录后查看共享漫剧。';
      });
      return;
    }
    _bookId = book.id;
    final List<SharedNovelGenreItem> cached =
        await SharedNovelCatalogCache.read(book.id);
    if (!mounted) return;
    if (cached.isNotEmpty) {
      setState(() {
        _items = cached;
        _loading = false;
        _error = null;
      });
      _schedulePollIfNeeded();
    }
    await _load(showSpinner: cached.isEmpty);
  }

  Future<void> _load({bool showSpinner = true}) async {
    final SyllabusBook? book = ref.read(syllabusBooksProvider).activeBook;
    if (book == null) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _refreshing = false;
        _items = const <SharedNovelGenreItem>[];
        _error = '请先在词汇页选择一本词书，再来看漫剧小说。';
      });
      return;
    }
    if (!ref.read(authSessionProvider).isLoggedIn) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _refreshing = false;
        _error = '请先登录后查看共享漫剧。';
      });
      return;
    }

    bool useSpinner = showSpinner;
    // Active book changed — drop stale grid before hydrate.
    if (_bookId != book.id) {
      _bookId = book.id;
      final List<SharedNovelGenreItem> cached =
          await SharedNovelCatalogCache.read(book.id);
      if (!mounted) return;
      if (cached.isNotEmpty) {
        setState(() {
          _items = cached;
          _loading = false;
          _error = null;
        });
        useSpinner = false;
      } else {
        setState(() {
          _items = const <SharedNovelGenreItem>[];
        });
        useSpinner = true;
      }
    }

    if (useSpinner && _items.isEmpty) {
      setState(() {
        _loading = true;
        _error = null;
      });
    } else {
      setState(() {
        _refreshing = true;
        _error = null;
      });
    }

    try {
      final List<SharedNovelGenreItem> items = await ref
          .read(acquireApiClientProvider)
          .fetchSharedNovelCatalog(bookId: book.id);
      if (!mounted) return;
      if (items.isEmpty) {
        setState(() {
          _loading = false;
          _refreshing = false;
          // Keep cached shelf; only hard-fail when nothing to show.
          if (_items.isEmpty) {
            _error = '暂无题材目录，请稍后刷新';
          }
        });
        return;
      }
      unawaited(SharedNovelCatalogCache.write(book.id, items));
      setState(() {
        _items = items;
        _loading = false;
        _refreshing = false;
        _error = null;
      });
      _schedulePollIfNeeded();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _refreshing = false;
        if (_items.isEmpty) {
          _error = AcquireApiClient.sharedNovelLoadError(error);
        }
      });
    }
  }

  void _schedulePollIfNeeded() {
    _poll?.cancel();
    final bool busy = _items.any((SharedNovelGenreItem i) => i.isGenerating);
    if (!busy) return;
    _poll = Timer(const Duration(seconds: 8), () {
      if (mounted) unawaited(_load(showSpinner: false));
    });
  }

  Future<void> _openGenre(SharedNovelGenreItem item) async {
    final SyllabusBook? book = ref.read(syllabusBooksProvider).activeBook;
    if (book == null) return;
    if (item.canRead) {
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => SharedNovelReaderScreen(
            bookId: book.id,
            genre: item.genre,
            knownChapterCount: item.chapterCount > 0 ? item.chapterCount : null,
            storyTitle: item.title,
          ),
        ),
      );
      if (mounted) unawaited(_load(showSpinner: false));
      return;
    }
    if (item.isGenerating) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('第一章生成中，稍候即可开读')),
      );
      return;
    }
    // missing / failed → enqueue this genre
    final List<SharedNovelGenreItem> result = await ref
        .read(acquireApiClientProvider)
        .enqueueSharedNovels(bookId: book.id, genres: <String>[item.genre]);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result.isEmpty ? '请稍后重试' : '已开始生成「${item.label}」',
        ),
      ),
    );
    await _load(showSpinner: false);
  }

  Future<void> _pickMore() async {
    final SyllabusBook? book = ref.read(syllabusBooksProvider).activeBook;
    if (book == null || !mounted) return;
    await showSharedNovelGenreSheet(context, ref, book: book);
    if (mounted) await _load(showSpinner: false);
  }

  @override
  Widget build(BuildContext context) {
    final SyllabusBook? book = ref.watch(syllabusBooksProvider).activeBook;
    final Color ink = AppDesignTokens.textPrimary;
    final Color muted = AppDesignTokens.textSecondary;
    final Color accent = AppDesignTokens.navAccent;
    final Color card = AppDesignTokens.appWhite;
    final Color border = AppDesignTokens.borderGray;
    final Color glow = const Color(0xFF3DDB7A);

    return PadScaffold(
      currentDestination: AppNavDestination.serialManga,
      showContinueLearning: false,
      topBar: PadTopBar(
        title: 'AI 漫剧小说',
        description: book == null
            ? '词书单词植入 · 全网共享题材'
            : '当前词书「${book.title}」· 一书一题材只生成一次',
        leading: padSidebarRevealLeading(ref),
        actions: <Widget>[
          IconButton(
            tooltip: '选题材',
            onPressed: book == null ? null : () => unawaited(_pickMore()),
            icon: Icon(Icons.playlist_add_rounded, color: accent),
          ),
          IconButton(
            tooltip: '刷新',
            onPressed: (_loading || _refreshing)
                ? null
                : () => unawaited(_load(showSpinner: _items.isEmpty)),
            icon: Icon(Icons.refresh, color: muted),
          ),
        ],
      ),
      body: _buildBody(
        book: book,
        ink: ink,
        muted: muted,
        accent: accent,
        card: card,
        border: border,
        glow: glow,
      ),
    );
  }

  Widget _buildBody({
    required SyllabusBook? book,
    required Color ink,
    required Color muted,
    required Color accent,
    required Color card,
    required Color border,
    required Color glow,
  }) {
    if (_loading && _items.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const CircularProgressIndicator(color: AppDesignTokens.brandGreen),
            const SizedBox(height: 16),
            Text(
              '正在加载漫剧题材…',
              style: TextStyle(color: muted),
            ),
          ],
        ),
      );
    }
    if (_error != null && _items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: TextStyle(color: muted, height: 1.4),
              ),
              const SizedBox(height: 16),
              if (book == null)
                FilledButton(
                  onPressed: () => context.go('/vocab'),
                  style: FilledButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: AppDesignTokens.onAccent,
                  ),
                  child: const Text('去选词书'),
                )
              else if (!ref.read(authSessionProvider).isLoggedIn)
                FilledButton(
                  onPressed: () => context.push('/login'),
                  style: FilledButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: AppDesignTokens.onAccent,
                  ),
                  child: const Text('去登录'),
                )
              else
                FilledButton(
                  onPressed: () => unawaited(_load(showSpinner: true)),
                  style: FilledButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: AppDesignTokens.onAccent,
                  ),
                  child: const Text('重试'),
                ),
            ],
          ),
        ),
      );
    }

    return Stack(
      children: <Widget>[
        RefreshIndicator(
          onRefresh: () => _load(showSpinner: false),
          child: GridView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 1.35,
            ),
            itemCount: _items.length,
            itemBuilder: (BuildContext context, int i) {
              final SharedNovelGenreItem item = _items[i];
              final Color edge = item.canRead
                  ? glow
                  : item.isGenerating
                      ? accent
                      : border;
              return Material(
                color: card,
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => unawaited(_openGenre(item)),
                  child: Ink(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: edge,
                        width: item.canRead ? 1.5 : 1,
                      ),
                      boxShadow: item.canRead
                          ? <BoxShadow>[
                              BoxShadow(
                                color: glow.withValues(alpha: 0.28),
                                blurRadius: 12,
                              ),
                            ]
                          : null,
                    ),
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          item.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: item.canRead ? glow : ink,
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          item.hook,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: muted,
                            fontSize: 11,
                            height: 1.25,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          item.canRead
                              ? (item.isGenerating
                                  ? '已可看 ${item.chapterCount}'
                                      '${item.plannedChapters > 0 ? '/${item.plannedChapters}' : ''} 章 · 续写中'
                                  : '立即可看 · ${item.chapterCount} 章')
                              : item.isGenerating
                                  ? '生成中…'
                                  : item.status == 'failed'
                                      ? '生成失败 · 点此重试'
                                      : '点此生成',
                          style: TextStyle(
                            color: item.canRead
                                ? glow
                                : item.isGenerating
                                    ? accent
                                    : muted,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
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
}
