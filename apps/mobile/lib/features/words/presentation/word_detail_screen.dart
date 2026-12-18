import '../../shared/presentation/study_motion.dart';
import '../../phrases/presentation/chunk_studio.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../router/app_router.dart';
import '../../digital_human/presentation/guided_lesson_layer.dart';
import '../../digital_human/presentation/widgets/word_phoneme_hint.dart';
import '../../library/presentation/course_directory_relink.dart';
import '../../library/presentation/library_catalog_provider.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../shared/data/word_lookup_service.dart';
import '../../shared/data/word_pronunciation_service.dart';
import '../../shared/domain/subtitle_letter_case.dart';
import '../../shared/domain/word_lookup_entry.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../daily_review/domain/daily_review.dart';
import '../../daily_review/domain/review_source_factory.dart';
import '../../daily_review/presentation/widgets/rich_word_card_panel.dart';
import '../data/offline_word_dictionary.dart';
import '../data/vocab_card_enrichment_service.dart';
import '../domain/word_morphology.dart';
import 'word_book_provider.dart';
import 'word_clip_launch.dart';
import 'word_context_progress.dart';
import 'word_video_relink.dart';
import 'widgets/atlas/atlas_media_index.dart';
import 'widgets/phonics_syllable_blocks.dart';
import 'widgets/word_root_breakdown_panel.dart';

class WordDetailDialog extends ConsumerStatefulWidget {
  const WordDetailDialog({required this.word, super.key});

  final String word;

  @override
  ConsumerState<WordDetailDialog> createState() => _WordDetailDialogState();
}

class _WordDetailDialogState extends ConsumerState<WordDetailDialog> {
  OfflineWordDefinition? _offlineDefinition;
  WordLookupEntry? _publicEntry;
  bool _loadingOfflineDefinition = true;
  bool _translatingWithApi = false;
  bool _enriching = false;
  String? _speakingText;
  bool _openingVideo = false;
  final Set<String> _translatingContextKeys = <String>{};

  @override
  void initState() {
    super.initState();
    _loadOfflineDefinition();
    unawaited(_loadPublicEntry());
  }

  Future<void> _ensureEnrichment({bool force = false}) async {
    WordEntry? entry;
    for (final WordEntry item in ref.read(wordBookProvider)) {
      if (item.word == widget.word) {
        entry = item;
        break;
      }
    }
    if (entry == null || !entry.favorite) {
      return;
    }
    if (!force &&
        entry.enrichmentStatus == VocabEnrichmentStatus.ready &&
        (entry.mnemonicCn ?? '').trim().isNotEmpty) {
      return;
    }
    if (_enriching) {
      return;
    }
    setState(() => _enriching = true);
    await ref
        .read(vocabCardEnrichmentServiceProvider)
        .enrichFavorite(
          rawWord: entry.word,
          contextSentence: entry.sourceSentence,
          contextChinese: entry.sourceSentenceCn,
          force: force,
        );
    if (mounted) {
      setState(() => _enriching = false);
    }
  }

  Future<void> _loadOfflineDefinition() async {
    final OfflineWordDefinition? definition = await ref
        .read(offlineWordDictionaryProvider)
        .lookup(widget.word);
    if (mounted) {
      setState(() {
        _offlineDefinition = definition;
        _loadingOfflineDefinition = false;
      });
    }
  }

  Future<void> _loadPublicEntry() async {
    final WordLookupEntry? entry = await ref
        .read(wordLookupServiceProvider)
        .publicLookup
        ?.call(widget.word, ref.read(learningSettingsProvider));
    if (!mounted) return;
    if (entry != null) setState(() => _publicEntry = entry);
    if (entry == null ||
        (entry.definitionCn.isEmpty && entry.definitionEn.isEmpty)) {
      await _ensureEnrichment();
    }
  }

