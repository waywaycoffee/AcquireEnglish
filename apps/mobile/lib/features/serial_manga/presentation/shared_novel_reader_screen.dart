import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../sync/data/acquire_api_client.dart';
import '../../words/presentation/word_detail_screen.dart';
import '../domain/shared_vocab_novel.dart';

/// Read one shared vocab-novel chapter (book × genre).
class SharedNovelReaderScreen extends ConsumerStatefulWidget {
  const SharedNovelReaderScreen({
    super.key,
    required this.bookId,
    required this.genre,
    this.initialChapter = 1,
  });

  final String bookId;
  final String genre;
  final int initialChapter;

  @override
  ConsumerState<SharedNovelReaderScreen> createState() =>
      _SharedNovelReaderScreenState();
}

class _SharedNovelReaderScreenState
    extends ConsumerState<SharedNovelReaderScreen> {
  SharedNovelDetail? _detail;
  SharedNovelChapterContent? _chapter;
  int _chapterNum = 1;
  bool _loading = true;
  String? _error;
  Timer? _progressPoll;

  @override
  void initState() {
    super.initState();
    _chapterNum = widget.initialChapter < 1 ? 1 : widget.initialChapter;
    unawaited(_load());
  }

  @override
  void dispose() {
    _progressPoll?.cancel();
    super.dispose();
  }

  void _armProgressPoll(SharedNovelDetail detail) {
    _progressPoll?.cancel();
    if (!detail.isGenerating) return;
    _progressPoll = Timer.periodic(const Duration(seconds: 10), (_) {
      if (!mounted) return;
      unawaited(_refreshProgress());
    });
  }

  Future<void> _refreshProgress() async {
    final SharedNovelDetail? detail = await ref
        .read(acquireApiClientProvider)
        .fetchSharedNovelDetail(
          bookId: widget.bookId,
          genre: widget.genre,
        );
    if (!mounted || detail == null) return;
    setState(() => _detail = detail);
    if (!detail.isGenerating) {
      _progressPoll?.cancel();
      _progressPoll = null;
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final AcquireApiClient api = ref.read(acquireApiClientProvider);
    final SharedNovelDetail? detail = await api.fetchSharedNovelDetail(
      bookId: widget.bookId,
      genre: widget.genre,
    );
    if (!mounted) return;
    final int available = detail == null
        ? 0
        : (detail.chapters.isNotEmpty
            ? detail.chapters.last.chapterNum
            : detail.chapterCount);
    // Allow reading as soon as any chapter exists, even while status=generating.
    if (detail == null || available < 1) {
      setState(() {
        _loading = false;
        _error = detail?.isGenerating == true
            ? '第一章还在生成，稍等片刻即可开读'
            : '章节暂未就绪，请稍后重试';
      });
      if (detail?.isGenerating == true) {
        _armProgressPoll(detail!);
      }
      return;
    }
    final int n = _chapterNum.clamp(1, available);
    final SharedNovelChapterContent? chapter = await api.fetchSharedNovelChapter(
      bookId: widget.bookId,
      genre: widget.genre,
      chapterNum: n,
    );
    if (!mounted) return;
    if (chapter == null) {
      setState(() {
        _loading = false;
        _error = '请稍后重试';
        _detail = detail;
      });
      _armProgressPoll(detail);
      return;
    }
    setState(() {
      _detail = detail;
      _chapter = chapter;
      _chapterNum = n;
      _loading = false;
    });
    _armProgressPoll(detail);
  }

  Future<void> _goChapter(int n) async {
    final SharedNovelDetail? detail = _detail;
    if (detail == null) return;
    final int maxN = detail.chapters.isEmpty
        ? 1
        : detail.chapters.last.chapterNum;
    final int next = n.clamp(1, maxN);
    setState(() {
      _loading = true;
      _chapterNum = next;
    });
    final SharedNovelChapterContent? chapter = await ref
        .read(acquireApiClientProvider)
        .fetchSharedNovelChapter(
          bookId: widget.bookId,
          genre: widget.genre,
          chapterNum: next,
        );
    if (!mounted) return;
    setState(() {
      _chapter = chapter;
      _loading = false;
      if (chapter == null) _error = '请稍后重试';
    });
  }

  Future<void> _onTapWord(String word) async {
    final String lemma = word.trim().toLowerCase();
    if (lemma.isEmpty) return;
    await showDialog<void>(
      context: context,
      builder: (BuildContext context) => WordDetailDialog(word: lemma),
    );
  }

  List<InlineSpan> _buildSpans(SharedNovelChapterContent chapter) {
    final Color ink = AppDesignTokens.textPrimary;
    final Color accent = AppDesignTokens.navAccent;
    final TextStyle bodyStyle = TextStyle(
      color: ink,
      fontSize: 16,
      height: 1.55,
    );
    final TextStyle wordStyle = TextStyle(
      color: accent,
      fontSize: 16,
      height: 1.55,
      fontWeight: FontWeight.w800,
      decoration: TextDecoration.underline,
      decorationColor: accent.withValues(alpha: 0.5),
    );

    // Prefer Format B: plain English lemmas highlighted from chapter vocab_list.
    // Legacy Template-6 bodies may still use **word** (释义).
    final String text = chapter.content;
    final Set<String> lemmas = chapter.highlightLemmas;
    final bool hasLegacyMarkup = text.contains('**');
    final RegExp tokenRe = hasLegacyMarkup
        ? RegExp(r"\*\*([A-Za-z][A-Za-z']*)\*\*(?:\s*\(([^)]*)\))?|([A-Za-z][A-Za-z']*)")
        : RegExp(r"[A-Za-z][A-Za-z']*");

    final List<InlineSpan> spans = <InlineSpan>[];
    int cursor = 0;
    for (final RegExpMatch m in tokenRe.allMatches(text)) {
      if (m.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, m.start), style: bodyStyle));
      }
      if (hasLegacyMarkup && m.group(1) != null) {
        final String word = m.group(1)!;
        spans.add(
          TextSpan(
            text: word,
            style: wordStyle,
            recognizer: TapGestureRecognizer()
              ..onTap = () => unawaited(_onTapWord(word)),
          ),
        );
        // Format B / 定稿版: do not render inline gloss even if legacy markup had one.
      } else {
        final String word = hasLegacyMarkup
            ? (m.group(3) ?? m.group(0) ?? '')
            : (m.group(0) ?? '');
        final String key = word.toLowerCase();
        if (lemmas.contains(key)) {
          spans.add(
            TextSpan(
              text: word,
              style: wordStyle,
              recognizer: TapGestureRecognizer()
                ..onTap = () => unawaited(_onTapWord(word)),
            ),
          );
        } else {
          spans.add(TextSpan(text: word, style: bodyStyle));
        }
      }
      cursor = m.end;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor), style: bodyStyle));
    }
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    final Color bg = AppDesignTokens.softWhite;
    final Color ink = AppDesignTokens.textPrimary;
    final Color muted = AppDesignTokens.textSecondary;
    final Color accent = AppDesignTokens.navAccent;
    final SharedNovelChapterContent? chapter = _chapter;
    final SharedNovelDetail? detail = _detail;

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        foregroundColor: ink,
        title: Text(
          detail?.title.isNotEmpty == true
              ? detail!.title
              : '${widget.genre} · 漫剧',
          style: TextStyle(color: ink, fontWeight: FontWeight.w800),
        ),
      ),
      body: _loading && chapter == null
          ? const Center(child: CircularProgressIndicator())
          : _error != null && chapter == null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(_error!, style: TextStyle(color: muted)),
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: () => unawaited(_load()),
                      child: Text('重试', style: TextStyle(color: accent)),
                    ),
                  ],
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: <Widget>[
                Text(
                  '第$_chapterNum章 · ${chapter?.chapterTitle ?? ''}',
                  style: TextStyle(
                    color: ink,
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                if (detail != null) ...<Widget>[
                  const SizedBox(height: 4),
                  Text(
                    detail.isGenerating
                        ? '后台续写中 · 已可看 ${detail.chapters.length}'
                            '${detail.plannedChapters > 0 ? '/${detail.plannedChapters}' : ''} 章'
                        : '共 ${detail.chapters.length} 章',
                    style: TextStyle(
                      color: muted,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
                if ((chapter?.highlight ?? '').isNotEmpty) ...<Widget>[
                  const SizedBox(height: 6),
                  Text(
                    chapter!.highlight,
                    style: TextStyle(color: accent, fontWeight: FontWeight.w700),
                  ),
                ],
                const SizedBox(height: 16),
                if (chapter != null)
                  Text.rich(TextSpan(children: _buildSpans(chapter))),
                if ((chapter?.cliffhanger ?? '').isNotEmpty) ...<Widget>[
                  const SizedBox(height: 16),
                  Text(
                    '本章悬念：${chapter!.cliffhanger}',
                    style: TextStyle(
                      color: muted,
                      fontSize: 14,
                      height: 1.45,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                if (chapter != null && chapter.vocabList.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 16),
                  Text(
                    '本章词表',
                    style: TextStyle(
                      color: ink,
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 8),
                  ...chapter.vocabList.map(
                    (SharedNovelVocabItem v) => Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        [
                          v.word,
                          if (v.pos.isNotEmpty) v.pos,
                          if (v.meaning.isNotEmpty) v.meaning,
                          '${v.chapterCount}',
                          '${v.exposureCount}',
                        ].join(' / '),
                        style: TextStyle(color: muted, fontSize: 13, height: 1.4),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 24),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _chapterNum <= 1 || _loading
                            ? null
                            : () => unawaited(_goChapter(_chapterNum - 1)),
                        child: const Text('上一章'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: () {
                          if (detail == null || _loading) return;
                          final int maxN = detail.chapters.isEmpty
                              ? 1
                              : detail.chapters.last.chapterNum;
                          if (_chapterNum < maxN) {
                            unawaited(_goChapter(_chapterNum + 1));
                            return;
                          }
                          if (detail.isGenerating) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('下一章还在生成，稍后再翻')),
                            );
                            unawaited(_refreshProgress());
                          }
                        },
                        style: FilledButton.styleFrom(backgroundColor: accent),
                        child: Text(
                          detail != null &&
                                  _chapterNum >=
                                      (detail.chapters.isEmpty
                                          ? 1
                                          : detail.chapters.last.chapterNum) &&
                                  detail.isGenerating
                              ? '生成中…'
                              : '下一章',
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
    );
  }
}
