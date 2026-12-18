import '../../shared/presentation/study_motion.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/data/word_pronunciation_service.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../sync/data/acquire_api_client.dart';
import '../../words/presentation/word_book_provider.dart';
import '../../words/presentation/word_detail_screen.dart';
import '../domain/shared_vocab_novel.dart';

/// Word card for shared vocab novels: count + jumpable scene list.
Future<SharedNovelLemmaOccurrence?> showNovelLemmaCardSheet({
  required BuildContext context,
  required WidgetRef ref,
  required String bookId,
  required String genre,
  required String lemma,
  String storyTitle = '',
  String fallbackMeaning = '',
  bool initiallyStarred = false,
  void Function(String lemma, bool starred)? onStarChanged,
}) {
  return showModalBottomSheet<SharedNovelLemmaOccurrence>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppDesignTokens.appWhite,
    builder: (BuildContext context) => _NovelLemmaCardSheet(
      bookId: bookId,
      genre: genre,
      lemma: lemma.trim().toLowerCase(),
      storyTitle: storyTitle,
      fallbackMeaning: fallbackMeaning,
      initiallyStarred: initiallyStarred,
      onStarChanged: onStarChanged,
    ),
  );
}

class _NovelLemmaCardSheet extends ConsumerStatefulWidget {
  const _NovelLemmaCardSheet({
    required this.bookId,
    required this.genre,
    required this.lemma,
    required this.storyTitle,
    required this.fallbackMeaning,
    required this.initiallyStarred,
    this.onStarChanged,
  });

  final String bookId;
  final String genre;
  final String lemma;
  final String storyTitle;
  final String fallbackMeaning;
  final bool initiallyStarred;
  final void Function(String lemma, bool starred)? onStarChanged;

  @override
  ConsumerState<_NovelLemmaCardSheet> createState() =>
      _NovelLemmaCardSheetState();
}

class _NovelLemmaCardSheetState extends ConsumerState<_NovelLemmaCardSheet> {
  SharedNovelLemmaIndex? _index;
  bool _loading = true;
  String? _error;
  bool _starred = false;
  bool _speaking = false;

  @override
  void initState() {
    super.initState();
    _starred = widget.initiallyStarred;
    unawaited(_speak());
    unawaited(_load());
  }