  Future<void> _translateWithApi(WordEntry entry) async {
    if (_translatingWithApi) return;
    setState(() => _translatingWithApi = true);
    final WordLookupEntry result = await ref
        .read(wordLookupServiceProvider)
        .lookupWord(
          rawWord: entry.word,
          contextSentence: entry.sourceSentence,
          settings: ref.read(learningSettingsProvider),
        );
    if (!mounted) return;
    if (result.sourceLabel == '未配置' || result.definitionCn.trim().isEmpty) {
      _showMessage(result.definitionCn);
    } else {
      ref
          .read(wordBookProvider.notifier)
          .setDefinition(entry.word, result.definitionCn);
    }
    setState(() => _translatingWithApi = false);
  }

  Future<void> _speakLocale(String text, String language) async {
    if (_speakingText != null) return;
    setState(() => _speakingText = text);
    try {
      await ref.read(wordPronunciationServiceProvider).speak(
            text,
            language: language,
            recordedUrl: text == widget.word ? _publicEntry?.audioUrl : null,
          );
    } on WordPronunciationException catch (error) {
      if (mounted) _showMessage(error.message);
    } catch (_) {
      if (mounted) _showMessage(const WordPronunciationException().message);
    } finally {
      if (mounted) setState(() => _speakingText = null);
    }
  }

  Future<void> _speak(String text) async {
    if (_speakingText != null) return;
    setState(() => _speakingText = text);
    try {
      await ref
          .read(wordPronunciationServiceProvider)
          .speak(
            text,
            recordedUrl: text == widget.word ? _publicEntry?.audioUrl : null,
          );
    } on WordPronunciationException catch (error) {
      if (mounted) _showMessage(error.message);
    } catch (_) {
      if (mounted) _showMessage(const WordPronunciationException().message);
    } finally {
      if (mounted) setState(() => _speakingText = null);
    }
  }

  Future<void> _translateContext(
    WordEntry entry,
    WordOccurrence occurrence,
    WordContext contextItem,
  ) async {
    final String key = '${occurrence.episodeId}:${contextItem.lineKey}';
    if (_translatingContextKeys.contains(key)) return;
    setState(() => _translatingContextKeys.add(key));
    final String? translation = await ref
        .read(wordLookupServiceProvider)
        .translateSentence(
          sentence: contextItem.sentence,
          settings: ref.read(learningSettingsProvider),
        );
    if (!mounted) return;
    if (translation == null) {
      _showMessage('短语翻译失败，请检查翻译 API 设置后重试。');
    } else {
      ref
          .read(wordBookProvider.notifier)
          .setContextTranslation(
            rawWord: entry.word,
            episodeId: occurrence.episodeId,
            lineKey: contextItem.lineKey,
            translation: translation,
          );
    }
    setState(() => _translatingContextKeys.remove(key));
  }

  Future<void> _openVideo(
    WordOccurrence occurrence,
    WordContext contextItem,
  ) async {
    if (_openingVideo) return;
    _openingVideo = true;
    try {
      await _resolveAndOpenVideo(occurrence, contextItem);
    } finally {
      _openingVideo = false;
    }
  }

