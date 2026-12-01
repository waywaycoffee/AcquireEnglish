import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../sync/data/acquire_api_client.dart';
import '../../words/presentation/word_detail_screen.dart';
import '../domain/shared_vocab_novel.dart';

/// Read one shared vocab-novel chapter (book × genre).
/// Layout mirrors bilingual vocab novels: word rail + gloss-chip body.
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
  double _fontSize = 17;
  String _wordQuery = '';
  final TextEditingController _searchCtrl = TextEditingController();

  static final RegExp _chipRe = RegExp(
    r"【\s*([A-Za-z][A-Za-z']*)\s+([^】]+?)\s*】",
  );
  static final RegExp _bareRe = RegExp(r"[A-Za-z][A-Za-z']*");

  @override
  void initState() {
    super.initState();
    _chapterNum = widget.initialChapter < 1 ? 1 : widget.initialChapter;
    unawaited(_load());
  }

  @override
  void dispose() {
    _progressPoll?.cancel();
    _searchCtrl.dispose();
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
    final int maxN =
        detail.chapters.isEmpty ? 1 : detail.chapters.last.chapterNum;
    final int next = n.clamp(1, maxN);
    setState(() {
      _loading = true;
      _chapterNum = next;
      _wordQuery = '';
      _searchCtrl.clear();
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

  List<SharedNovelVocabItem> get _filteredVocab {
    final SharedNovelChapterContent? chapter = _chapter;
    if (chapter == null) return const <SharedNovelVocabItem>[];
    final String q = _wordQuery.trim().toLowerCase();
    if (q.isEmpty) return chapter.vocabList;
    return chapter.vocabList
        .where(
          (SharedNovelVocabItem v) =>
              v.word.contains(q) || v.meaning.contains(q),
        )
        .toList(growable: false);
  }

  List<InlineSpan> _buildSpans(SharedNovelChapterContent chapter) {
    final Color ink = AppDesignTokens.textPrimary;
    final Color chipBg = AppDesignTokens.isDark
        ? const Color(0xFF3A3228)
        : const Color(0xFFF3E4C8);
    final Color glossColor = AppDesignTokens.isDark
        ? const Color(0xFFE0B46A)
        : const Color(0xFF8A5A1C);
    final TextStyle bodyStyle = TextStyle(
      color: ink,
      fontSize: _fontSize,
      height: 1.7,
    );
    final TextStyle enStyle = TextStyle(
      color: ink,
      fontSize: _fontSize,
      height: 1.7,
      fontWeight: FontWeight.w900,
      backgroundColor: chipBg,
    );
    final TextStyle zhStyle = TextStyle(
      color: glossColor,
      fontSize: _fontSize * 0.88,
      height: 1.7,
      fontWeight: FontWeight.w700,
      backgroundColor: chipBg,
    );

    final String text = chapter.content;
    final Set<String> lemmas = chapter.highlightLemmas;
    final bool hasChips = _chipRe.hasMatch(text);
    final List<InlineSpan> spans = <InlineSpan>[];
    int cursor = 0;

    if (hasChips) {
      for (final RegExpMatch m in _chipRe.allMatches(text)) {
        if (m.start > cursor) {
          spans.add(
            TextSpan(text: text.substring(cursor, m.start), style: bodyStyle),
          );
        }
        final String word = m.group(1)!;
        final String meaning = (m.group(2) ?? '').trim();
        spans.add(
          TextSpan(
            text: word,
            style: enStyle,
            recognizer: TapGestureRecognizer()
              ..onTap = () => unawaited(_onTapWord(word)),
          ),
        );
        if (meaning.isNotEmpty) {
          spans.add(TextSpan(text: ' $meaning', style: zhStyle));
        }
        cursor = m.end;
      }
    } else {
      for (final RegExpMatch m in _bareRe.allMatches(text)) {
        if (m.start > cursor) {
          spans.add(
            TextSpan(text: text.substring(cursor, m.start), style: bodyStyle),
          );
        }
        final String word = m.group(0)!;
        final String key = word.toLowerCase();
        if (lemmas.contains(key)) {
          final String meaning = chapter.meaningFor(key);
          spans.add(
            TextSpan(
              text: word,
              style: enStyle,
              recognizer: TapGestureRecognizer()
                ..onTap = () => unawaited(_onTapWord(word)),
            ),
          );
          if (meaning.isNotEmpty) {
            spans.add(TextSpan(text: ' $meaning', style: zhStyle));
          }
        } else {
          spans.add(TextSpan(text: word, style: bodyStyle));
        }
        cursor = m.end;
      }
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor), style: bodyStyle));
    }
    return spans;
  }

  Widget _wordRail(Color ink, Color muted, Color accent, Color card, Color border) {
    final List<SharedNovelVocabItem> words = _filteredVocab;
    final SharedNovelChapterContent? chapter = _chapter;
    return Container(
      width: 300,
      decoration: BoxDecoration(
        color: card,
        border: Border(right: BorderSide(color: border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
            child: Text(
              '本章单词 共 ${chapter?.vocabList.length ?? 0} 词',
              style: TextStyle(
                color: ink,
                fontWeight: FontWeight.w900,
                fontSize: 15,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            child: TextField(
              controller: _searchCtrl,
              onChanged: (String v) => setState(() => _wordQuery = v),
              style: TextStyle(color: ink, fontSize: 13),
              decoration: InputDecoration(
                hintText: '搜索英文或中文',
                hintStyle: TextStyle(color: muted, fontSize: 13),
                isDense: true,
                filled: true,
                fillColor: AppDesignTokens.softWhite,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: border),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: border),
                ),
                prefixIcon: Icon(Icons.search_rounded, color: muted, size: 18),
              ),
            ),
          ),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 16),
              itemCount: words.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (BuildContext context, int i) {
                final SharedNovelVocabItem v = words[i];
                return Material(
                  color: AppDesignTokens.softWhite,
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => unawaited(_onTapWord(v.word)),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              Expanded(
                                child: Text(
                                  v.word,
                                  style: TextStyle(
                                    color: ink,
                                    fontWeight: FontWeight.w900,
                                    fontSize: 16,
                                  ),
                                ),
                              ),
                              Icon(
                                Icons.volume_up_rounded,
                                size: 18,
                                color: accent,
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            [
                              if (v.pos.isNotEmpty) v.pos,
                              if (v.meaning.isNotEmpty) v.meaning,
                            ].join(' · '),
                            style: TextStyle(
                              color: muted,
                              fontSize: 12,
                              height: 1.35,
                              fontWeight: FontWeight.w600,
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
    );
  }

  Widget _readingPane(Color ink, Color muted, Color accent, Color card) {
    final SharedNovelChapterContent? chapter = _chapter;
    final SharedNovelDetail? detail = _detail;
    return Column(
      children: <Widget>[
        Container(
          width: double.infinity,
          margin: const EdgeInsets.fromLTRB(12, 10, 12, 0),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(
            color: AppDesignTokens.isDark
                ? const Color(0xFF2A2430)
                : const Color(0xFF2C3340),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '第$_chapterNum章 · ${chapter?.chapterTitle ?? ''}',
                style: const TextStyle(
                  color: Color(0xFFF5F5F5),
                  fontWeight: FontWeight.w900,
                  fontSize: 16,
                ),
              ),
              if ((chapter?.highlight ?? '').isNotEmpty) ...<Widget>[
                const SizedBox(height: 4),
                Text(
                  chapter!.highlight,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.78),
                    fontSize: 12,
                    height: 1.35,
                  ),
                ),
              ],
              const SizedBox(height: 6),
              Text(
                '本章核心词汇 ${chapter?.vocabList.length ?? 0} 词'
                '${detail?.isGenerating == true ? ' · 后台续写中' : ''}',
                style: TextStyle(
                  color: accent.withValues(alpha: 0.95),
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Row(
            children: <Widget>[
              IconButton(
                tooltip: '缩小字号',
                onPressed: () => setState(
                  () => _fontSize = (_fontSize - 1).clamp(14, 24),
                ),
                icon: Icon(Icons.text_decrease_rounded, color: muted),
              ),
              Text(
                '${_fontSize.round()}',
                style: TextStyle(color: muted, fontWeight: FontWeight.w700),
              ),
              IconButton(
                tooltip: '放大字号',
                onPressed: () => setState(
                  () => _fontSize = (_fontSize + 1).clamp(14, 24),
                ),
                icon: Icon(Icons.text_increase_rounded, color: muted),
              ),
              const Spacer(),
              TextButton(
                onPressed: () {
                  showModalBottomSheet<void>(
                    context: context,
                    backgroundColor: AppDesignTokens.appWhite,
                    builder: (BuildContext context) {
                      return SafeArea(
                        child: SizedBox(
                          height: MediaQuery.of(context).size.height * 0.7,
                          child: _wordRail(
                            ink,
                            muted,
                            accent,
                            AppDesignTokens.appWhite,
                            AppDesignTokens.borderGray,
                          ),
                        ),
                      );
                    },
                  );
                },
                child: Text(
                  '本章词表',
                  style: TextStyle(
                    color: accent,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            children: <Widget>[
              if (chapter != null)
                Text.rich(TextSpan(children: _buildSpans(chapter))),
              if ((chapter?.cliffhanger ?? '').isNotEmpty) ...<Widget>[
                const SizedBox(height: 18),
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
              const SizedBox(height: 20),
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
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final Color bg = AppDesignTokens.softWhite;
    final Color ink = AppDesignTokens.textPrimary;
    final Color muted = AppDesignTokens.textSecondary;
    final Color accent = AppDesignTokens.navAccent;
    final Color card = AppDesignTokens.appWhite;
    final Color border = AppDesignTokens.borderGray;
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
          : LayoutBuilder(
              builder: (BuildContext context, BoxConstraints c) {
                final bool wide = c.maxWidth >= 860;
                if (!wide) {
                  return _readingPane(ink, muted, accent, card);
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _wordRail(ink, muted, accent, card, border),
                    Expanded(
                      child: _readingPane(ink, muted, accent, card),
                    ),
                  ],
                );
              },
            ),
    );
  }
}
