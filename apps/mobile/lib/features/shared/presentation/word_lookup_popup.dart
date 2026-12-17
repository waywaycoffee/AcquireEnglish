import '../../phrases/presentation/chunk_studio.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../daily_review/presentation/word_occurrences_sheet.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ai_tutor/presentation/immersive_tutor_launch.dart';
import '../../authentication/presentation/auth_session.dart';
import '../../flashcards/domain/flashcard_models.dart';
import '../../flashcards/flashcards_providers.dart';
import '../../phrases/presentation/phrase_book_provider.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../words/presentation/word_book_provider.dart';
import '../../words/presentation/widgets/phonics_syllable_blocks.dart';
import '../../words/presentation/widgets/word_root_breakdown_panel.dart';
import '../data/word_lookup_service.dart';
import '../data/word_pronunciation_service.dart';
import '../domain/word_lookup_entry.dart';
import 'pad/app_design_tokens.dart';

String? localPhraseGloss(String word, String sentence) {
  if (word.trim().toLowerCase() != 'even') return null;
  final text = sentence.toLowerCase().replaceAll('’', "'");
  if (RegExp(r'\beven\b').allMatches(text).length != 1) return null;
  if (RegExp(r"\b(?:not|[a-z]+n't)\s+even\s+(?:an?|the|one)\b").hasMatch(text)) {
    return 'adv. 甚至，连……都不';
  }
  return null;
}

class WordLookupPopupCard extends ConsumerStatefulWidget {
  const WordLookupPopupCard({
    required this.rawWord,
    required this.contextSentence,
    required this.onClose,
    this.onCollect,
    this.onFavorite,
    this.flashcardModule = 'vocab',
    this.flashcardRefId = '',
    this.onPronounce,
    this.episodeId,
    this.contextTime,
    this.fallbackDefinitionCn,
    this.showAbove = false,
    this.showSide = false,
    this.showRight = false,
    this.maxHeight,
    /// When false, never fall back to on-device / ad-hoc CosyVoice synthesis.
    /// Reading books (绿野仙踪等) must stay on server book-voice packs only.
    this.allowSynthesisFallback = true,
    /// Optional host override (e.g. reading uses Aliyun book voice).
    this.pronounceOverride,
    super.key,
  });

  static const double preferredWidth = 392;

  final String rawWord;
  final String contextSentence;
  final VoidCallback onClose;
  final VoidCallback? onCollect;

  /// Called with the card's Chinese definition when favoriting to 单词本.
  final void Function(String? definitionCn)? onFavorite;

  /// 收进单词闪卡池时记录的来源模块：vocab / video / reading / grammar。
  final String flashcardModule;
  final String flashcardRefId;
  final VoidCallback? onPronounce;
  final String? episodeId;
  final String? contextTime;
  final String? fallbackDefinitionCn;
  final bool showAbove;
  final bool showSide;
  final bool showRight;
  final double? maxHeight;
  final bool allowSynthesisFallback;
  final Future<void> Function(String text, {String language})? pronounceOverride;

  @override
  ConsumerState<WordLookupPopupCard> createState() =>
      _WordLookupPopupCardState();
}

class _WordLookupPopupCardState extends ConsumerState<WordLookupPopupCard> {
  WordLookupEntry? _entry;
  String? _errorMessage;
  bool _isLoading = true;
  int _lookupGeneration = 0;
  Timer? _lookupTimeout;
  bool _isPronouncing = false;

  @override
  void initState() {
    super.initState();
    _loadEntry();
  }

