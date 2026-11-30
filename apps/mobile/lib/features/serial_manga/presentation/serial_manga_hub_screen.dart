import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../authentication/presentation/auth_session.dart';
import '../../learn_loop/data/learn_loop_client.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../shared/data/word_pronunciation_service.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';
import '../../sync/data/acquire_api_client.dart';
import '../../words/domain/syllabus_book.dart';
import '../../words/domain/word_review_settings.dart';
import '../../words/presentation/syllabus_books_provider.dart';
import '../../words/presentation/word_book_provider.dart';
import '../../words/presentation/word_clip_launch.dart';
import '../../words/presentation/word_detail_screen.dart';
import '../../words/presentation/word_review_settings_provider.dart';
import '../domain/serial_manga_chapter.dart';

/// `/serial-manga` — 词书固定新词 · 今日连载漫剧模块首页.
class SerialMangaHubScreen extends ConsumerStatefulWidget {
  const SerialMangaHubScreen({super.key});

  @override
  ConsumerState<SerialMangaHubScreen> createState() =>
      _SerialMangaHubScreenState();
}

class _SerialMangaHubScreenState extends ConsumerState<SerialMangaHubScreen> {
  SerialMangaChapter? _chapter;
  String? _error;
  bool _loading = true;
  bool _speaking = false;
  bool _completing = false;
  bool _completed = false;
  String _ttsHint = '';

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load({bool force = false}) async {
    setState(() {
      _loading = true;
      _error = null;
      _chapter = null;
    });
    final SyllabusBooksState syllabus = ref.read(syllabusBooksProvider);
    final SyllabusBook? book = syllabus.activeBook;
    if (book == null) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '请先在词汇页选择一本词书，再来读今日漫剧。';
      });
      return;
    }
    if (!ref.read(authSessionProvider).isLoggedIn) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '请先登录后生成今日漫剧。';
      });
      return;
    }
    final Set<String> learned =
        syllabus.learnedByBook[book.id] ?? const <String>{};
    final WordReviewSettings review = ref.read(wordReviewSettingsProvider);
    final int daily = review.dailyNewLimit.clamp(3, 10);
    final AcquireApiClient api = ref.read(acquireApiClientProvider);
  SerialMangaChapter? chapter = force
        ? null
        : await api.fetchTodaySerialChapter(bookId: book.id);
    chapter ??= await api.fetchOrGenerateSerialChapter(
          bookId: book.id,
          learnedWords: learned.toList(growable: false),
          dailyNewCount: daily,
          forceRegenerate: force,
        );
    if (!mounted) return;
    final SerialMangaChapter? loaded = chapter;
    if (loaded == null) {
      setState(() {
        _loading = false;
        _error = '漫剧生成失败或词书已学完，请稍后重试。';
      });
      return;
    }
    setState(() {
      _chapter = loaded;
      _loading = false;
      _completed = false;
      _ttsHint = loaded.enScript.trim().isEmpty
          ? '本章暂无英文剧本，朗读将按目标词逐个发音（设备 TTS）。'
          : '';
    });
  }

  Future<void> _onTapWord(String word) async {
    final String lemma = word.trim().toLowerCase();
    if (lemma.isEmpty) return;
    unawaited(_postWordTap(lemma));
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (BuildContext context) => WordDetailDialog(word: lemma),
    );
    if (!mounted) return;
    final bool? openClip = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        backgroundColor: AppDesignTokens.appWhite,
        title: Text(
          '影视例句',
          style: TextStyle(color: AppDesignTokens.textPrimary),
        ),
        content: Text(
          '要不要看「$lemma」的教学/影视短片？',
          style: TextStyle(color: AppDesignTokens.textSecondary),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              '不用',
              style: TextStyle(color: AppDesignTokens.textSecondary),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              '看短片',
              style: TextStyle(color: AppDesignTokens.navAccent),
            ),
          ),
        ],
      ),
    );
    if ((openClip ?? false) && mounted) {
      await launchWordClipForCard(context, ref, word: lemma);
    }
  }

  Future<void> _postWordTap(String lemma) async {
    try {
      final String token = ref.read(authSessionProvider).accessToken;
      await LearnLoopClient(authToken: token).postEvent(
        module: 'serial_manga',
        eventType: 'serial_chapter_word_tap',
        payload: <String, Object?>{'lemma': lemma, 'word': lemma},
        eventId:
            'scm:tap:${_chapter?.chapterId ?? ''}:$lemma:${DateTime.now().millisecondsSinceEpoch ~/ 60000}',
      );
    } catch (_) {}
  }

  Future<void> _speakChapter() async {
    final SerialMangaChapter? chapter = _chapter;
    if (chapter == null || _speaking) return;
    setState(() {
      _speaking = true;
      _ttsHint = '';
    });
    final WordPronunciationService tts = ref.read(
      wordPronunciationServiceProvider,
    );
    try {
      final String script = chapter.enScript.trim();
      if (script.isNotEmpty) {
        final List<String> lines = script
            .split(RegExp(r'[\n.!?]+'))
            .map((String s) => s.trim())
            .where((String s) => s.length >= 3)
            .take(12)
            .toList(growable: false);
        if (lines.isEmpty) {
          await tts.speak(script);
        } else {
          for (final String line in lines) {
            if (!mounted || !_speaking) break;
            await tts.speak(line);
          }
        }
      } else {
        setState(() {
          _ttsHint = '无英文剧本，改为朗读本章目标词（设备 TTS）。';
        });
        for (final SerialMangaVocab v in chapter.targetWords) {
          if (!mounted || !_speaking) break;
          await tts.speak(v.word);
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _ttsHint = '朗读暂不可用，请检查设备 TTS 或稍后重试。';
        });
      }
    } finally {
      if (mounted) setState(() => _speaking = false);
    }
  }

  Future<void> _markComplete() async {
    final SerialMangaChapter? chapter = _chapter;
    if (chapter == null || _completing || _completed) return;
    setState(() => _completing = true);
    final String bookId = chapter.bookId;
    final SyllabusBooksNotifier syllabus = ref.read(
      syllabusBooksProvider.notifier,
    );
    final WordBookNotifier wordBook = ref.read(wordBookProvider.notifier);
    final List<String> lemmas = <String>[
      for (final SerialMangaVocab v in chapter.targetWords)
        if (v.word.isNotEmpty) v.word,
    ];
    for (final SerialMangaVocab v in chapter.targetWords) {
      if (v.word.isEmpty) continue;
      await syllabus.recordLearned(bookId, v.word);
      wordBook.addFavoriteWord(
        rawWord: v.word,
        episodeId: 'serial-manga',
        course: '今日漫剧',
        episode: '第${chapter.chapterNum}章',
        time: chapter.assignDate,
        lineKey: 'scm:${chapter.chapterId}:${v.word}',
        sentence: chapter.enScript.isNotEmpty
            ? chapter.enScript
            : 'Today we learned ${v.word}.',
        chinese: v.meaning.isNotEmpty ? v.meaning : chapter.chapterTitle,
        generatedDefinition: v.meaning.isEmpty ? null : v.meaning,
      );
    }
    try {
      final String token = ref.read(authSessionProvider).accessToken;
      await LearnLoopClient(authToken: token).postEvent(
        module: 'serial_manga',
        eventType: 'serial_chapter_complete',
        payload: <String, Object?>{
          'lemmas': lemmas,
          'chapter_id': chapter.chapterId,
          'book_id': bookId,
          'chapter_num': chapter.chapterNum,
        },
        eventId: 'scm:done:${chapter.chapterId}',
      );
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _completing = false;
      _completed = true;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: AppDesignTokens.appWhite,
        content: Text(
          '已标记读完 · ${lemmas.length} 个目标词回流复习',
          style: TextStyle(color: AppDesignTokens.textPrimary),
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final SyllabusBook? book = ref.watch(syllabusBooksProvider).activeBook;
    return PadScaffold(
      currentDestination: AppNavDestination.serialManga,
      showContinueLearning: false,
      topBar: PadTopBar(
        title: AppNavDestination.serialManga.title,
        description: AppNavDestination.serialManga.subtitle,
        actions: <Widget>[
          IconButton(
            tooltip: '重新生成',
            onPressed: _loading ? null : () => unawaited(_load(force: true)),
            icon: Icon(Icons.refresh, color: AppDesignTokens.textSecondary),
          ),
        ],
      ),
      body: _loading
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  const CircularProgressIndicator(),
                  const SizedBox(height: 16),
                  Text(
                    '正在载入今日漫剧…若无缓存会在后台生成',
                    style: TextStyle(color: AppDesignTokens.textSecondary),
                  ),
                ],
              ),
            )
          : _error != null
          ? _ErrorPane(
              message: _error!,
              bookTitle: book?.title,
              onRetry: () => unawaited(_load()),
              onPickBook: () => context.go('/vocab'),
            )
          : _ChapterBody(
              chapter: _chapter!,
              bookTitle: book?.title ?? '',
              speaking: _speaking,
              completing: _completing,
              completed: _completed,
              ttsHint: _ttsHint,
              onTapWord: _onTapWord,
              onSpeak: () => unawaited(_speakChapter()),
              onStopSpeak: () => setState(() => _speaking = false),
              onComplete: () => unawaited(_markComplete()),
            ),
    );
  }
}

