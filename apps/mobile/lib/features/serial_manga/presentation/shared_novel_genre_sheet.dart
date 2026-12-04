import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../authentication/presentation/auth_session.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../sync/data/acquire_api_client.dart';
import '../../words/domain/syllabus_book.dart';
import '../data/shared_novel_catalog_cache.dart';
import '../domain/shared_vocab_novel.dart';

/// True when activate should show the genre sheet (no ready/generating yet).
bool sharedNovelNeedsGenrePrompt(List<SharedNovelGenreItem> items) {
  if (items.isEmpty) return false;
  return !items.any(
    (SharedNovelGenreItem i) => i.ready || i.isGenerating,
  );
}

/// Multi-select genres after word-book import/activate; enqueue silent generation.
///
/// Pass [onlyIfNoSelection] from activate flows so books that already have a
/// ready/generating genre skip the prompt (user already chose). Hub «换题材»
/// should call with [onlyIfNoSelection] false.
Future<void> showSharedNovelGenreSheet(
  BuildContext context,
  WidgetRef ref, {
  required SyllabusBook book,
  bool onlyIfNoSelection = false,
}) async {
  if (!ref.read(authSessionProvider).isLoggedIn) return;
  if (!context.mounted) return;
  if (onlyIfNoSelection) {
    // Prefer local cache so activate is not blocked on a hung HTTPS call.
    final List<SharedNovelGenreItem> cached =
        await SharedNovelCatalogCache.read(book.id);
    if (!sharedNovelNeedsGenrePrompt(cached) && cached.isNotEmpty) {
      return;
    }
    List<SharedNovelGenreItem> items = const <SharedNovelGenreItem>[];
    try {
      items = await ref
          .read(acquireApiClientProvider)
          .fetchSharedNovelCatalog(bookId: book.id);
    } catch (_) {
      items = cached;
    }
    if (!context.mounted) return;
    if (items.isNotEmpty) {
      unawaited(SharedNovelCatalogCache.write(book.id, items));
    }
    if (!sharedNovelNeedsGenrePrompt(items.isNotEmpty ? items : cached)) {
      return;
    }
  }
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppDesignTokens.appWhite,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (BuildContext sheetContext) {
      return _SharedNovelGenreSheet(book: book);
    },
  );
}

class _SharedNovelGenreSheet extends ConsumerStatefulWidget {
  const _SharedNovelGenreSheet({required this.book});

  final SyllabusBook book;

  @override
  ConsumerState<_SharedNovelGenreSheet> createState() =>
      _SharedNovelGenreSheetState();
}