  @override
  void didUpdateWidget(covariant WordLookupPopupCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.rawWord != widget.rawWord ||
        oldWidget.contextSentence != widget.contextSentence ||
        oldWidget.fallbackDefinitionCn != widget.fallbackDefinitionCn) {
      _loadEntry();
    }
  }

  @override
  void dispose() {
    _lookupTimeout?.cancel();
    super.dispose();
  }

  Future<void> _loadEntry() async {
    final int generation = ++_lookupGeneration;
    _lookupTimeout?.cancel();
    _lookupTimeout = Timer(const Duration(seconds: 15), () {
      if (!mounted || generation != _lookupGeneration) return;
      _lookupGeneration++;
      setState(() {
        _entry = null;
        _isLoading = false;
        _errorMessage = '查词超时，请稍后重试。';
      });
    });
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final LearningSettingsState settings = ref.read(learningSettingsProvider);
    try {
      final WordLookupEntry entry = await ref
          .read(wordLookupServiceProvider)
          .lookupWord(
            rawWord: widget.rawWord,
            contextSentence: widget.contextSentence,
            settings: settings,
          );
      final String fallbackDefinition =
          widget.fallbackDefinitionCn?.trim() ?? '';
      final WordLookupEntry resolvedEntry =
          entry.sourceLabel == '未配置' && fallbackDefinition.isNotEmpty
          ? WordLookupEntry(
              word: entry.word,
              phonetic: entry.phonetic,
              type: entry.type,
              definitionEn: '',
              usageEn: entry.usageEn,
              exampleSentenceEn: '',
              definitionCn: fallbackDefinition,
              sourceLabel: '字幕词义',
              contextMeaningCn: fallbackDefinition,
            )
          : entry;
      if (!mounted || generation != _lookupGeneration) {
        return;
      }
      _lookupTimeout?.cancel();
      setState(() {
        _entry = resolvedEntry;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted || generation != _lookupGeneration) {
        return;
      }
      _lookupTimeout?.cancel();
      setState(() {
        _entry = null;
        _isLoading = false;
        _errorMessage = '查词失败，请稍后重试。';
      });
    }
  }

  Future<void> _handlePronounce(
    String text, {
    String language = 'en-US',
    bool preferSource = false,
  }) async {
    final WordLookupEntry? entry = _entry;
    if (_isPronouncing) {
      return;
    }

    setState(() {
      _isPronouncing = true;
    });
    // Notify host (e.g. stop video / in-flight reading audio). Must not speak.
    widget.onPronounce?.call();

    try {
      final Future<void> Function(String text, {String language})? overrideSpeak =
          widget.pronounceOverride;
      if (overrideSpeak != null) {
        await overrideSpeak(text, language: language);
      } else {
        final WordPronunciationService pronunciation = ref.read(
          wordPronunciationServiceProvider,
        );
        await pronunciation.stop();
        await pronunciation.speak(
          text,
          language: language,
          recordedUrl:
              language == 'en-US' && text.trim().toLowerCase() == entry?.word
              ? entry?.audioUrl
              : null,
          allowSynthesisFallback: widget.allowSynthesisFallback,
          forceCloud: !widget.allowSynthesisFallback,
        );
      }
    } on WordPronunciationException catch (error) {
      if (mounted) {
        _showMessage(error.message);
      }
    } catch (_) {
      if (mounted) {
        _showMessage(const WordPronunciationException().message);
      }
    } finally {
      if (mounted) {
        setState(() {
          _isPronouncing = false;
        });
      }
    }
  }

  bool get isInFlashcard => ref
      .watch(flashcardPoolProvider)
      .words
      .any((PoolWord item) => item.lemma == normalizeLexeme(widget.rawWord));

  String get _selectedGloss {
    final entry = _entry;
    final context = widget.contextSentence.trim();
    final contextual = entry?.contextMeaningCn?.trim() ?? '';
    if (context.isNotEmpty && contextual.isNotEmpty &&
        entry?.exampleSentenceEn.trim() == context) return contextual;
    final phrase = localPhraseGloss(widget.rawWord, context);
    if (phrase != null) return phrase;
    final fallback = widget.fallbackDefinitionCn?.trim() ?? '';
    if (entry == null || entry.sourceLabel == '未配置') return fallback;
    final definition = entry.definitionCn.trim();
    return definition.isEmpty ? fallback : definition;
  }

  Future<void> _collectToFlashcard() async {
    final String gloss = _selectedGloss;
    final bool ok = await ref
        .read(flashcardPoolProvider.notifier)
        .collect(
          lemma: normalizeLexeme(widget.rawWord),
          ipa: (_entry?.phonetic ?? '').trim(),
          gloss: gloss,
          module: widget.flashcardModule,
          refId: widget.flashcardRefId,
        );
    _showMessage(ok ? '已收进词袋' : '收藏失败，检查网络后重试');
  }

  @override
  Widget build(BuildContext context) {
    final String word = normalizeLexeme(widget.rawWord);
    final bool isFavorite =
        widget.onFavorite != null &&
        ref.watch(
          wordBookProvider.select(
            (List<WordEntry> entries) => entries.any(
              (WordEntry entry) => entry.word == word && entry.favorite,
            ),
          ),
        );
    final String sentence = widget.contextSentence.trim().toLowerCase();
    final PhraseEntry? collectedPhrase = widget.onCollect == null
        ? null
        : ref.watch(
            phraseBookProvider.select(
              (List<PhraseEntry> entries) => entries
                  .where(
                    (PhraseEntry entry) =>
                        entry.english.trim().toLowerCase() == sentence &&
                        (widget.episodeId == null ||
                            entry.episodeId == widget.episodeId) &&
                        (widget.contextTime == null ||
                            entry.time == widget.contextTime),
                  )
                  .firstOrNull,
            ),
          );
    final bool isCollected = collectedPhrase != null;
    final bool loggedIn = ref.watch(authSessionProvider).isLoggedIn;
    final Widget body;
    if (_isLoading) {
      body = const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(child: CircularProgressIndicator()),
      );
    } else if (_errorMessage != null) {
      body = Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(
          _errorMessage!,
          style: TextStyle(height: 1.45, color: AppDesignTokens.textSecondary),
        ),
      );
    } else if (_entry != null) {
      final WordEntry? bookEntry = ref.watch(
        wordBookProvider.select(
          (List<WordEntry> entries) => entries
              .where((WordEntry e) => e.word == word)
              .cast<WordEntry?>()
              .firstOrNull,
        ),
      );
      body = _WordLookupPopupBody(
        entry: _entry!,
        contextSentence: widget.contextSentence,
        isPronouncing: _isPronouncing,
        onPronounce: _handlePronounce,
        analysisCn: bookEntry?.analysisCn,
        mnemonicCn: bookEntry?.mnemonicCn,
        rootsAffixesCn: bookEntry?.rootsAffixesCn,
      );
    } else {
      body = const SizedBox.shrink();
    }
    final Widget details = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (word.isNotEmpty && !widget.rawWord.trim().contains(' '))
          Wrap(children: [
            if (isFavorite)
              TextButton.icon(
                icon: const Icon(Icons.school_outlined, size: 18),
                label: const Text('复习这个词'),
                onPressed: () {
                  final GoRouter router = GoRouter.of(context);
                  widget.onClose();
                  router.push(Uri(path: '/review/session', queryParameters: {
                    'kind': 'word', 'practice': '1', 'focus': word,
                  }).toString());
                },
              ),
            TextButton.icon(
              icon: const Icon(Icons.hub_outlined, size: 18),
              label: const Text('已学原句'),
              onPressed: () {
                // The dictionary overlay disappears before the reader route opens.
                // Keep a stable navigator context for the sheet's async result.
                final BuildContext host = Navigator.of(context).context;
                widget.onClose();
                unawaited(showWordOccurrences(host, ref, word));
              },
            ),
          ]),
        ChunkContextLink(sentence: widget.contextSentence, focus: widget.rawWord,
            episode: widget.episodeId, time: widget.contextTime),
        PhonicsSyllableBlocks(
          word: _entry?.word ?? widget.rawWord,
          compact: true,
        ),
        const SizedBox(height: 8),
        body,
        const SizedBox(height: 8),
        WordRootBreakdownPanel(
          word: _entry?.word ?? widget.rawWord,
          compact: true,
        ),
      ],
    );
    final Widget content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        FittedBox(
          fit: BoxFit.scaleDown,
          child: ColoredVowelHeadword(
            word: _entry?.word ?? widget.rawWord,
            textAlign: TextAlign.start,
            enableSyllableToggle: true,
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            if (loggedIn)
              IconButton(
                tooltip: '记 tutor 难词',
                onPressed: () async {
                  final bool ok = await markTutorHardWordFromRef(
                    ref,
                    word: widget.rawWord,
                    materialId: widget.episodeId ?? '',
                  );
                  if (!context.mounted) return;
                  _showMessage(ok ? '已记难词' : '记难词失败，请稍后重试');
                },
                visualDensity: VisualDensity.compact,
                iconSize: 20,
                icon: Icon(
                  Icons.flag_outlined,
                  color: AppDesignTokens.dangerText,
                ),
              ),
            if (widget.onFavorite != null)
              IconButton(
                tooltip: isFavorite ? '取消收藏' : '收藏到单词本',
                onPressed: () {
                  if (isFavorite) {
                    ref.read(wordBookProvider.notifier).toggleFavorite(word);
                    _showMessage('已从单词本取消收藏');
                  } else {
                    final gloss = _selectedGloss;
                    widget.onFavorite!(gloss.isEmpty ? null : gloss);
                  }
                },
                isSelected: isFavorite,
                color: isFavorite
                    ? AppDesignTokens.brandGreenDark
                    : AppDesignTokens.textSecondary,
                style: IconButton.styleFrom(
                  backgroundColor: isFavorite ? const Color(0xFFEAF5E5) : null,
                ),
                visualDensity: VisualDensity.compact,
                iconSize: 20,
                icon: Icon(isFavorite ? Icons.bookmark : Icons.bookmark_border),
              ),
            IconButton(
              tooltip: isInFlashcard ? '已在词袋' : '收进词袋',
              onPressed: isInFlashcard ? null : _collectToFlashcard,
              isSelected: isInFlashcard,
              color: isInFlashcard
                  ? AppDesignTokens.brandGreenDark
                  : AppDesignTokens.textSecondary,
              style: IconButton.styleFrom(
                backgroundColor: isInFlashcard ? const Color(0xFFEAF5E5) : null,
              ),
              visualDensity: VisualDensity.compact,
              iconSize: 20,
              icon: Icon(
                isInFlashcard ? Icons.style : Icons.style_outlined,
              ),
            ),
            if (widget.onCollect != null)
              IconButton(
                tooltip: isCollected ? '从短语库移除' : '加入短语库',
                onPressed: () {
                  if (collectedPhrase != null) {
                    ref
                        .read(phraseBookProvider.notifier)
                        .deletePhrase(collectedPhrase.id);
                    _showMessage('已从短语库移除');
                  } else {
                    widget.onCollect!();
                  }
                },
                isSelected: isCollected,
                color: isCollected
                    ? AppDesignTokens.brandGreenDark
                    : AppDesignTokens.textSecondary,
                style: IconButton.styleFrom(
                  backgroundColor: isCollected ? const Color(0xFFEAF5E5) : null,
                ),
                visualDensity: VisualDensity.compact,
                iconSize: 20,
                icon: Icon(
                  isCollected
                      ? Icons.library_add_check
                      : Icons.library_add_outlined,
                ),
              ),
            IconButton(
              tooltip: _isPronouncing
                  ? '播放中...'
                  : ((_entry?.audioUrl ?? '').trim().isNotEmpty
                        ? '词库发音'
                        : '播放发音'),
              onPressed: _isPronouncing
                  ? null
                  : () => _handlePronounce(_entry?.word ?? widget.rawWord),
              visualDensity: VisualDensity.compact,
              iconSize: 20,
              disabledColor: _isPronouncing
                  ? AppDesignTokens.brandGreenDark
                  : null,
              style: IconButton.styleFrom(
                backgroundColor: _isPronouncing
                    ? const Color(0xFFEAF5E5)
                    : ((_entry?.audioUrl ?? '').trim().isNotEmpty
                          ? const Color(0xFFEAF5E5)
                          : null),
              ),
              icon: Icon(
                _isPronouncing
                    ? Icons.graphic_eq_rounded
                    : Icons.volume_up_rounded,
                color: (_entry?.audioUrl ?? '').trim().isNotEmpty
                    ? AppDesignTokens.brandGreenDark
                    : null,
              ),
            ),
            IconButton(
              onPressed: widget.onClose,
              tooltip: '关闭',
              visualDensity: VisualDensity.compact,
              iconSize: 20,
              icon: const Icon(Icons.close_rounded),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (widget.maxHeight == null)
          details
        else
          Flexible(child: SingleChildScrollView(child: details)),
      ],
    );

    return Container(
      key: const ValueKey<String>('word-lookup-popup-card'),
      constraints: BoxConstraints(
        maxWidth: WordLookupPopupCard.preferredWidth,
        maxHeight: widget.maxHeight ?? double.infinity,
      ),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFE1E7E1)),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x1A000000),
            blurRadius: 18,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: content,
    );
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

