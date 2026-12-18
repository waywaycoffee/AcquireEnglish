import '../../../shared/presentation/study_motion.dart';
import 'package:flutter/material.dart';
import '../../../shared/presentation/card_motion.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../flashcards/presentation/flashcard_collect_chip.dart';
import '../../../navigation/presentation/navigation_destination.dart';
import '../../../shared/domain/subtitle_letter_case.dart';
import '../../../shared/presentation/pad/app_design_tokens.dart';
import '../../../words/data/offline_word_dictionary.dart';
import '../../../words/domain/word_morphology.dart';
import '../../../words/domain/word_root_models.dart';
import '../../../words/presentation/widgets/atlas/atlas_illustration_card.dart';
import '../../../words/presentation/widgets/atlas/atlas_network_image.dart';
import '../../../words/presentation/word_root_provider.dart';
import '../../../words/data/word_root_catalog.dart';
import '../../domain/daily_review.dart';

bool _isFrequencyBand(String raw) => RegExp(
      r'^(学龄前|小学|中学|高考|四级|六级|考研|托福|雅思)',
    ).hasMatch(raw.trim());

/// Rich word card — 精讲｜例句/影视｜词根联想｜拼读（复习与背词共用）。
/// Visual chrome locked to `design/exports/word_card_rich/01_tab_jingjiang.png`.
class RichWordCardPanel extends ConsumerStatefulWidget {
  const RichWordCardPanel({
    required this.source,
    required this.revealed,
    required this.answer,
    required this.speaking,
    required this.onReveal,
    required this.onSpeakWord,
    required this.onSpeakSentence,
    required this.onLaunchClip,
    required this.letterCase,
    required this.onSpeakText,
    this.onSelectRelatedSource,
    this.ipa = '',
    this.cefr = '',
    this.nextReviewLabel = '',
    this.shadowingStatLabel = '',
    this.onSpeakWordLocale,
    this.onAssessPronunciation,
    this.onSpellPractice,
    this.showRevealControls = true,
    this.tabViewHeight = 420,
    this.progressLabel = '',
    super.key,
  });

  final ReviewSource source;
  final bool revealed;
  final String answer;
  final bool speaking;
  final VoidCallback onReveal;
  final Future<void> Function() onSpeakWord;
  final Future<void> Function() onSpeakSentence;
  final VoidCallback onLaunchClip;
  final String letterCase;
  final Future<void> Function(String text) onSpeakText;
  final void Function(ReviewSourceLink link)? onSelectRelatedSource;
  final String ipa;
  final String cefr;
  final String nextReviewLabel;
  final String shadowingStatLabel;
  final Future<void> Function(String locale)? onSpeakWordLocale;
  final VoidCallback? onAssessPronunciation;
  final VoidCallback? onSpellPractice;
  final bool showRevealControls;
  final double tabViewHeight;

  /// Optional stage progress for the book badge, e.g. `认 · 3/8`.
  final String progressLabel;

  static const List<String> tabLabels = <String>[
    '精讲',
    '例句/影视',
    '词根联想',
    '拼读',
  ];

  @override
  ConsumerState<RichWordCardPanel> createState() => _RichWordCardPanelState();
}

