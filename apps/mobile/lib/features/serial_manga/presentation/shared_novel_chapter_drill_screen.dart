import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fsrs/fsrs.dart' as fsrs;

import '../../daily_review/domain/daily_review.dart';
import '../../daily_review/domain/memory_item.dart';
import '../../daily_review/presentation/daily_review_provider.dart';
import '../../shared/data/word_pronunciation_service.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../words/presentation/word_book_provider.dart';
import '../domain/shared_vocab_novel.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';

/// After finishing a chapter: quick recall → enroll FSRS → return lemmas for cloze.
class SharedNovelChapterDrillScreen extends ConsumerStatefulWidget {
  const SharedNovelChapterDrillScreen({
    super.key,
    required this.bookId,
    required this.genre,
    required this.chapterNum,
    required this.storyTitle,
    required this.vocab,
    required this.starredLemmas,
  });

  final String bookId;
  final String genre;
  final int chapterNum;
  final String storyTitle;
  final List<SharedNovelVocabItem> vocab;
  final Set<String> starredLemmas;

  @override
  ConsumerState<SharedNovelChapterDrillScreen> createState() =>
      _SharedNovelChapterDrillScreenState();
}

class _SharedNovelChapterDrillScreenState
    extends ConsumerState<SharedNovelChapterDrillScreen> {
  late final List<SharedNovelVocabItem> _queue;
  int _index = 0;
  bool _revealed = false;
  bool _busy = false;
  final Set<String> _drilled = <String>{};

  @override
  void initState() {
    super.initState();
    final Set<String> seen = <String>{};
    final List<SharedNovelVocabItem> q = <SharedNovelVocabItem>[];
    // Starred first, then remaining chapter vocab.
    for (final SharedNovelVocabItem v in widget.vocab) {
      if (widget.starredLemmas.contains(v.word) && seen.add(v.word)) {
        q.add(v);
      }
    }
    for (final SharedNovelVocabItem v in widget.vocab) {
      if (seen.add(v.word)) q.add(v);
    }
    _queue = q;
  }

  SharedNovelVocabItem? get _current =>
      _index < _queue.length ? _queue[_index] : null;

  Future<void> _speak(String word) async {
    try {
      await ref.read(wordPronunciationServiceProvider).speak(word);
    } catch (_) {}
  }

  Future<void> _enroll(SharedNovelVocabItem item, fsrs.Rating rating) async {
    final String source = widget.storyTitle.isEmpty
        ? '漫剧 · ${widget.genre}'
        : widget.storyTitle;
    ref.read(wordBookProvider.notifier).addFavoriteWord(
          rawWord: item.word,
          episodeId: 'novel:${widget.bookId}:${widget.genre}',
          course: source,
          episode: '第${widget.chapterNum}章',
          time: '',
          lineKey: 'novel:${widget.bookId}:${widget.genre}:${item.word}',
          sentence: item.word,
          chinese: item.meaning,
          generatedDefinition:
              item.meaning.isEmpty ? null : item.meaning,
        );
    await ref.read(dailyReviewProvider.notifier).ingestMemoryItem(
          MemoryItem(
            key: 'novel:${widget.bookId}:${normalizeWord(item.word)}',
            kind: ReviewKind.word,
            question: item.word,
            answer: item.meaning,
            english: '',
            chinese: item.meaning,
            sourceLabel: source,
            origin: 'novel',
          ),
          softGrade: rating,
        );
    _drilled.add(item.word);
  }

  Future<void> _rate(fsrs.Rating rating) async {
    final SharedNovelVocabItem? item = _current;
    if (item == null || _busy) return;
    setState(() => _busy = true);
    try {
      await _enroll(item, rating);
    } catch (_) {
      // Keep going even if FSRS enroll fails offline.
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _revealed = false;
      _index += 1;
    });
    if (_index >= _queue.length) {
      Navigator.of(context).pop(<String>{..._drilled, ...widget.starredLemmas});
    }
  }

  @override
  Widget build(BuildContext context) {
    final Color bg = AppDesignTokens.softWhite;
    final Color ink = AppDesignTokens.textPrimary;
    final Color muted = AppDesignTokens.textSecondary;
    final Color accent = AppDesignTokens.navAccent;
    final SharedNovelVocabItem? item = _current;

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        leading: secondaryBackLeading(context),
        backgroundColor: bg,
        foregroundColor: ink,
        title: Text(
          '本章复习 ${_queue.isEmpty ? 0 : (_index + 1).clamp(1, _queue.length)}/${_queue.length}',
          style: TextStyle(color: ink, fontWeight: FontWeight.w800),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(
              <String>{..._drilled, ...widget.starredLemmas},
            ),
            child: Text('跳过', style: TextStyle(color: muted)),
          ),
        ],
      ),
      body: item == null
          ? Center(child: Text('没有可复习的词', style: TextStyle(color: muted)))
          : Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    '看英文想释义，点开后评分；收藏/复习过的词会进入 FSRS，并在回文章时挖空填写。',
                    style: TextStyle(color: muted, height: 1.4),
                  ),
                  const Spacer(),
                  Center(
                    child: Text(
                      item.word,
                      style: TextStyle(
                        color: ink,
                        fontSize: 36,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Center(
                    child: IconButton.filledTonal(
                      onPressed: () => unawaited(_speak(item.word)),
                      icon: const Icon(Icons.volume_up_rounded),
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (_revealed)
                    Center(
                      child: Text(
                        [
                          if (item.pos.isNotEmpty) item.pos,
                          if (item.meaning.isNotEmpty) item.meaning,
                        ].join(' · '),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: accent,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          height: 1.4,
                        ),
                      ),
                    )
                  else
                    FilledButton(
                      onPressed: () => setState(() => _revealed = true),
                      style: FilledButton.styleFrom(backgroundColor: accent),
                      child: const Text('显示释义'),
                    ),
                  const Spacer(),
                  if (_revealed)
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: OutlinedButton(
                            onPressed: _busy
                                ? null
                                : () => unawaited(_rate(fsrs.Rating.again)),
                            child: const Text('不会'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton(
                            onPressed: _busy
                                ? null
                                : () => unawaited(_rate(fsrs.Rating.good)),
                            style: FilledButton.styleFrom(
                              backgroundColor: accent,
                            ),
                            child: const Text('会了'),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
    );
  }
}