class _WordLookupPopupBody extends StatelessWidget {
  const _WordLookupPopupBody({
    required this.entry,
    required this.contextSentence,
    required this.isPronouncing,
    required this.onPronounce,
    this.analysisCn,
    this.mnemonicCn,
    this.rootsAffixesCn,
  });

  final WordLookupEntry entry;
  final String contextSentence;
  final bool isPronouncing;
  final Future<void> Function(String text, {String language, bool preferSource})
  onPronounce;
  final String? analysisCn;
  final String? mnemonicCn;
  final String? rootsAffixesCn;

  @override
  Widget build(BuildContext context) {
    final String englishDefinition = _englishDefinition(entry);
    final String usageNote = _usageNote(entry);
    final String exampleSentence = _exampleSentence(entry);
    final String trimmedContext = contextSentence.trim();
    final String? contextMeaning = _contextMeaning(entry);
    final chinese = contextMeaning != null && contextMeaning != entry.definitionCn
        ? [contextMeaning, entry.definitionCn].join('\n')
        : entry.definitionCn;
    final bool hasEnglishExplanation = englishDefinition.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            if (entry.phonetic.trim().isNotEmpty)
              _InfoChip(
                label: entry.phonetic.trim(),
                foregroundColor: AppDesignTokens.textSecondary,
                backgroundColor: const Color(0xFFF4F6F4),
              ),
            if (entry.type.isNotEmpty)
              _InfoChip(
                label: entry.type,
                foregroundColor: AppDesignTokens.textSecondary,
                backgroundColor: const Color(0xFFF4F6F4),
              ),
            if (entry.level?.isNotEmpty ?? false)
              _InfoChip(
                label: '${entry.level} · 词频估算',
                foregroundColor: AppDesignTokens.brandGreenDark,
                backgroundColor: const Color(0xFFF2FBEA),
              ),
          ],
        ),
        const SizedBox(height: 14),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _MeaningCard(
              label: '中文义项',
              pronunciationKey: const ValueKey<String>(
                'word-lookup-pronounce-cn',
              ),
              backgroundColor: const Color(0xFFF2FBEA),
              labelColor: AppDesignTokens.brandGreenDark,
              onPronounce: () {
                onPronounce(chinese, language: 'zh-CN');
              },
              child: Text(
                chinese,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  height: 1.35,
                  color: AppDesignTokens.textPrimary,
                ),
              ),
            ),
            if (hasEnglishExplanation) ...<Widget>[
              const SizedBox(height: 10),
              _MeaningCard(
                label: '英文说明',
                pronunciationKey: const ValueKey<String>(
                  'word-lookup-pronounce-en',
                ),
                backgroundColor: const Color(0xFFF7F8FA),
                labelColor: AppDesignTokens.textSecondary,
                onPronounce: () {
                  onPronounce(
                    <String>[
                      englishDefinition,
                      if (usageNote.isNotEmpty) usageNote,
                    ].join('\n\n'),
                  );
                },
                child: Text(
                  <String>[
                    englishDefinition,
                    if (usageNote.isNotEmpty) usageNote,
                  ].join('\n\n'),
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    height: 1.45,
                    color: AppDesignTokens.textPrimary,
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 12),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppDesignTokens.softWhite,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      contextMeaning != null &&
                              contextMeaning != entry.definitionCn
                          ? '当前句子里更接近'
                          : '原句上下文',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppDesignTokens.textSecondary,
                      ),
                    ),
                  ),
                  _PronounceIconButton(
                    key: const ValueKey<String>(
                      'word-lookup-pronounce-context',
                    ),
                    onPressed: isPronouncing
                        ? null
                        : () {
                            onPronounce(
                              trimmedContext.isNotEmpty
                                  ? trimmedContext
                                  : usageNote,
                            );
                          },
                  ),
                ],
              ),
              if (contextMeaning != null &&
                  contextMeaning != entry.definitionCn) ...<Widget>[
                const SizedBox(height: 6),
                Text(
                  contextMeaning,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    height: 1.4,
                    color: AppDesignTokens.textPrimary,
                  ),
                ),
              ],
              if (trimmedContext.isNotEmpty) ...<Widget>[
                const SizedBox(height: 8),
                Text(
                  trimmedContext,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.5,
                    color: AppDesignTokens.textSecondary,
                  ),
                ),
              ] else if (!hasEnglishExplanation &&
                  usageNote.isNotEmpty) ...<Widget>[
                const SizedBox(height: 8),
                Text(
                  usageNote,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.5,
                    color: AppDesignTokens.textSecondary,
                  ),
                ),
              ],
              if (exampleSentence.isNotEmpty) ...<Widget>[
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        entry.exampleCredit == null ? '新句子' : '词库例句',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppDesignTokens.textSecondary,
                        ),
                      ),
                    ),
                    _PronounceIconButton(
                      key: const ValueKey<String>(
                        'word-lookup-pronounce-example',
                      ),
                      onPressed: isPronouncing
                          ? null
                          : () {
                              onPronounce(exampleSentence);
                            },
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  exampleSentence,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.5,
                    color: AppDesignTokens.textPrimary,
                  ),
                ),
              ],
            ],
          ),
        ),
        if ((analysisCn ?? '').trim().isNotEmpty ||
            (mnemonicCn ?? '').trim().isNotEmpty ||
            (rootsAffixesCn ?? '').trim().isNotEmpty) ...<Widget>[
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFF2FBEA),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '单词解析',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: AppDesignTokens.brandGreenDark,
                  ),
                ),
                if ((analysisCn ?? '').trim().isNotEmpty) ...<Widget>[
                  const SizedBox(height: 6),
                  Text(
                    analysisCn!.trim(),
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.45,
                      fontWeight: FontWeight.w600,
                      color: AppDesignTokens.textPrimary,
                    ),
                  ),
                ],
                if ((rootsAffixesCn ?? '').trim().isNotEmpty) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    '词根词缀：${rootsAffixesCn!.trim()}',
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.4,
                      color: AppDesignTokens.textSecondary,
                    ),
                  ),
                ],
                if ((mnemonicCn ?? '').trim().isNotEmpty) ...<Widget>[
                  const SizedBox(height: 6),
                  Text(
                    '助记：${mnemonicCn!.trim()}',
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.4,
                      color: AppDesignTokens.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
        if (entry.exampleCredit != null && exampleSentence.isNotEmpty)
          SelectableText(
            entry.exampleCredit!,
            style: const TextStyle(fontSize: 11),
          ),
        const SizedBox(height: 8),
        Text(
          '来源：${entry.sourceLabel}',
          style: TextStyle(fontSize: 12, color: AppDesignTokens.textSecondary),
        ),
      ],
    );
  }

  String _englishDefinition(WordLookupEntry entry) {
    return entry.definitionEn.trim();
  }

  String _usageNote(WordLookupEntry entry) {
    final String value = entry.usageEn.trim();
    if (value.startsWith('Context: ')) {
      return value.substring('Context: '.length).trim();
    }
    return value;
  }

  String _exampleSentence(WordLookupEntry entry) {
    return entry.exampleSentenceEn.trim();
  }

  String? _contextMeaning(WordLookupEntry entry) {
    final String? value = entry.contextMeaningCn?.trim();
    if (value == null || value.isEmpty || contextSentence.trim().isEmpty || entry.exampleSentenceEn.trim() != contextSentence.trim()) {
      return localPhraseGloss(entry.word, contextSentence);
    }
    return value;
  }
}