class _RichWordCardPanelState extends ConsumerState<RichWordCardPanel>
    with SingleTickerProviderStateMixin {
  late TabController _tabs;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(
      length: RichWordCardPanel.tabLabels.length,
      vsync: this,
    );
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant RichWordCardPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source.key != widget.source.key) {
      _tabs.index = 0;
    }
  }

  bool get _hasClipContext =>
      widget.source.english.trim().isNotEmpty ||
      (widget.source.episodeId?.trim().isNotEmpty ?? false) ||
      widget.source.relatedSources.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final String lemma = widget.source.question.trim();
    final String gloss = widget.answer.trim();
    final MorphologyInsight? morphology =
        lemma.isNotEmpty ? analyzeWordMorphology(lemma) : null;

    final OfflineWordDictionary dictionary =
        ref.watch(offlineWordDictionaryProvider);
    final OfflineWordDefinition? dict = dictionary.lookupSync(lemma);
    final String ipa = widget.ipa.trim().isNotEmpty
        ? widget.ipa.trim()
        : (dict?.phonetic.trim() ?? '');
    final String cefr = widget.source.levelLabel.trim().isNotEmpty
        ? widget.source.levelLabel.trim()
        : (widget.cefr.trim().isNotEmpty
            ? widget.cefr.trim()
            : (widget.source.skillLevel != null
                ? 'L${widget.source.skillLevel}'
                : ''));
    final String bookBadgeTitle = widget.source.bookBadgeTitle.trim().isNotEmpty
        ? widget.source.bookBadgeTitle.trim()
        : (widget.source.hasIllustration
            ? '插画词书'
            : (cefr.isNotEmpty
                ? (_isFrequencyBand(cefr) ? '词频' : 'CEFR')
                : ''));

    return CardMotion(
      identity: widget.source.key,
      revealed: widget.revealed,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (!widget.revealed) ...<Widget>[
            StudySwipe(
              key: ValueKey(widget.source.key),
              onSwipe: (_) => widget.onReveal(),
              child: AtlasIllustrationCard(
                word: lemma,
                imageUrl: widget.source.imageUrl,
                gloss: '',
                showWord: false,
                showScenarioChrome: true,
                cefr: cefr,
                height: 200,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '左右滑动插画揭晓释义，滑动单词切换讲解和例句。',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                height: 1.45,
                color: AppDesignTokens.textSecondary,
              ),
            ),
            if (widget.showRevealControls) ...<Widget>[
              const SizedBox(height: 12),
              FilledButton(
                key: const Key('daily-review-reveal'),
                onPressed: widget.onReveal,
                style: FilledButton.styleFrom(
                  backgroundColor: AppDesignTokens.brandGreenDark,
                  foregroundColor: AppDesignTokens.onAccent,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: const Text(
                  '揭晓释义',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ] else ...<Widget>[
            StudySwipe(
              key: ValueKey(('header', widget.source.key)),
              onSwipe: (int step) {
                final int next = (_tabs.index + step).clamp(
                  0,
                  _tabs.length - 1,
                );
                if (MediaQuery.disableAnimationsOf(context)) {
                  _tabs.index = next;
                } else {
                  _tabs.animateTo(
                    next,
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                  );
                }
              },
              child: _WordHeroHeader(
                word: lemma,
                ipa: ipa,
                speaking: widget.speaking,
                cefr: cefr,
                bookBadgeTitle: bookBadgeTitle,
                progressLabel: widget.progressLabel,
                onSpeakUs: widget.onSpeakWord,
                onSpeakUk: widget.onSpeakWordLocale != null
                    ? () => widget.onSpeakWordLocale!('en-GB')
                    : widget.onSpeakWord,
              ),
            ),
            if (lemma.isNotEmpty) ...<Widget>[
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: FlashcardCollectChip(
                  lemma: lemma,
                  ipa: ipa,
                  gloss: gloss,
                  module: 'vocab',
                  refId: widget.source.key,
                ),
              ),
            ],
            const SizedBox(height: 12),
            _RichTabBar(controller: _tabs, locked: false),
            const SizedBox(height: 8),
            SizedBox(
              height: widget.tabViewHeight,
              child: TabBarView(
                controller: _tabs,
                children: <Widget>[
                  _GlossTab(
                    gloss: gloss,
                    source: widget.source,
                    lemma: lemma,
                    morphology: morphology,
                    nextReviewLabel: widget.nextReviewLabel,
                    shadowingStatLabel: widget.shadowingStatLabel,
                  ),
                  _ExamplesClipTab(
                    source: widget.source,
                    word: lemma,
                    speaking: widget.speaking,
                    hasContext: _hasClipContext,
                    letterCase: widget.letterCase,
                    onLaunchClip: widget.onLaunchClip,
                    onSpeakSentence: widget.onSpeakSentence,
                    onSpeakText: widget.onSpeakText,
                    onSelectRelatedSource: widget.onSelectRelatedSource,
                  ),
                  if (_isName(gloss))
                    const Center(child: Text('人名请结合人物和原句记忆。'))
                  else
                    _RootsAssocTab(word: lemma),
                  _PhonicsTab(
                    word: lemma,
                    gloss: gloss,
                    ipa: ipa,
                    speaking: widget.speaking,
                    lastScoreLabel: widget.shadowingStatLabel,
                    onSpeak: widget.onSpeakText,
                    onAssess: widget.onAssessPronunciation,
                    onSpell: widget.onSpellPractice,
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _RichTabBar extends StatelessWidget {
  const _RichTabBar({required this.controller, required this.locked});

  final TabController controller;
  final bool locked;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: TabBar(
        controller: controller,
        isScrollable: true,
        tabAlignment: TabAlignment.start,
        labelPadding: const EdgeInsets.symmetric(horizontal: 12),
        indicator: UnderlineTabIndicator(
          borderSide: BorderSide(
            color: AppDesignTokens.brandGreen,
            width: 3,
          ),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
        ),
        dividerColor: AppDesignTokens.borderGray.withValues(alpha: 0.35),
        labelColor: AppDesignTokens.textPrimary,
        unselectedLabelColor: AppDesignTokens.textSecondary,
        labelStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
        unselectedLabelStyle: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
        onTap: locked ? (_) => controller.index = 0 : null,
        tabs: <Widget>[
          for (int i = 0; i < RichWordCardPanel.tabLabels.length; i++)
            Tab(
              key: Key('rich-word-tab-${RichWordCardPanel.tabLabels[i]}'),
              height: 36,
              child: Text(RichWordCardPanel.tabLabels[i]),
            ),
        ],
      ),
    );
  }
}

class _WordHeroHeader extends StatelessWidget {
  const _WordHeroHeader({
    required this.word,
    required this.ipa,
    required this.speaking,
    required this.onSpeakUs,
    required this.onSpeakUk,
    this.cefr = '',
    this.bookBadgeTitle = '',
    this.progressLabel = '',
  });

  final String word;
  final String ipa;
  final bool speaking;
  final String cefr;
  final String bookBadgeTitle;
  final String progressLabel;
  final Future<void> Function() onSpeakUs;
  final Future<void> Function() onSpeakUk;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                word,
                style: TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.w900,
                  color: AppDesignTokens.textPrimary,
                  height: 1.05,
                ),
              ),
              if (ipa.isNotEmpty) ...<Widget>[
                const SizedBox(height: 6),
                Text(
                  ipa.startsWith('/') ? ipa : '/$ipa/',
                  style: TextStyle(
                    fontSize: 14,
                    color: AppDesignTokens.textSecondary,
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: <Widget>[
                  _AccentChip(
                    label: '英 UK',
                    speaking: speaking,
                    onTap: onSpeakUk,
                  ),
                  _AccentChip(
                    label: '美 US',
                    speaking: speaking,
                    onTap: onSpeakUs,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        if (bookBadgeTitle.isNotEmpty ||
            cefr.isNotEmpty ||
            progressLabel.trim().isNotEmpty)
          _BookBadge(
            title: bookBadgeTitle,
            cefr: cefr,
            progressLabel: progressLabel,
          ),
      ],
    );
  }
}

class _BookBadge extends StatelessWidget {
  const _BookBadge({
    this.title = '',
    this.cefr = '',
    this.progressLabel = '',
  });

  final String title;
  final String cefr;
  final String progressLabel;

  @override
  Widget build(BuildContext context) {
    final String heading = title.trim().isNotEmpty
        ? title.trim()
        : (_isFrequencyBand(cefr)
            ? '词频'
            : (cefr.isNotEmpty ? 'CEFR' : '词书'));
    final String progress = progressLabel.trim();
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: AppDesignTokens.borderGray.withValues(alpha: 0.55),
        ),
        color: AppDesignTokens.appWhite,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          Text(
            heading,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w800,
              color: AppDesignTokens.textSecondary,
            ),
          ),
          const SizedBox(height: 6),
          if (progress.isNotEmpty)
            Text(
              progress,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: AppDesignTokens.brandGreen,
              ),
            )
          else
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (cefr.isNotEmpty) ...<Widget>[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppDesignTokens.softGray,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      cefr,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: AppDesignTokens.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                Icon(
                  Icons.menu_book_rounded,
                  size: 18,
                  color: AppDesignTokens.brandGreen,
                ),
              ],
            ),
          if (progress.isNotEmpty && cefr.isNotEmpty) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              cefr,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: AppDesignTokens.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _AccentChip extends StatelessWidget {
  const _AccentChip({
    required this.label,
    required this.speaking,
    required this.onTap,
  });

  final String label;
  final bool speaking;
  final Future<void> Function() onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppDesignTokens.softGray,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: speaking ? null : () => onTap(),
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                Icons.volume_up_rounded,
                size: 16,
                color: AppDesignTokens.brandGreen,
              ),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppDesignTokens.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w800,
        color: AppDesignTokens.brandGreen,
      ),
    );
  }
}

class _GlossTab extends StatelessWidget {
  const _GlossTab({
    required this.gloss,
    required this.source,
    required this.lemma,
    required this.morphology,
    this.nextReviewLabel = '',
    this.shadowingStatLabel = '',
  });

  final String gloss;
  final ReviewSource source;
  final String lemma;
  final MorphologyInsight? morphology;
  final String nextReviewLabel;
  final String shadowingStatLabel;

  String get _memoryLine {
    final String tip = morphology?.etymologyHintCn.trim() ?? '';
    if (tip.isNotEmpty) return tip;
    if (morphology != null && morphology!.affixes.isNotEmpty) {
      return morphology!.affixes
          .map((AffixHit a) => '${a.part} = ${a.meaningCn}')
          .join(' · ');
    }
    return '把「$lemma」嵌回插画场景：看图 → 说英文 → 对释义，形成稳定线索。';
  }

  @override
  Widget build(BuildContext context) {
    final String next = nextReviewLabel.trim();
    final String shadow = shadowingStatLabel.trim();
    final List<AffixHit> affixes = morphology?.affixes ?? const <AffixHit>[];
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          AtlasIllustrationCard(
            word: lemma,
            imageUrl: source.imageUrl,
            gloss: '',
            showWord: false,
            showScenarioChrome: true,
            height: 200,
          ),
          const SizedBox(height: 14),
          Text(
            gloss.isEmpty ? '暂未找到中文释义' : gloss,
            style: TextStyle(
              fontSize: 20,
              height: 1.4,
              fontWeight: FontWeight.w800,
              color: AppDesignTokens.textPrimary,
            ),
          ),
          const SizedBox(height: 14),
          DecoratedBox(
            decoration: BoxDecoration(
              color: AppDesignTokens.successSoft,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: AppDesignTokens.brandGreen.withValues(alpha: 0.55),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Icon(
                        Icons.lightbulb_outline_rounded,
                        size: 18,
                        color: AppDesignTokens.brandGreen,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '记忆精讲',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: AppDesignTokens.brandGreen,
                        ),
                      ),
                    ],
                  ),
                  if (affixes.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        for (int i = 0; i < affixes.length; i++) ...<Widget>[
                          if (i > 0)
                            Icon(
                              Icons.arrow_forward_rounded,
                              size: 14,
                              color: AppDesignTokens.brandGreen,
                            ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: AppDesignTokens.appWhite,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: AppDesignTokens.brandGreen
                                    .withValues(alpha: 0.35),
                              ),
                            ),
                            child: Text(
                              '${affixes[i].part} = ${affixes[i].meaningCn}',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: AppDesignTokens.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                  const SizedBox(height: 8),
                  Text(
                    _memoryLine,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.55,
                      color: AppDesignTokens.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (next.isNotEmpty || shadow.isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                if (next.isNotEmpty)
                  Expanded(
                    child: _StatChip(
                      icon: Icons.calendar_today_outlined,
                      label: next,
                    ),
                  ),
                if (next.isNotEmpty && shadow.isNotEmpty)
                  const SizedBox(width: 8),
                if (shadow.isNotEmpty)
                  Expanded(
                    child: _StatChip(
                      icon: Icons.headphones_outlined,
                      label: shadow,
                    ),
                  ),
              ],
            ),
          ],
          if (source.hasLearnedEncounter &&
              source.english.trim().isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            Text(
              '原句',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: AppDesignTokens.textSecondary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              source.english,
              style: TextStyle(
                fontSize: 13,
                height: 1.45,
                color: AppDesignTokens.textPrimary,
              ),
            ),
            if (source.sourceLabel.trim().isNotEmpty) ...<Widget>[
              const SizedBox(height: 6),
              Text(
                '来源 · ${source.sourceLabel}',
                style: TextStyle(
                  fontSize: 11,
                  color: AppDesignTokens.textSecondary,
                ),
              ),
            ],
          ],
          const SizedBox(height: 8),
          Text(
            '爱快英语 · 插画词书',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11,
              color: AppDesignTokens.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _StatChip extends StatelessWidget {
  const _StatChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: AppDesignTokens.borderGray.withValues(alpha: 0.45),
        ),
      ),
      child: Row(
        children: <Widget>[
          Icon(icon, size: 14, color: AppDesignTokens.brandGreen),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: AppDesignTokens.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ExamplesClipTab extends StatelessWidget {
  const _ExamplesClipTab({
    required this.source,
    required this.word,
    required this.speaking,
    required this.hasContext,
    required this.letterCase,
    required this.onLaunchClip,
    required this.onSpeakSentence,
    required this.onSpeakText,
    this.onSelectRelatedSource,
  });

  final ReviewSource source;
  final String word;
  final bool speaking;
  final bool hasContext;
  final String letterCase;
  final VoidCallback onLaunchClip;
  final Future<void> Function() onSpeakSentence;
  final Future<void> Function(String text) onSpeakText;
  final void Function(ReviewSourceLink link)? onSelectRelatedSource;

  List<(String en, String zh)> get _dictExamples {
    final List<(String, String)> out = <(String, String)>[];
    final String en = source.english.trim();
    final String zh = source.chinese.trim();
    if (en.isNotEmpty) {
      out.add((
        formatSubtitleLetterCase(en, letterCase),
        zh,
      ));
    }
    for (final ReviewSourceLink link in source.relatedSources.take(3)) {
      final String e = link.english.trim();
      if (e.isEmpty) continue;
      out.add((
        formatSubtitleLetterCase(e, letterCase),
        link.chinese.trim(),
      ));
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final String clipEn = source.english.trim().isNotEmpty
        ? formatSubtitleLetterCase(source.english, letterCase)
        : 'Training with a friend motivates me.';
    final String meta = <String>[
      if (source.sourceLabel.trim().isNotEmpty) source.sourceLabel.trim(),
      if (source.time?.trim().isNotEmpty ?? false) source.time!.trim(),
    ].join(' · ');

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _SectionTitle('影视例句'),
          const SizedBox(height: 8),
          Material(
            color: AppDesignTokens.appWhite,
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onLaunchClip,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  SizedBox(
                    height: 148,
                    child: Stack(
                      fit: StackFit.expand,
                      children: <Widget>[
                        ColoredBox(
                          color: AppDesignTokens.softGray,
                          child: source.imageUrl.trim().isNotEmpty
                              ? AtlasNetworkImage(
                                  url: source.imageUrl,
                                  error: Icon(
                                    Icons.movie_creation_outlined,
                                    size: 40,
                                    color: AppDesignTokens.textSecondary,
                                  ),
                                )
                              : Icon(
                                  Icons.movie_creation_outlined,
                                  size: 40,
                                  color: AppDesignTokens.textSecondary,
                                ),
                        ),
                        Align(
                          alignment: Alignment.center,
                          child: Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: const Color(0x99000000),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: AppDesignTokens.brandGreen,
                                width: 2,
                              ),
                            ),
                            child: Icon(
                              Icons.play_arrow_rounded,
                              color: AppDesignTokens.brandGreen,
                            ),
                          ),
                        ),
                        Positioned(
                          left: 10,
                          top: 10,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xCC000000),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              '点开后进入播放态',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: AppDesignTokens.onAccent,
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          left: 10,
                          right: 10,
                          bottom: 10,
                          child: Text(
                            clipEn,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppDesignTokens.onAccent,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              shadows: const <Shadow>[
                                Shadow(blurRadius: 6, color: Color(0xE6000000)),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          Icons.schedule_rounded,
                          size: 14,
                          color: AppDesignTokens.textSecondary,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            meta.isEmpty
                                ? (hasContext
                                    ? '爱快英语 · 情景片段'
                                    : '点此检索影视例句')
                                : meta,
                            style: TextStyle(
                              fontSize: 12,
                              color: AppDesignTokens.textSecondary,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.chevron_right_rounded,
                          color: AppDesignTokens.brandGreen,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          _SectionTitle('词典例句'),
          const SizedBox(height: 8),
          if (_dictExamples.isEmpty)
            Text(
              '暂无词典例句，可先打开情景片段。',
              style: TextStyle(
                fontSize: 12,
                color: AppDesignTokens.textSecondary,
              ),
            )
          else
            for (final (String en, String zh) in _dictExamples)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            en,
                            style: TextStyle(
                              fontSize: 14,
                              height: 1.4,
                              fontWeight: FontWeight.w600,
                              color: AppDesignTokens.textPrimary,
                            ),
                          ),
                          if (zh.isNotEmpty) ...<Widget>[
                            const SizedBox(height: 4),
                            Text(
                              zh,
                              style: TextStyle(
                                fontSize: 12,
                                color: AppDesignTokens.textSecondary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: '朗读例句',
                      onPressed: speaking
                          ? null
                          : () => onSpeakText(en),
                      icon: Icon(
                        Icons.volume_up_rounded,
                        color: AppDesignTokens.brandGreen,
                      ),
                    ),
                  ],
                ),
              ),
          const SizedBox(height: 8),
          _SectionTitle('更多真实场景'),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              Expanded(
                child: _SceneMiniCard(
                  icon: Icons.headphones_outlined,
                  title: '跟读低分回流',
                  subtitle: '薄弱跟读再练一遍',
                  onTap: () {
                    context.push('/review/session?deck=missed&due=1');
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _SceneMiniCard(
                  icon: Icons.bookmark_outline_rounded,
                  title: '阅读收藏',
                  subtitle: '从收藏读物里捡回语境',
                  onTap: () {
                    if (source.relatedSources.isNotEmpty &&
                        onSelectRelatedSource != null) {
                      onSelectRelatedSource!(source.relatedSources.first);
                      return;
                    }
                    context.go('${AppNavDestination.reading.route}?favorites=1');
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextButton.icon(
            onPressed: onSpeakSentence,
            icon: Icon(
              Icons.record_voice_over_outlined,
              color: AppDesignTokens.brandGreen,
            ),
            label: const Text('朗读原句'),
          ),
        ],
      ),
    );
  }
}

class _SceneMiniCard extends StatelessWidget {
  const _SceneMiniCard({
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle = '',
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
          child: Column(
            children: <Widget>[
              Icon(icon, color: AppDesignTokens.brandGreen),
              const SizedBox(height: 8),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppDesignTokens.textPrimary,
                ),
              ),
              if (subtitle.trim().isNotEmpty) ...<Widget>[
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: AppDesignTokens.textSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _RootsAssocTab extends ConsumerWidget {
  const _RootsAssocTab({required this.word});

  final String word;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<WordRootCatalog> catalogAsync =
        ref.watch(wordRootCatalogProvider);
    final WordRootDetail? detail = catalogAsync.maybeWhen(
      data: (WordRootCatalog c) => c.resolveWord(word, allowGuess: true),
      orElse: () => null,
    );
    final MorphologyInsight? morphology = analyzeWordMorphology(word);
    final List<WordRootParsePart> parse =
        detail?.parse ?? const <WordRootParsePart>[];
    final List<WordRootWord> sameRoot =
        detail?.sameRootWords ?? const <WordRootWord>[];
    WordRootParsePart? rootPart;
    WordRootParsePart? suffixPart;
    for (final WordRootParsePart p in parse) {
      final bool isSuffix =
          p.type == 'suffix' || p.typeCn.contains('后缀');
      final bool isPrefix =
          p.type == 'prefix' || p.typeCn.contains('前缀');
      if (isSuffix) {
        suffixPart ??= p;
      } else if (!isPrefix) {
        rootPart ??= p;
      }
    }
    rootPart ??= parse.isEmpty ? null : parse.first;
    AffixHit? morphSuffix;
    for (final AffixHit a in morphology?.affixes ?? const <AffixHit>[]) {
      if (a.kind == 'suffix') {
        morphSuffix = a;
        break;
      }
    }

    final List<AffixHit> morphRoots = (morphology?.affixes ?? const <AffixHit>[])
        .where((AffixHit a) => a.kind == 'root')
        .toList(growable: false);
    final String rootLabel = rootPart != null
        ? (rootPart.matchedForm.isNotEmpty
            ? rootPart.matchedForm
            : rootPart.rootText)
        : (morphRoots.map((AffixHit a) => a.part).join(' / ').isNotEmpty
            ? morphRoots.map((AffixHit a) => a.part).join(' / ')
            : word);
    final String rootMeaning =
        rootPart?.displayMeaning ??
        morphRoots.map((AffixHit a) => a.meaningCn).join('；');

    final List<(String word, String gloss)> related = <(String, String)>[
      for (final WordRootWord w in sameRoot)
        (w.word, w.gloss.trim()),
    ];
    if (related.isEmpty) {
      final AffixHit? seed =
          morphRoots.isNotEmpty ? morphRoots.first : morphSuffix;
      for (final String ex in seed?.examples ?? const <String>[]) {
        if (ex.toLowerCase() == word.toLowerCase()) continue;
        related.add((ex, ''));
        if (related.length >= 6) break;
      }
    }

    final String mnemonic = detail?.parseFormula.isNotEmpty == true
        ? '${detail!.parseFormula}\n串记：抓住词根语义，派生词一起记。'
        : (morphology?.etymologyHintCn.trim().isNotEmpty == true
            ? morphology!.etymologyHintCn
            : '回到原句，结合上下文记住 $word 的含义。');

    final String suffixLabel = suffixPart != null
        ? '${suffixPart.matchedForm.isNotEmpty ? suffixPart.matchedForm : suffixPart.rootText} · ${suffixPart.displayMeaning}'
        : (morphSuffix != null
            ? '-${morphSuffix.part} · ${morphSuffix.meaningCn}'
            : '暂无后缀拆解，可结合拼读页看词尾规律。');

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if ((detail?.level.trim().isNotEmpty ?? false))
            Align(
              alignment: Alignment.centerLeft,
              child: Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: AppDesignTokens.successSoft,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  detail!.level,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: AppDesignTokens.brandGreen,
                  ),
                ),
              ),
            ),
          _SectionTitle('词根树'),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 16, 14, 14),
            decoration: BoxDecoration(
              color: AppDesignTokens.appWhite,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: AppDesignTokens.borderGray.withValues(alpha: 0.4),
              ),
            ),
            child: Column(
              children: <Widget>[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: <Color>[
                        AppDesignTokens.successSoft,
                        AppDesignTokens.brandGreen.withValues(alpha: 0.18),
                      ],
                    ),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: AppDesignTokens.brandGreen.withValues(alpha: 0.55),
                    ),
                  ),
                  child: Column(
                    children: <Widget>[
                      Text(
                        rootLabel.isEmpty ? word : rootLabel,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          color: AppDesignTokens.brandGreen,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        rootMeaning.isEmpty
                            ? '抓住核心语义，同族词一起记'
                            : rootMeaning,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.35,
                          color: AppDesignTokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (related.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 6),
                  Icon(
                    Icons.south_rounded,
                    size: 18,
                    color: AppDesignTokens.brandGreen.withValues(alpha: 0.7),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: <Widget>[
                      for (final (String w, String g) in related.take(6))
                        Container(
                          width: 98,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: AppDesignTokens.softGray,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: AppDesignTokens.borderGray
                                  .withValues(alpha: 0.35),
                            ),
                          ),
                          child: Column(
                            children: <Widget>[
                              Text(
                                w,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  color: AppDesignTokens.textPrimary,
                                ),
                              ),
                              if (g.isNotEmpty) ...<Widget>[
                                const SizedBox(height: 4),
                                Text(
                                  g,
                                  textAlign: TextAlign.center,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10,
                                    height: 1.25,
                                    color: AppDesignTokens.textSecondary,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          _SectionTitle('后缀'),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppDesignTokens.appWhite,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: AppDesignTokens.borderGray.withValues(alpha: 0.4),
              ),
            ),
            child: Text(
              suffixLabel,
              style: TextStyle(
                fontSize: 13,
                height: 1.45,
                fontWeight: FontWeight.w700,
                color: AppDesignTokens.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 14),
          _SectionTitle('相关词汇'),
          const SizedBox(height: 8),
          if (related.isEmpty)
            Text(
              '暂无同根词数据；同步词根库后会自动填充。',
              style: TextStyle(
                fontSize: 12,
                color: AppDesignTokens.textSecondary,
              ),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                for (final (String w, String g) in related.take(8))
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: AppDesignTokens.softGray,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      g.isEmpty ? w : '$w · $g',
                      style: TextStyle(
                        color: AppDesignTokens.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                    ),
                  ),
              ],
            ),
          const SizedBox(height: 14),
          _SectionTitle('联想串记'),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppDesignTokens.successSoft,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: AppDesignTokens.brandGreen.withValues(alpha: 0.4),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Icon(
                  Icons.psychology_alt_outlined,
                  color: AppDesignTokens.brandGreen,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    mnemonic,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.55,
                      fontWeight: FontWeight.w600,
                      color: AppDesignTokens.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Design `04_tab_phonics` syllable chip fills (dark-first).
const List<Color> _kSyllableChipColors = <Color>[
  Color(0xFF7C3AED), // purple
  Color(0xFF2563EB), // blue
  Color(0xFF16A34A), // green
  Color(0xFFD97706), // amber
  Color(0xFFDB2777), // pink
  Color(0xFF0D9488), // teal
];

bool _isName(String gloss) => RegExp(r'人名|女子名|男子名|女名|男名').hasMatch(gloss);

class _PhonicsTab extends StatelessWidget {
  const _PhonicsTab({
    required this.word,
    required this.gloss,
    required this.ipa,
    required this.speaking,
    required this.onSpeak,
    this.lastScoreLabel = '',
    this.onAssess,
    this.onSpell,
  });

  final String word;
  final String gloss;
  final String ipa;
  final bool speaking;
  final String lastScoreLabel;
  final Future<void> Function(String text) onSpeak;
  final VoidCallback? onAssess;
  final VoidCallback? onSpell;

  static String _ipaDisplay(String raw) {
    final String t = raw.trim();
    if (t.isEmpty) return '';
    if (t.startsWith('/') && t.endsWith('/')) return t;
    return '/$t/';
  }

  static (String scoreText, String? badge)? _parseScore(String raw) {
    final String t = raw.trim();
    if (t.isEmpty) return null;
    final Match? m = RegExp(r'(\d{1,3})\s*分?').firstMatch(t);
    if (m == null) return null;
    final int score = int.tryParse(m.group(1)!) ?? 0;
    final String badge = score >= 90
        ? '优秀'
        : score >= 75
            ? '良好'
            : score >= 60
                ? '及格'
                : '加油';
    return ('上次得分 ${score}分', badge);
  }

  @override
  Widget build(BuildContext context) {
    final List<String> syllables = splitEnglishSyllables(word);
    final List<NaturalPhonicsRule> rules = _isName(gloss) ? const [] : buildNaturalPhonicsRules(word);
    final String? note = _isName(gloss) ? '人名的读音请以整词示范为准。' : naturalPhonicsRuleNote(word);
    final String ipaLine = _ipaDisplay(ipa);
    final (String, String?)? score = _parseScore(lastScoreLabel);

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // —— 音节拼读 ——
          _PhonicsCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Icon(
                      Icons.menu_book_rounded,
                      size: 18,
                      color: _kSyllableChipColors.first,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '音节拼读',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w900,
                        color: AppDesignTokens.textPrimary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    for (int i = 0; i < syllables.length; i++)
                      Material(
                        color: _kSyllableChipColors[
                            i % _kSyllableChipColors.length],
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: speaking
                              ? null
                              : () => onSpeak(syllables[i]),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            child: Text(
                              syllables[i],
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: 20,
                                letterSpacing: 0.4,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                if (ipaLine.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 12),
                  Text(
                    ipaLine,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppDesignTokens.textSecondary,
                    ),
                  ),
                ],
                if (gloss.trim().isNotEmpty) ...<Widget>[
                  const SizedBox(height: 6),
                  Text(
                    gloss.trim(),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppDesignTokens.textPrimary,
                    ),
                  ),
                ],
                if (syllables.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 10),
                  InkWell(
                    onTap: speaking ? null : () => onSpeak(word),
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          Icon(
                            Icons.volume_up_rounded,
                            size: 18,
                            color: AppDesignTokens.brandGreen,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '重音在第1音节',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: AppDesignTokens.brandGreen,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          // —— 自然拼读规则 ——
          _PhonicsCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Icon(
                      Icons.eco_rounded,
                      size: 18,
                      color: AppDesignTokens.brandGreen,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '自然拼读规则',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w900,
                        color: AppDesignTokens.textPrimary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (rules.isEmpty)
                  Text(
                    '按音节分拍跟读；点色块可单段朗读。',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppDesignTokens.textSecondary,
                    ),
                  )
                else
                  for (final NaturalPhonicsRule rule in rules)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: speaking
                            ? null
                            : () => onSpeak(rule.grapheme),
                        child: Row(
                          children: <Widget>[
                            Container(
                              constraints: const BoxConstraints(minWidth: 52),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: _kSyllableChipColors[
                                    rule.colorIndex %
                                        _kSyllableChipColors.length],
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                rule.grapheme,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 15,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            if (rule.phoneme.isNotEmpty) ...<Widget>[
                              Text(
                                rule.phoneme,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w900,
                                  color: AppDesignTokens.brandGreen,
                                ),
                              ),
                              const SizedBox(width: 8),
                            ],
                            Expanded(
                              child: Text(
                                rule.examples.isNotEmpty
                                    ? '如 ${rule.examples.join(', ')}'
                                    : rule.tipCn,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: AppDesignTokens.textSecondary,
                                ),
                              ),
                            ),
                            Icon(
                              Icons.volume_up_rounded,
                              size: 18,
                              color: _kSyllableChipColors[
                                  rule.colorIndex %
                                      _kSyllableChipColors.length],
                            ),
                          ],
                        ),
                      ),
                    ),
                if (note != null) ...<Widget>[
                  const SizedBox(height: 4),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppDesignTokens.successSoft,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Icon(
                          Icons.star_rounded,
                          size: 16,
                          color: AppDesignTokens.brandGreen,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            note,
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.4,
                              fontWeight: FontWeight.w700,
                              color: AppDesignTokens.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          // —— 跟读打分 ——
          _PhonicsCard(
            accentBorder: true,
            child: Column(
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Icon(
                      Icons.graphic_eq_rounded,
                      size: 18,
                      color: AppDesignTokens.brandGreen,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '跟读打分',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w900,
                        color: AppDesignTokens.textPrimary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  '点击麦克风开始朗读，AI 实时评分',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    color: AppDesignTokens.textSecondary,
                  ),
                ),
                const SizedBox(height: 14),
                Material(
                  color: AppDesignTokens.brandGreenDark,
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: onAssess,
                    child: const SizedBox(
                      width: 72,
                      height: 72,
                      child: Icon(
                        Icons.mic_rounded,
                        color: Colors.white,
                        size: 34,
                      ),
                    ),
                  ),
                ),
                if (score != null) ...<Widget>[
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      Text(
                        score.$1,
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          color: AppDesignTokens.brandGreen,
                        ),
                      ),
                      if (score.$2 != null) ...<Widget>[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: AppDesignTokens.successSoft,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Icon(
                                Icons.star_rounded,
                                size: 14,
                                color: AppDesignTokens.brandGreen,
                              ),
                              const SizedBox(width: 2),
                              Text(
                                score.$2!,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: AppDesignTokens.brandGreen,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
                const SizedBox(height: 14),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: speaking ? null : () => onSpeak(word),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppDesignTokens.textPrimary,
                          side: BorderSide(color: AppDesignTokens.borderGray),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: const Icon(Icons.pest_control_rounded, size: 18),
                        label: const Text(
                          '慢速朗读',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                    if (onSpell != null) ...<Widget>[
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: onSpell,
                          style: FilledButton.styleFrom(
                            backgroundColor: AppDesignTokens.brandGreen,
                            foregroundColor: AppDesignTokens.onAccent,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          icon: const Icon(Icons.edit_rounded, size: 18),
                          label: const Text(
                            '拼写练习',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

class _PhonicsCard extends StatelessWidget {
  const _PhonicsCard({required this.child, this.accentBorder = false});

  final Widget child;
  final bool accentBorder;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: accentBorder
              ? AppDesignTokens.brandGreen.withValues(alpha: 0.55)
              : AppDesignTokens.borderGray.withValues(alpha: 0.45),
          width: accentBorder ? 1.4 : 1,
        ),
      ),
      child: child,
    );
  }
}