  Future<void> _speak() async {
    if (_speaking) return;
    setState(() => _speaking = true);
    try {
      await ref.read(wordPronunciationServiceProvider).speak(widget.lemma);
    } catch (_) {
    } finally {
      if (mounted) setState(() => _speaking = false);
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final SharedNovelLemmaIndex? index = await ref
        .read(acquireApiClientProvider)
        .fetchSharedNovelLemmaIndex(
          bookId: widget.bookId,
          genre: widget.genre,
          lemma: widget.lemma,
        );
    if (!mounted) return;
    if (index == null) {
      setState(() {
        _loading = false;
        _error = '暂时读不到全书语境，请稍后重试';
      });
      return;
    }
    setState(() {
      _index = index;
      _loading = false;
    });
  }

  void _toggleStar() {
    final SharedNovelLemmaIndex? index = _index;
    final String meaning = (index?.meaning.isNotEmpty == true
            ? index!.meaning
            : widget.fallbackMeaning)
        .trim();
    final SharedNovelLemmaOccurrence? first =
        index?.occurrences.isNotEmpty == true
            ? index!.occurrences.first
            : null;
    final String episodeId =
        'novel:${widget.bookId}:${widget.genre}';
    final String lineKey = first == null
        ? 'novel:${widget.bookId}:${widget.genre}:${widget.lemma}'
        : 'novel:${widget.bookId}:${widget.genre}:c${first.chapterNum}:o${first.offset}';
    setState(() => _starred = !_starred);
    widget.onStarChanged?.call(widget.lemma, _starred);
    if (_starred) {
      final saved = ref
          .read(wordBookProvider.notifier)
          .addFavoriteWord(
            rawWord: widget.lemma,
            episodeId: episodeId,
            course: (index?.storyTitle.isNotEmpty == true
                    ? index!.storyTitle
                    : widget.storyTitle)
                .trim()
                .isEmpty
                ? '漫剧 · ${widget.genre}'
                : (index?.storyTitle.isNotEmpty == true
                    ? index!.storyTitle
                    : widget.storyTitle),
            episode: first == null
                ? '全书语境'
                : '第${first.chapterNum}章',
            time: '',
            lineKey: lineKey,
            sentence: first?.snippet.isNotEmpty == true
                ? first!.snippet
                : widget.lemma,
            chinese: meaning,
            generatedDefinition: meaning.isEmpty ? null : meaning,
          );
      if (!saved) {
        setState(() => _starred = false);
        widget.onStarChanged?.call(widget.lemma, false);
        return;
      }
      showFavoriteFlight(context, widget.lemma);
      // Merge remaining novel scenes into the favorite card.
      if (index != null) {
        for (final SharedNovelLemmaOccurrence hit
            in index.occurrences.skip(1)) {
          ref.read(wordBookProvider.notifier).addFavoriteWord(
                rawWord: widget.lemma,
                episodeId: episodeId,
                course: index.storyTitle.isNotEmpty
                    ? index.storyTitle
                    : '漫剧 · ${widget.genre}',
                episode: '第${hit.chapterNum}章',
                time: '',
                lineKey:
                    'novel:${widget.bookId}:${widget.genre}:c${hit.chapterNum}:o${hit.offset}',
                sentence: hit.snippet.isNotEmpty ? hit.snippet : widget.lemma,
                chinese: meaning,
                generatedDefinition: meaning.isEmpty ? null : meaning,
              );
        }
      }
    }
  }

  Future<void> _openFullCard() async {
    // Ensure a book entry exists so WordDetailDialog can open.
    if (!_starred) {
      _toggleStar();
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (BuildContext context) => WordDetailDialog(word: widget.lemma),
    );
  }

  @override
  Widget build(BuildContext context) {
    final Color ink = AppDesignTokens.textPrimary;
    final Color muted = AppDesignTokens.textSecondary;
    final Color accent = AppDesignTokens.navAccent;
    final Color soft = AppDesignTokens.softWhite;
    final SharedNovelLemmaIndex? index = _index;
    final String meaning = (index?.meaning.isNotEmpty == true
            ? index!.meaning
            : widget.fallbackMeaning)
        .trim();
    final double sheetH = MediaQuery.sizeOf(context).height * 0.78;

    return SafeArea(
      child: SizedBox(
        height: sheetH,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 8, 8),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      widget.lemma,
                      style: TextStyle(
                        color: ink,
                        fontSize: 24,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: _speaking ? '朗读中' : '朗读',
                    onPressed: _speaking ? null : () => unawaited(_speak()),
                    icon: Icon(
                      Icons.volume_up_rounded,
                      color: accent,
                    ),
                  ),
                  IconButton(
                    tooltip: _starred ? '已收藏' : '收藏',
                    onPressed: _toggleStar,
                    icon: Icon(
                      _starred
                          ? Icons.star_rounded
                          : Icons.star_outline_rounded,
                      color: accent,
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close_rounded, color: muted),
                  ),
                ],
              ),
            ),
            if ((index?.pos ?? '').isNotEmpty || meaning.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  [
                    if ((index?.pos ?? '').isNotEmpty) index!.pos,
                    if (meaning.isNotEmpty) meaning,
                  ].join(' · '),
                  style: TextStyle(
                    color: muted,
                    fontSize: 15,
                    height: 1.4,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  _StatChip(
                    label: _loading
                        ? '统计中…'
                        : '出现 ${index?.occurrenceCount ?? 0} 次',
                    accent: accent,
                  ),
                  _StatChip(
                    label: _loading
                        ? '—'
                        : '跨 ${index?.chapterCount ?? 0} 章',
                    accent: accent,
                  ),
                  if ((index?.exposureCount ?? 0) > 0)
                    _StatChip(
                      label: '累计曝光 ${index!.exposureCount}',
                      accent: accent,
                    ),
                  TextButton(
                    onPressed: () => unawaited(_openFullCard()),
                    child: Text(
                      '完整词卡',
                      style: TextStyle(
                        color: accent,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                '不同场景出现位置 · 点一项可跳回回顾',
                style: TextStyle(
                  color: ink,
                  fontWeight: FontWeight.w900,
                  fontSize: 15,
                ),
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Text(_error!, style: TextStyle(color: muted)),
                                TextButton(
                                  onPressed: () => unawaited(_load()),
                                  child: Text(
                                    '重试',
                                    style: TextStyle(color: accent),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      : (index == null || index.occurrences.isEmpty)
                          ? Center(
                              child: Text(
                                '本书正文中暂未扫到该词',
                                style: TextStyle(color: muted),
                              ),
                            )
                          : ListView.separated(
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                              itemCount: index.occurrences.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 10),
                              itemBuilder: (BuildContext context, int i) {
                                final SharedNovelLemmaOccurrence hit =
                                    index.occurrences[i];
                                return Material(
                                  color: soft,
                                  borderRadius: BorderRadius.circular(14),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(14),
                                    onTap: () =>
                                        Navigator.of(context).pop(hit),
                                    child: Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                        14,
                                        12,
                                        14,
                                        12,
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: <Widget>[
                                          Row(
                                            children: <Widget>[
                                              Expanded(
                                                child: Text(
                                                  '第${hit.chapterNum}章 · ${hit.chapterTitle.isEmpty ? '场景 ${i + 1}' : hit.chapterTitle}',
                                                  style: TextStyle(
                                                    color: muted,
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ),
                                              Text(
                                                '跳转回顾',
                                                style: TextStyle(
                                                  color: accent,
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w900,
                                                ),
                                              ),
                                              Icon(
                                                Icons.chevron_right_rounded,
                                                color: accent,
                                                size: 18,
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 8),
                                          Text(
                                            hit.snippet.isEmpty
                                                ? widget.lemma
                                                : hit.snippet,
                                            style: TextStyle(
                                              color: ink,
                                              fontSize: 14,
                                              height: 1.45,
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
          ],
        ),
      ),
    );
  }
}

class _StatChip extends StatelessWidget {
  const _StatChip({required this.label, required this.accent});

  final String label;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: accent,
          fontSize: 12,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}