class _MeaningCard extends StatelessWidget {
  const _MeaningCard({
    required this.label,
    required this.backgroundColor,
    required this.labelColor,
    required this.child,
    this.pronunciationKey,
    this.onPronounce,
  });

  final String label;
  final Color backgroundColor;
  final Color labelColor;
  final Widget child;
  final Key? pronunciationKey;
  final VoidCallback? onPronounce;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppDesignTokens.isDark
            ? AppDesignTokens.softWhite
            : backgroundColor,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: labelColor,
                  ),
                ),
              ),
              _PronounceIconButton(
                key: pronunciationKey,
                onPressed: onPronounce,
              ),
            ],
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}

class _PronounceIconButton extends StatelessWidget {
  const _PronounceIconButton({this.onPressed, super.key});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 32,
      height: 32,
      child: IconButton(
        onPressed: onPressed,
        padding: EdgeInsets.zero,
        visualDensity: VisualDensity.compact,
        tooltip: '朗读',
        icon: const Icon(
          Icons.volume_up_rounded,
          size: 18,
          color: AppDesignTokens.primaryBlueDark,
        ),
      ),
    );
  }
}

class _InfoChip extends StatelessWidget {
  const _InfoChip({
    required this.label,
    required this.foregroundColor,
    required this.backgroundColor,
  });

  final String label;
  final Color foregroundColor;
  final Color backgroundColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppDesignTokens.isDark
            ? AppDesignTokens.softWhite
            : backgroundColor,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: foregroundColor,
        ),
      ),
    );
  }
}