  Future<void> _resolveAndOpenVideo(
    WordOccurrence occurrence,
    WordContext contextItem,
  ) async {
    final List<WordVideoCandidate> candidates = resolveWordVideoCandidates(
      courses: ref.read(libraryCatalogProvider),
      occurrence: occurrence,
    );
    WordVideoCandidate? target = candidates.length == 1
        ? candidates.single
        : null;
    if (target == null) {
      final List<WordVideoCandidate> options = candidates.isNotEmpty
          ? candidates
          : availableWordVideos(ref.read(libraryCatalogProvider));
      if (options.isEmpty) {
        _showMessage('未找到可播放的视频，请在课程的“资源目录”中重新关联目录。');
        return;
      }
      target = await showDialog<WordVideoCandidate>(
        context: context,
        builder: (BuildContext dialogContext) => SimpleDialog(
          title: const Text('重新关联影片'),
          children: <Widget>[
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 24, vertical: 8),
              child: Text('无法唯一确定原视频，请选择对应剧集。此次关联也会用于该剧集的其他旧生词。'),
            ),
            for (final WordVideoCandidate candidate in options)
              SimpleDialogOption(
                onPressed: () => Navigator.of(dialogContext).pop(candidate),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '${candidate.course.title} · ${candidate.episode.title}',
                    ),
                    Text(
                      candidate.episode.videoAsset!,
                      style: Theme.of(dialogContext).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            SimpleDialogOption(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('取消'),
            ),
          ],
        ),
      );
    }
    if (target == null || !mounted) return;
    final WordVideoCandidate resolved = target;
    try {
      await ref
          .read(wordBookProvider.notifier)
          .relinkEpisode(
            oldEpisodeId: occurrence.episodeId,
            newEpisodeId: resolved.episode.id,
            course: resolved.course.title,
            episode: '第 ${resolved.episode.numberStr} 集',
            videoFileName: resourceFileName(resolved.episode.videoAsset!),
          );
    } catch (_) {
      if (mounted) _showMessage('保存影片关联失败，请重试。');
      return;
    }
    if (!mounted) return;
    final GoRouter router = GoRouter.of(context);
    Navigator.of(context, rootNavigator: true).pop();
    unawaited(
      router.push(
        '/episodes/${Uri.encodeComponent(resolved.episode.id)}?startTime=${Uri.encodeComponent(contextItem.time)}&autoplay=1',
      ),
    );
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final WordEntry? entry = ref
        .watch(wordBookProvider)
        .where((WordEntry item) => item.word == widget.word)
        .firstOrNull;
    if (entry == null) {
      return const Dialog(
        child: Padding(padding: EdgeInsets.all(24), child: Text('该单词已不在单词本中。')),
      );
    }
      final OfflineWordDefinition? offline = _offlineDefinition;
      final String letterCase = ref.watch(learningSettingsProvider).subtitleLetterCase;
      final String gloss = entry.primaryGloss.isNotEmpty
          ? entry.primaryGloss
          : (offline?.translation.trim() ??
                entry.definitionCn?.trim() ??
                entry.offlineDefinitionCn ??
                '');
      final String bookLabel =
          entry.tags.where((String t) => t.trim().isNotEmpty).firstOrNull ??
              '';
      final String atlasImage = resolveAtlasImageUrl(
        lemma: entry.word,
        index: ref.watch(atlasImageIndexProvider),
      );
      final ReviewSource cardSource = reviewSourceForWordCard(
        entry,
        bookLabel: bookLabel.isEmpty ? null : bookLabel,
      ).withImageUrl(atlasImage);
      return Dialog(
      insetPadding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820, maxHeight: 760),
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 8, 4),
              child: Row(
                children: <Widget>[
                  const Expanded(
                    child: Text(
                      '单词详情',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  IconButton(tooltip: '语块情景课', icon: const Icon(Icons.extension_outlined), onPressed: () => openChunkStudio(context, sentence: widget.word, focus: widget.word)),
                  IconButton(
                    tooltip: '关闭',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                children: <Widget>[
                  SceneWordStrip(word: widget.word),
                  RichWordCardPanel(
                    source: cardSource,
                    revealed: true,
                    answer: gloss,
                    speaking: _speakingText != null,
                    onReveal: () {},
                    showRevealControls: false,
                    tabViewHeight: 420,
                    ipa: offline?.phonetic.trim() ??
                        _publicEntry?.phonetic.trim() ??
                        '',
                    cefr: entry.cefr?.trim() ?? '',
                    onSpeakWord: () => _speak(entry.word),
                    onSpeakWordLocale: (String locale) => _speakLocale(
                      entry.word,
                      locale,
                    ),
                    onSpeakSentence: () => _speak(
                      cardSource.english.isNotEmpty
                          ? cardSource.english
                          : entry.word,
                    ),
                    onSpeakText: _speak,
                    onLaunchClip: () => unawaited(
                      launchWordClipForCard(
                        context,
                        ref,
                        word: entry.word,
                      ),
                    ),
                    letterCase: letterCase,
                  ),
                  const SizedBox(height: 12),
                  _WordHeader(
                    entry: entry,
                    definition: offline,
                    publicEntry: _publicEntry,
                    loading: _loadingOfflineDefinition,
                    speaking: _speakingText == entry.word,
                    onSpeak: _speak,
                    onFavorite: (origin) {
                      if (ref
                              .read(wordBookProvider.notifier)
                              .toggleFavorite(entry.word) ==
                          true) {
                        showFavoriteFlight(origin, entry.word);
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  WordPhonemeHint(word: entry.word),
                  WordContextProgress(word: entry.word, showDetails: true),
                  if (wordClipBadgeVisible(entry.word)) ...<Widget>[
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.tonalIcon(
                        onPressed: () => unawaited(
                          launchWordClipForCard(
                            context,
                            ref,
                            word: entry.word,
                          ),
                        ),
                        icon: const Icon(Icons.movie_filter_outlined),
                        label: const Text('看影视例句'),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      OutlinedButton.icon(
                        onPressed: () {
                          final String lemma = entry.word.trim().toLowerCase();
                          final String example = (entry.aiExampleEn ?? '')
                                  .trim()
                                  .isNotEmpty
                              ? entry.aiExampleEn!.trim()
                              : (cardSource.exampleEn.trim().isNotEmpty
                                    ? cardSource.exampleEn.trim()
                                    : cardSource.english.trim());
                          unawaited(
                            showGuidedLessonLayer(
                              context,
                              materialType: 'word',
                              materialId: lemma.isEmpty ? 'library' : lemma,
                              words: lemma.isEmpty
                                  ? const <String>[]
                                  : <String>[lemma],
                              extraContext:
                                  '单词精讲：$lemma'
                                  '${gloss.isEmpty ? '' : ' · $gloss'}'
                                  '${example.isEmpty ? '' : '\n例句：$example'}'
                                  '\n请围绕该词生成讲解→跟读→造句练习，避免无关通用稿。',
                            ),
                          );
                        },
                        icon: const Icon(Icons.record_voice_over_rounded),
                        label: const Text('数字人精讲'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () {
                          final GoRouter router = GoRouter.of(context);
                          final String lemma = entry.word.trim().toLowerCase();
                          Navigator.of(context, rootNavigator: true).pop();
                          router.push(
                            '/ai-tutor/session?mode=ask&companion=ask_anytime'
                            '&material=${Uri.encodeComponent(lemma)}'
                            '&type=word',
                          );
                        },
                        icon: const Icon(Icons.school_rounded),
                        label: const Text('随时问伴读'),
                      ),
                      if (entry.favorite)
                        OutlinedButton.icon(
                          onPressed: () {
                            final GoRouter router = GoRouter.of(context);
                            Navigator.of(context, rootNavigator: true).pop();
                            router.push(
                              '${SGRoute.reviewSession.route}?practice=1&kind=word&focus=${Uri.encodeComponent(entry.word)}',
                            );
                          },
                          icon: const Icon(Icons.style_rounded),
                          label: const Text('复习此词'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Builder(
                    builder: (BuildContext context) {
                      final MorphologyInsight morph =
                          analyzeWordMorphology(entry.word);
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          PhonicsCoachPanel(
                            word: entry.word,
                            speaking: _speakingText != null,
                            onSpeak: _speak,
                          ),
                          const SizedBox(height: 16),
                          WordRootBreakdownPanel(word: entry.word),
                          if ((entry.rootsAffixesCn ?? '').trim().isNotEmpty) ...<Widget>[
                            const SizedBox(height: 12),
                            RootsAffixesCard(
                              affixes: const <AffixHit>[],
                              aiText: entry.rootsAffixesCn ?? '',
                            ),
                          ],
                          const SizedBox(height: 16),
                          EtymologyCard(
                            localHint: morph.etymologyHintCn,
                            aiText: entry.etymologyCn ?? '',
                          ),
                          const SizedBox(height: 16),
                        ],
                      );
                    },
                  ),
                  if (_publicEntry
                      case final WordLookupEntry shared) ...<Widget>[
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('公共词库'),
                      subtitle: SelectableText(
                        <String>[
                          if (shared.definitionCn.isNotEmpty)
                            shared.definitionCn,
                          if (shared.definitionEn.isNotEmpty)
                            shared.definitionEn,
                          if (shared.exampleSentenceEn.isNotEmpty)
                            '例句 · ${shared.exampleSentenceEn}',
                          if (shared.exampleCredit case final String credit)
                            credit,
                        ].join('\n\n'),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  _AiEnrichmentCard(
                    entry: entry,
                    enriching: _enriching,
                    onRegenerate: () =>
                        unawaited(_ensureEnrichment(force: true)),
                  ),
                  const SizedBox(height: 16),
                  _DefinitionCard(
                    offlineDefinition: offline,
                    offlineTranslation: entry.offlineDefinitionCn,
                    apiDefinition: entry.definitionCn,
                    translating: _translatingWithApi,
                    onTranslate: () => _translateWithApi(entry),
                  ),
                  const SizedBox(height: 22),
                  Text(
                    '单词原句 · ${entry.occurrenceCount} 次出现',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 10),
                  _OccurrenceSentenceList(
                    entry: entry,
                    subtitleLetterCase: letterCase,
                    speakingText: _speakingText,
                    translatingContextKeys: _translatingContextKeys,
                    onSpeak: _speak,
                    onOpenVideo: _openVideo,
                    onTranslate: _translateContext,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      );
  }
}

class _WordHeader extends StatelessWidget {
  const _WordHeader({
    required this.entry,
    required this.definition,
    required this.publicEntry,
    required this.loading,
    required this.speaking,
    required this.onSpeak,
    required this.onFavorite,
  });

  final WordEntry entry;
  final OfflineWordDefinition? definition;
  final WordLookupEntry? publicEntry;
  final bool loading;
  final bool speaking;
  final Future<void> Function(String text) onSpeak;
  final ValueChanged<BuildContext> onFavorite;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(22),
    decoration: BoxDecoration(
      color: AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(22),
    ),
    child: Row(
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              ColoredVowelHeadword(
                word: entry.word,
                fontSize: 30,
                textAlign: TextAlign.start,
                enableSyllableToggle: true,
              ),
              const SizedBox(height: 10),
              PhonicsSyllableBlocks(
                word: entry.word,
                compact: true,
                onSegmentTap: (PhonicsSegment seg) {
                  onSpeak(seg.text);
                },
              ),
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  entry.kind.labelCn,
                  style: TextStyle(
                    color: AppDesignTokens.brandGreenDark,
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                  ),
                ),
              ),
              if (loading && publicEntry == null)
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text('正在加载离线词典…'),
                )
              else
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    <String>[
                          publicEntry?.phonetic ?? entry.phonetic ?? '',
                          publicEntry?.type.isNotEmpty == true
                              ? publicEntry!.type
                              : entry.partOfSpeech ?? '',
                          if (publicEntry == null &&
                              (entry.phonetic ?? '').isEmpty)
                            definition?.phonetic ?? '',
                          if (publicEntry?.level?.isNotEmpty ?? false)
                            '${publicEntry!.level} · 词频估算',
                          if ((entry.partOfSpeech ?? '').isEmpty)
                            definition?.partOfSpeech ?? '',
                        ]
                        .where((String item) => item.isNotEmpty)
                        .toSet()
                        .join(' · '),
                    style: TextStyle(color: AppDesignTokens.textSecondary),
                  ),
                ),
            ],
          ),
        ),
        IconButton(
          tooltip: '播放单词发音',
          onPressed: speaking ? null : () => onSpeak(entry.word),
          icon: Icon(
            speaking ? Icons.volume_up_rounded : Icons.volume_up_outlined,
          ),
        ),
        Builder(
          builder: (origin) => IconButton(
            tooltip: entry.favorite ? '取消收藏' : '收藏单词',
            onPressed: () => onFavorite(origin),
            icon: Icon(
              entry.favorite
                  ? Icons.bookmark_rounded
                  : Icons.bookmark_border_rounded,
            ),
          ),
        ),
      ],
    ),
  );
}

class _AiEnrichmentCard extends StatelessWidget {
  const _AiEnrichmentCard({
    required this.entry,
    required this.enriching,
    required this.onRegenerate,
  });

  final WordEntry entry;
  final bool enriching;
  final VoidCallback onRegenerate;

  @override
  Widget build(BuildContext context) {
    final String statusLabel = switch (entry.enrichmentStatus) {
      VocabEnrichmentStatus.pending => 'AI 生成中…',
      VocabEnrichmentStatus.ready => 'AI 词卡已就绪',
      VocabEnrichmentStatus.failed => 'AI 生成失败，可重试',
      VocabEnrichmentStatus.none => '尚未生成 AI 内容',
    };
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFFEFF6FF),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Expanded(
                child: Text(
                  'AI 词卡',
                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
                ),
              ),
              Text(
                enriching ? '生成中…' : statusLabel,
                style: TextStyle(
                  color: AppDesignTokens.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          if ((entry.definitionEn ?? '').trim().isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            const Text('英文释义', style: TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(entry.definitionEn!),
          ],
          if ((entry.analysisCn ?? '').trim().isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            const Text('AI 解析', style: TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(entry.analysisCn!),
          ],
          if ((entry.mnemonicCn ?? '').trim().isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            const Text('AI 助记', style: TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(entry.mnemonicCn!),
          ],
          if ((entry.rootsAffixesCn ?? '').trim().isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            const Text('AI 词根词缀', style: TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(entry.rootsAffixesCn!),
          ],
          if ((entry.etymologyCn ?? '').trim().isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            const Text('AI 词源', style: TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(entry.etymologyCn!),
          ],
          if ((entry.aiExampleEn ?? '').trim().isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            const Text('AI 例句', style: TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(
              entry.aiExampleEn!,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            if ((entry.aiExampleCn ?? '').trim().isNotEmpty) ...<Widget>[
              const SizedBox(height: 4),
              Text(
                entry.aiExampleCn!,
                style: TextStyle(color: AppDesignTokens.textSecondary),
              ),
            ],
          ],
          if ((entry.sourceSentence).trim().isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            const Text('单词原句', style: TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(
              entry.sourceSentence,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            if (entry.sourceSentenceCn.isNotEmpty) ...<Widget>[
              const SizedBox(height: 4),
              Text(
                entry.sourceSentenceCn,
                style: TextStyle(color: AppDesignTokens.textSecondary),
              ),
            ],
          ],
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: enriching ? null : onRegenerate,
            icon: enriching
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.auto_awesome_rounded),
            label: Text(
              enriching ? 'AI 生成中…' : '重新生成 AI 解析 / 助记 / 词根 / 溯源 / 例句',
            ),
          ),
        ],
      ),
    );
  }
}

class _DefinitionCard extends StatelessWidget {
  const _DefinitionCard({
    required this.offlineDefinition,
    required this.offlineTranslation,
    required this.apiDefinition,
    required this.translating,
    required this.onTranslate,
  });

  final OfflineWordDefinition? offlineDefinition;
  final String? offlineTranslation;
  final String? apiDefinition;
  final bool translating;
  final VoidCallback onTranslate;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: const Color(0xFFF2FBEA),
      borderRadius: BorderRadius.circular(18),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const Text('中文释义', style: TextStyle(fontWeight: FontWeight.w900)),
        const SizedBox(height: 8),
        Text(
          apiDefinition?.trim().isNotEmpty == true
              ? apiDefinition!
              : (offlineTranslation ??
                    offlineDefinition?.translation ??
                    '离线词典未收录，可使用 AI 词卡或 API 补充。'),
        ),
        const SizedBox(height: 14),
        OutlinedButton.icon(
          onPressed: translating ? null : onTranslate,
          icon: const Icon(Icons.translate_rounded),
          label: Text(translating ? '翻译中…' : '使用 API 获取语境释义'),
        ),
      ],
    ),
  );
}

class _OccurrenceSentenceList extends StatelessWidget {
  const _OccurrenceSentenceList({
    required this.entry,
    required this.subtitleLetterCase,
    required this.speakingText,
    required this.translatingContextKeys,
    required this.onSpeak,
    required this.onOpenVideo,
    required this.onTranslate,
  });

  final WordEntry entry;
  final String subtitleLetterCase;
  final String? speakingText;
  final Set<String> translatingContextKeys;
  final Future<void> Function(String text) onSpeak;
  final Future<void> Function(
    WordOccurrence occurrence,
    WordContext contextItem,
  ) onOpenVideo;
  final Future<void> Function(
    WordEntry entry,
    WordOccurrence occurrence,
    WordContext contextItem,
  ) onTranslate;

  @override
  Widget build(BuildContext context) {
    final String letterCase = subtitleLetterCase;
    return Column(
      children: <Widget>[
        for (final WordOccurrence occurrence in entry.occurrences)
          for (final WordContext contextItem in occurrence.contexts)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _OccurrenceCard(
                occurrence: occurrence,
                contextItem: contextItem,
                displaySentence: formatSubtitleLetterCase(
                  contextItem.sentence,
                  letterCase,
                ),
                speaking: speakingText == contextItem.sentence,
                onSpeak: () => onSpeak(contextItem.sentence),
                onOpenVideo: () => onOpenVideo(occurrence, contextItem),
                translating: translatingContextKeys.contains(
                  '${occurrence.episodeId}:${contextItem.lineKey}',
                ),
                onTranslate: () => onTranslate(entry, occurrence, contextItem),
              ),
            ),
      ],
    );
  }
}

class _OccurrenceCard extends StatelessWidget {
  const _OccurrenceCard({
    required this.occurrence,
    required this.contextItem,
    required this.displaySentence,
    required this.speaking,
    required this.onSpeak,
    required this.onOpenVideo,
    required this.translating,
    required this.onTranslate,
  });

  final WordOccurrence occurrence;
  final WordContext contextItem;
  final String displaySentence;
  final bool speaking;
  final VoidCallback onSpeak;
  final VoidCallback onOpenVideo;
  final bool translating;
  final VoidCallback onTranslate;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(18),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          '${occurrence.course} · ${occurrence.episode} · ${contextItem.time}',
          style: TextStyle(color: AppDesignTokens.textSecondary),
        ),
        const SizedBox(height: 8),
        Text(
          displaySentence,
          style: TextStyle(
            fontWeight: FontWeight.w800,
            color: AppDesignTokens.textPrimary,
          ),
        ),
        if (contextItem.chinese.isNotEmpty) ...<Widget>[
          const SizedBox(height: 6),
          Text(
            contextItem.chinese,
            style: TextStyle(color: AppDesignTokens.textSecondary),
          ),
        ],
        if (contextItem.apiTranslationCn != null) ...<Widget>[
          const SizedBox(height: 6),
          Text(
            'API：${contextItem.apiTranslationCn}',
            style: const TextStyle(color: AppDesignTokens.primaryBlueDark),
          ),
        ],
        const SizedBox(height: 10),
        Row(
          children: <Widget>[
            Text(
              '此句出现 ${contextItem.count} 次',
              style: const TextStyle(fontSize: 12),
            ),
            const Spacer(),
            TextButton.icon(
              onPressed: speaking ? null : onSpeak,
              icon: const Icon(Icons.volume_up_outlined, size: 18),
              label: const Text('播放短语'),
            ),
            TextButton.icon(
              onPressed: translating ? null : onTranslate,
              icon: const Icon(Icons.translate_rounded, size: 18),
              label: Text(translating ? '翻译中…' : 'API 翻译'),
            ),
            TextButton.icon(
              onPressed: onOpenVideo,
              icon: const Icon(Icons.play_circle_outline_rounded, size: 18),
              label: const Text('跳到影片'),
            ),
          ],
        ),
      ],
    ),
  );
}