class _SharedNovelGenreSheetState extends ConsumerState<_SharedNovelGenreSheet> {
  List<SharedNovelGenreItem> _items = const <SharedNovelGenreItem>[];
  final Set<String> _selected = <String>{};
  bool _loading = true;
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final List<SharedNovelGenreItem> cached =
        await SharedNovelCatalogCache.read(widget.book.id);
    if (!mounted) return;
    if (cached.isNotEmpty) {
      _applyCatalog(cached);
    } else {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final List<SharedNovelGenreItem> items = await ref
          .read(acquireApiClientProvider)
          .fetchSharedNovelCatalog(bookId: widget.book.id);
      if (!mounted) return;
      if (items.isEmpty) {
        setState(() {
          _loading = false;
          if (_items.isEmpty) {
            _error = '漫剧题材加载较慢或暂不可用，请稍后重试';
          }
        });
        return;
      }
      unawaited(SharedNovelCatalogCache.write(widget.book.id, items));
      _applyCatalog(items);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (_items.isEmpty) {
          _error = AcquireApiClient.sharedNovelLoadError(error);
        }
      });
    }
  }

  void _applyCatalog(List<SharedNovelGenreItem> items) {
    // Pre-check only genres the user (or prior enqueue) already started —
    // never auto-pick 校园 / first genre for a fresh book.
    _selected
      ..clear()
      ..addAll(
        items
            .where((SharedNovelGenreItem i) => i.ready || i.isGenerating)
            .map((SharedNovelGenreItem i) => i.genre),
      );
    setState(() {
      _items = items;
      _loading = false;
      _error = null;
    });
  }

  Future<void> _confirm() async {
    if (_submitting) return;
    final List<String> toEnqueue = _selected
        .where((String g) {
          final SharedNovelGenreItem? hit = _items
              .where((SharedNovelGenreItem i) => i.genre == g)
              .firstOrNull;
          if (hit == null) return true;
          return !hit.ready && !hit.isGenerating;
        })
        .toList(growable: false);
    if (toEnqueue.isEmpty) {
      if (mounted) Navigator.pop(context);
      return;
    }
    setState(() => _submitting = true);
    final List<SharedNovelGenreItem> result = await ref
        .read(acquireApiClientProvider)
        .enqueueSharedNovels(
          bookId: widget.book.id,
          genres: toEnqueue,
        );
    if (!mounted) return;
    setState(() => _submitting = false);
    Navigator.pop(context);
    final String msg = result.isEmpty
        ? '请稍后重试'
        : '已在后台生成选中题材的漫剧小说';
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final Color ink = AppDesignTokens.textPrimary;
    final Color muted = AppDesignTokens.textSecondary;
    final Color accent = AppDesignTokens.navAccent;
    final Color card = AppDesignTokens.softWhite;
    final Color border = AppDesignTokens.borderGray;
    final Color glow = const Color(0xFF3DDB7A);
    final bool hasNewPick = _selected.any((String g) {
      final SharedNovelGenreItem? hit = _items
          .where((SharedNovelGenreItem i) => i.genre == g)
          .firstOrNull;
      if (hit == null) return true;
      return !hit.ready && !hit.isGenerating;
    });
    final String confirmLabel = _submitting
        ? '提交中…'
        : hasNewPick
            ? '确认并后台生成'
            : (_selected.isEmpty ? '稍后再选' : '完成');

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: 16,
          right: 16,
          top: 12,
          bottom: 12 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.72,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: border,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                '选择漫剧题材',
                style: TextStyle(
                  color: ink,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '「${widget.book.title}」· 想生成哪类漫剧小说？一书一题材只生成一次，已生成可立即看',
                style: TextStyle(color: muted, fontSize: 12, height: 1.35),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: _loading && _items.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            const CircularProgressIndicator(
                              color: AppDesignTokens.brandGreen,
                            ),
                            const SizedBox(height: 14),
                            Text(
                              '正在加载题材…',
                              style: TextStyle(color: muted),
                            ),
                          ],
                        ),
                      )
                    : _error != null && _items.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Text(
                                _error!,
                                textAlign: TextAlign.center,
                                style: TextStyle(color: muted, height: 1.35),
                              ),
                              const SizedBox(height: 12),
                              FilledButton(
                                onPressed: () => unawaited(_load()),
                                style: FilledButton.styleFrom(
                                  backgroundColor: accent,
                                  foregroundColor: AppDesignTokens.onAccent,
                                ),
                                child: const Text('重试'),
                              ),
                            ],
                          ),
                        ),
                      )
                    : GridView.builder(
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          mainAxisSpacing: 10,
                          crossAxisSpacing: 10,
                          childAspectRatio: 1.55,
                        ),
                        itemCount: _items.length,
                        itemBuilder: (BuildContext context, int i) {
                          final SharedNovelGenreItem item = _items[i];
                          final bool selected = _selected.contains(item.genre);
                          final bool lockedReady = item.ready;
                          return Material(
                            color: selected
                                ? accent.withValues(alpha: 0.12)
                                : card,
                            borderRadius: BorderRadius.circular(14),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: () {
                                setState(() {
                                  if (selected) {
                                    if (!lockedReady && !item.isGenerating) {
                                      _selected.remove(item.genre);
                                    }
                                  } else {
                                    _selected.add(item.genre);
                                  }
                                });
                              },
                              child: Ink(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: lockedReady
                                        ? glow
                                        : selected
                                        ? accent
                                        : border,
                                    width: lockedReady || selected ? 1.4 : 1,
                                  ),
                                ),
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Row(
                                      children: <Widget>[
                                        Expanded(
                                          child: Text(
                                            item.label,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: lockedReady ? glow : ink,
                                              fontWeight: FontWeight.w800,
                                              fontSize: 14,
                                            ),
                                          ),
                                        ),
                                        Icon(
                                          selected
                                              ? Icons.check_circle_rounded
                                              : Icons.circle_outlined,
                                          size: 18,
                                          color: lockedReady
                                              ? glow
                                              : selected
                                              ? accent
                                              : muted,
                                        ),
                                      ],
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
                                    if (item.canRead)
                                      Text(
                                        item.isGenerating
                                            ? '已可看 ${item.chapterCount} 章'
                                            : '立即可看',
                                        style: TextStyle(
                                          color: glow,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      )
                                    else if (item.isGenerating)
                                      Text(
                                        '生成中…',
                                        style: TextStyle(
                                          color: accent,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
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
              const SizedBox(height: 10),
              FilledButton(
                onPressed: _submitting || _loading ? null : _confirm,
                style: FilledButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: Text(
                  confirmLabel,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