class _ErrorPane extends StatelessWidget {
  const _ErrorPane({
    required this.message,
    required this.onRetry,
    required this.onPickBook,
    this.bookTitle,
  });

  final String message;
  final String? bookTitle;
  final VoidCallback onRetry;
  final VoidCallback onPickBook;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            message,
            style: TextStyle(
              color: AppDesignTokens.textPrimary,
              fontSize: 16,
              height: 1.45,
            ),
          ),
          if ((bookTitle ?? '').isNotEmpty) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              '当前词书：$bookTitle',
              style: TextStyle(color: AppDesignTokens.textSecondary),
            ),
          ],
          const SizedBox(height: 24),
          FilledButton(
            onPressed: onRetry,
            style: FilledButton.styleFrom(
              backgroundColor: AppDesignTokens.navAccent,
              foregroundColor: AppDesignTokens.onAccent,
            ),
            child: const Text('重试'),
          ),
          const SizedBox(height: 10),
          OutlinedButton(
            onPressed: onPickBook,
            style: OutlinedButton.styleFrom(
              foregroundColor: AppDesignTokens.textPrimary,
              side: BorderSide(color: AppDesignTokens.borderGray),
            ),
            child: const Text('去词汇页选词书'),
          ),
        ],
      ),
    );
  }
}

class _ChapterBody extends StatelessWidget {
  const _ChapterBody({
    required this.chapter,
    required this.bookTitle,
    required this.speaking,
    required this.completing,
    required this.completed,
    required this.ttsHint,
    required this.onTapWord,
    required this.onSpeak,
    required this.onStopSpeak,
    required this.onComplete,
  });

  final SerialMangaChapter chapter;
  final String bookTitle;
  final bool speaking;
  final bool completing;
  final bool completed;
  final String ttsHint;
  final Future<void> Function(String word) onTapWord;
  final VoidCallback onSpeak;
  final VoidCallback onStopSpeak;
  final VoidCallback onComplete;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            children: <Widget>[
              Text(
                chapter.storyTitle.isEmpty ? '词书漫剧' : chapter.storyTitle,
                style: TextStyle(
                  color: AppDesignTokens.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '第 ${chapter.chapterNum} 章 · ${chapter.chapterTitle}',
                style: TextStyle(
                  color: AppDesignTokens.textPrimary,
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  height: 1.25,
                ),
              ),
              if (bookTitle.isNotEmpty) ...<Widget>[
                const SizedBox(height: 6),
                Text(
                  '词书 $bookTitle · ${chapter.targetWords.length} 个今日新词',
                  style: TextStyle(
                    color: AppDesignTokens.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final SerialMangaVocab v in chapter.targetWords)
                    ActionChip(
                      backgroundColor: AppDesignTokens.appWhite,
                      side: BorderSide(color: AppDesignTokens.borderGray),
                      label: Text(
                        v.word,
                        style: TextStyle(
                          color: AppDesignTokens.navAccent,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      onPressed: () => unawaited(onTapWord(v.word)),
                    ),
                ],
              ),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppDesignTokens.appWhite,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppDesignTokens.borderGray),
                  boxShadow: AppDesignTokens.toyCardShadow,
                ),
                child: _HighlightedContent(
                  content: chapter.content,
                  targetWords: <String>{
                    for (final SerialMangaVocab v in chapter.targetWords) v.word,
                  },
                  onTapWord: onTapWord,
                ),
              ),
              if (ttsHint.isNotEmpty) ...<Widget>[
                const SizedBox(height: 12),
                Text(
                  ttsHint,
                  style: TextStyle(
                    color: AppDesignTokens.textSecondary,
                    fontSize: 12,
                    height: 1.35,
                  ),
                ),
              ],
              if (!chapter.validationPassed) ...<Widget>[
                const SizedBox(height: 12),
                Text(
                  '校验未完全通过，内容仍可阅读；可点右上角重新生成。',
                  style: TextStyle(
                    color: AppDesignTokens.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            decoration: BoxDecoration(
              color: AppDesignTokens.appWhite,
              border: Border(
                top: BorderSide(color: AppDesignTokens.borderGray),
              ),
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: speaking ? onStopSpeak : onSpeak,
                    icon: Icon(speaking ? Icons.stop : Icons.volume_up),
                    label: Text(speaking ? '停止朗读' : '朗读'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppDesignTokens.textPrimary,
                      side: BorderSide(color: AppDesignTokens.borderGray),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: completed || completing ? null : onComplete,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppDesignTokens.navAccent,
                      foregroundColor: AppDesignTokens.onAccent,
                    ),
                    child: Text(
                      completed
                          ? '已读完'
                          : completing
                          ? '记录中…'
                          : '读完 · 回流复习',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _HighlightedContent extends StatefulWidget {
  const _HighlightedContent({
    required this.content,
    required this.targetWords,
    required this.onTapWord,
  });

  final String content;
  final Set<String> targetWords;
  final Future<void> Function(String word) onTapWord;

  @override
  State<_HighlightedContent> createState() => _HighlightedContentState();
}

class _HighlightedContentState extends State<_HighlightedContent> {
  late final List<InlineSpan> _spans;
  final List<TapGestureRecognizer> _recognizers = <TapGestureRecognizer>[];

  @override
  void initState() {
    super.initState();
    _spans = _buildSpans();
  }

  @override
  void didUpdateWidget(covariant _HighlightedContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.content != widget.content ||
        oldWidget.targetWords != widget.targetWords) {
      for (final TapGestureRecognizer r in _recognizers) {
        r.dispose();
      }
      _recognizers.clear();
      _spans = _buildSpans();
    }
  }

  @override
  void dispose() {
    for (final TapGestureRecognizer r in _recognizers) {
      r.dispose();
    }
    super.dispose();
  }

  List<InlineSpan> _buildSpans() {
    final String text = widget.content;
    final RegExp bold = RegExp(r"\*\*([A-Za-z][A-Za-z']*)\*\*");
    final List<InlineSpan> spans = <InlineSpan>[];
    int cursor = 0;
    for (final RegExpMatch m in bold.allMatches(text)) {
      if (m.start > cursor) {
        spans.add(
          TextSpan(
            text: text.substring(cursor, m.start),
            style: TextStyle(
              color: AppDesignTokens.textPrimary,
              fontSize: 17,
              height: 1.65,
            ),
          ),
        );
      }
      final String word = m.group(1) ?? '';
      final TapGestureRecognizer recognizer = TapGestureRecognizer()
        ..onTap = () => unawaited(widget.onTapWord(word));
      _recognizers.add(recognizer);
      spans.add(
        TextSpan(
          text: word,
          recognizer: recognizer,
          style: TextStyle(
            color: AppDesignTokens.navAccent,
            fontSize: 17,
            height: 1.65,
            fontWeight: FontWeight.w900,
            decoration: TextDecoration.underline,
            decorationColor: AppDesignTokens.navAccent.withValues(alpha: 0.45),
          ),
        ),
      );
      cursor = m.end;
    }
    if (cursor < text.length) {
      spans.add(
        TextSpan(
          text: text.substring(cursor),
          style: TextStyle(
            color: AppDesignTokens.textPrimary,
            fontSize: 17,
            height: 1.65,
          ),
        ),
      );
    }
    if (spans.isEmpty) {
      spans.add(
        TextSpan(
          text: text,
          style: TextStyle(
            color: AppDesignTokens.textPrimary,
            fontSize: 17,
            height: 1.65,
          ),
        ),
      );
    }
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    return Text.rich(TextSpan(children: _spans));
  }
}
