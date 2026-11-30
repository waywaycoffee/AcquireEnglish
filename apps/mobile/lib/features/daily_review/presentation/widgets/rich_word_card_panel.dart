import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/domain/subtitle_letter_case.dart';
import '../../../shared/presentation/pad/app_design_tokens.dart';
import '../../../words/domain/word_morphology.dart';
import '../../../words/presentation/widgets/atlas/atlas_illustration_card.dart';
import '../../../words/presentation/widgets/phonics_syllable_blocks.dart';
import '../../../words/presentation/widgets/word_root_breakdown_panel.dart';
import '../../../words/presentation/word_root_provider.dart';
import '../../../words/data/word_root_catalog.dart';
import '../../../words/domain/word_root_models.dart';
import '../../domain/daily_review.dart';
import '../review_source_context_panel.dart';

/// Six-tab rich word card for daily review (认读 → 揭晓 → 讲解｜影视｜…).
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

  static const List<String> tabLabels = <String>[
    '讲解',
    '影视',
    '例句',
    '拼读',
    '词根',
    '联想',
  ];

  @override
  ConsumerState<RichWordCardPanel> createState() => _RichWordCardPanelState();
}

class _RichWordCardPanelState extends ConsumerState<RichWordCardPanel>
    with SingleTickerProviderStateMixin {
  late TabController _tabs;
  bool _phonicsOpen = true;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: RichWordCardPanel.tabLabels.length, vsync: this);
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
    final MorphologyInsight? morphology = lemma.isNotEmpty
        ? analyzeWordMorphology(lemma)
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        AtlasIllustrationCard(
          word: lemma,
          imageUrl: widget.source.imageUrl,
          gloss: widget.revealed ? gloss : '',
          showWord: widget.revealed,
          height: widget.revealed ? 168 : 190,
        ),
        if (widget.revealed) ...<Widget>[
          const SizedBox(height: 10),
          _CompactHeader(
            word: lemma,
            gloss: gloss,
            speaking: widget.speaking,
            onSpeak: widget.onSpeakWord,
          ),
          if (widget.source.hasLearnedEncounter) ...<Widget>[
            const SizedBox(height: 10),
            ReviewSourceEncounterStrip(
              source: widget.source,
              word: lemma,
              letterCase: widget.letterCase,
              speaking: widget.speaking,
              onSpeakSentence: widget.onSpeakSentence,
              onSelectRelatedSource: widget.onSelectRelatedSource,
              onLaunchClip: widget.onLaunchClip,
            ),
          ],
        ] else ...<Widget>[
          const SizedBox(height: 12),
          Text(
            '看插画联想词义，英文已隐藏；揭晓后可浏览讲解、影视、例句等页签。',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              height: 1.45,
              color: AppDesignTokens.textSecondary,
            ),
          ),
          const SizedBox(height: 12),
          FilledButton(
            key: const Key('daily-review-reveal'),
            onPressed: widget.onReveal,
            style: FilledButton.styleFrom(
              backgroundColor: AppDesignTokens.brandGreenDark,
              foregroundColor: AppDesignTokens.softWhite,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            child: const Text('揭晓答案', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ],
        const SizedBox(height: 14),
        _RichTabBar(
          controller: _tabs,
          locked: !widget.revealed,
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 280,
          child: TabBarView(
            controller: _tabs,
            physics: widget.revealed
                ? const ClampingScrollPhysics()
                : const NeverScrollableScrollPhysics(),
            children: <Widget>[
              _GlossTab(
                gloss: gloss,
                source: widget.source,
                lemma: lemma,
                morphology: morphology,
                letterCase: widget.letterCase,
                speaking: widget.speaking,
                onSpeakSentence: widget.onSpeakSentence,
                onSelectRelatedSource: widget.onSelectRelatedSource,
                onLaunchClip: widget.onLaunchClip,
              ),
              _ClipTab(
                source: widget.source,
                word: lemma,
                speaking: widget.speaking,
                hasContext: _hasClipContext,
                onLaunchClip: widget.onLaunchClip,
                onSpeakSentence: widget.onSpeakSentence,
                onSelectRelatedSource: widget.onSelectRelatedSource,
              ),
              _ExamplesTab(
                source: widget.source,
                word: lemma,
                speaking: widget.speaking,
                onSpeak: widget.onSpeakSentence,
                onSpeakWord: widget.onSpeakWord,
                letterCase: widget.letterCase,
                locked: !widget.revealed,
                onLaunchClip: widget.onLaunchClip,
                onSelectRelatedSource: widget.onSelectRelatedSource,
              ),
              _PhonicsTab(
                word: lemma,
                morphology: morphology,
                phonicsOpen: _phonicsOpen,
                speaking: widget.speaking,
                onSpeak: widget.onSpeakText,
                onToggleCoach: () => setState(() => _phonicsOpen = !_phonicsOpen),
                locked: !widget.revealed,
              ),
              _RootsTab(
                word: lemma,
                locked: !widget.revealed,
              ),
              _AssociationsTab(
                word: lemma,
                locked: !widget.revealed,
              ),
            ],
          ),
        ),
      ],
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
      color: AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(12),
      child: TabBar(
        controller: controller,
        isScrollable: true,
        tabAlignment: TabAlignment.start,
        labelPadding: const EdgeInsets.symmetric(horizontal: 6),
        indicator: BoxDecoration(
          color: const Color(0xFF243028),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppDesignTokens.brandGreenDark.withValues(alpha: 0.5)),
        ),
        dividerColor: Colors.transparent,
        labelColor: AppDesignTokens.brandGreenDark,
        unselectedLabelColor:
            locked ? const Color(0xFF5A6268) : AppDesignTokens.textSecondary,
        labelStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
        unselectedLabelStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
        onTap: locked ? (_) => controller.index = 0 : null,
        tabs: <Widget>[
          for (int i = 0; i < RichWordCardPanel.tabLabels.length; i++)
            Tab(
              key: Key('rich-word-tab-${RichWordCardPanel.tabLabels[i]}'),
              height: 34,
              child: Text(
                locked && i > 0
                    ? '${RichWordCardPanel.tabLabels[i]}🔒'
                    : RichWordCardPanel.tabLabels[i],
              ),
            ),
        ],
      ),
    );
  }
}

class _CompactHeader extends StatelessWidget {
  const _CompactHeader({
    required this.word,
    required this.gloss,
    required this.speaking,
    required this.onSpeak,
  });

  final String word;
  final String gloss;
  final bool speaking;
  final Future<void> Function() onSpeak;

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
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: AppDesignTokens.textPrimary,
                ),
              ),
              if (gloss.isNotEmpty)
                Text(
                  gloss,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppDesignTokens.brandGreenDark,
                  ),
                ),
            ],
          ),
        ),
        IconButton(
          tooltip: '播放单词发音',
          onPressed: speaking ? null : () => onSpeak(),
          icon: const Icon(Icons.volume_up_rounded),
          color: AppDesignTokens.brandGreenDark,
        ),
      ],
    );
  }
}

class _LockedTeaser extends StatelessWidget {
  const _LockedTeaser({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 13,
          height: 1.5,
          color: AppDesignTokens.textSecondary,
        ),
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
    required this.letterCase,
    required this.speaking,
    required this.onSpeakSentence,
    this.onSelectRelatedSource,
    this.onLaunchClip,
  });

  final String gloss;
  final ReviewSource source;
  final String lemma;
  final MorphologyInsight? morphology;
  final String letterCase;
  final bool speaking;
  final Future<void> Function() onSpeakSentence;
  final void Function(ReviewSourceLink link)? onSelectRelatedSource;
  final VoidCallback? onLaunchClip;

  @override
  Widget build(BuildContext context) {
    final String tip = morphology?.etymologyHintCn.trim() ?? '';
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '讲解',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: AppDesignTokens.brandGreenDark,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            gloss.isEmpty ? '暂未找到中文释义' : gloss,
            style: TextStyle(
              fontSize: 15,
              height: 1.5,
              fontWeight: FontWeight.w700,
              color: AppDesignTokens.textPrimary,
            ),
          ),
          if (source.hasLearnedEncounter) ...<Widget>[
            const SizedBox(height: 10),
            ReviewSourceEncounterStrip(
              source: source,
              word: lemma,
              letterCase: letterCase,
              speaking: speaking,
              onSpeakSentence: onSpeakSentence,
              onSelectRelatedSource: onSelectRelatedSource,
              onLaunchClip: onLaunchClip,
              dense: true,
            ),
          ],
          if (tip.isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xFF243028),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  '✨ $tip',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.45,
                    color: AppDesignTokens.brandGreenDark,
                  ),
                ),
              ),
            ),
          ] else if (lemma.isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xFF243028),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  '✨ 你能坚持回忆 $lemma，就是在巩固插画词书里的这个词。',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.45,
                    color: AppDesignTokens.brandGreenDark,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ClipTab extends StatelessWidget {
  const _ClipTab({
    required this.source,
    required this.word,
    required this.speaking,
    required this.hasContext,
    required this.onLaunchClip,
    required this.onSpeakSentence,
    this.onSelectRelatedSource,
  });

  final ReviewSource source;
  final String word;
  final bool speaking;
  final bool hasContext;
  final VoidCallback onLaunchClip;
  final Future<void> Function() onSpeakSentence;
  final void Function(ReviewSourceLink link)? onSelectRelatedSource;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (hasContext)
            ReviewSourceContextPanel(
              source: source,
              word: word,
              speaking: speaking,
              compact: true,
              onSpeakSentence: onSpeakSentence,
              onSelectRelatedSource: onSelectRelatedSource,
              onLaunchClip: onLaunchClip,
            )
          else
            const _LockedTeaser(
              message: '暂无情景片段，可先通过「看情景片段」从云端检索影视例句。',
            ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: onLaunchClip,
            icon: const Icon(Icons.movie_creation_outlined),
            label: const Text('看情景片段'),
            style: FilledButton.styleFrom(
              backgroundColor: AppDesignTokens.brandGreenDark,
              foregroundColor: AppDesignTokens.softWhite,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '爱快英语 · 情景词：用真实影视语境记住 $word',
            style: TextStyle(fontSize: 11, color: AppDesignTokens.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _ExamplesTab extends StatelessWidget {
  const _ExamplesTab({
    required this.source,
    required this.word,
    required this.speaking,
    required this.onSpeak,
    required this.onSpeakWord,
    required this.letterCase,
    required this.locked,
    this.onLaunchClip,
    this.onSelectRelatedSource,
  });

  final ReviewSource source;
  final String word;
  final bool speaking;
  final Future<void> Function() onSpeak;
  final Future<void> Function() onSpeakWord;
  final String letterCase;
  final bool locked;
  final VoidCallback? onLaunchClip;
  final void Function(ReviewSourceLink link)? onSelectRelatedSource;

  @override
  Widget build(BuildContext context) {
    if (locked) {
      return const _LockedTeaser(message: '揭晓后可浏览例句并跟读。');
    }
    final List<({String en, String zh})> lines = <({String en, String zh})>[
      if (source.exampleEn.trim().isNotEmpty)
        (en: source.exampleEn.trim(), zh: source.exampleZh.trim()),
      if (source.english.trim().isNotEmpty &&
          source.english.trim() != source.exampleEn.trim())
        (en: source.english.trim(), zh: source.chinese.trim()),
    ];

    if (lines.isEmpty && !source.hasLearnedEncounter) {
      return const _LockedTeaser(message: '暂无例句，可在词书详情里补充或等待语料同步。');
    }

    if (lines.isEmpty && source.hasLearnedEncounter) {
      return SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: ReviewSourceEncounterStrip(
          source: source,
          word: word,
          letterCase: letterCase,
          speaking: speaking,
          onSpeakSentence: onSpeak,
          onSelectRelatedSource: onSelectRelatedSource,
          onLaunchClip: onLaunchClip,
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      itemCount: lines.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (BuildContext context, int index) {
        final ({String en, String zh}) line = lines[index];
        return Material(
          color: AppDesignTokens.appWhite,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '例句 ${index + 1}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: AppDesignTokens.brandGreenDark,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        formatSubtitleLetterCase(line.en, letterCase),
                        style: const TextStyle(
                          fontSize: 13,
                          height: 1.45,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (line.zh.isNotEmpty)
                        Text(
                          line.zh,
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.4,
                            color: AppDesignTokens.textSecondary,
                          ),
                        ),
                      if (index == 0 &&
                          source.hasLearnedEncounter &&
                          source.sourceLabel.trim().isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            '来源 · ${source.sourceLabel.trim()}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: AppDesignTokens.brandGreenDark,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: '朗读例句',
                  onPressed: speaking ? null : () => onSpeak(),
                  icon: const Icon(Icons.volume_up_rounded),
                  color: AppDesignTokens.brandGreenDark,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _PhonicsTab extends StatelessWidget {
  const _PhonicsTab({
    required this.word,
    required this.morphology,
    required this.phonicsOpen,
    required this.speaking,
    required this.onSpeak,
    required this.onToggleCoach,
    required this.locked,
  });

  final String word;
  final MorphologyInsight? morphology;
  final bool phonicsOpen;
  final bool speaking;
  final Future<void> Function(String text) onSpeak;
  final VoidCallback onToggleCoach;
  final bool locked;

  @override
  Widget build(BuildContext context) {
    if (locked) {
      return const _LockedTeaser(message: '揭晓后可查看音节与自然拼读。');
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            '自然拼读 · 音节切分',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: AppDesignTokens.brandGreenDark,
            ),
          ),
          const SizedBox(height: 10),
          ColoredVowelHeadword(
            word: word,
            showLegend: phonicsOpen,
            enableSyllableToggle: true,
          ),
          const SizedBox(height: 10),
          PhonicsSyllableBlocks(
            word: word,
            compact: false,
            onSegmentTap: (PhonicsSegment seg) => onSpeak(seg.text),
          ),
          if (morphology != null && morphology!.affixes.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                morphology!.affixes
                    .map((AffixHit a) => '${a.part}（${a.meaningCn}）')
                    .join(' · '),
                style: TextStyle(
                  fontSize: 11,
                  color: AppDesignTokens.brandGreenDark,
                ),
              ),
            ),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: onToggleCoach,
            icon: Icon(phonicsOpen ? Icons.expand_less : Icons.expand_more),
            label: Text(phonicsOpen ? '收起拼读教练' : '展开拼读教练'),
          ),
          if (phonicsOpen)
            PhonicsCoachPanel(
              word: word,
              speaking: speaking,
              onSpeak: onSpeak,
            ),
        ],
      ),
    );
  }
}

class _RootsTab extends StatelessWidget {
  const _RootsTab({required this.word, required this.locked});

  final String word;
  final bool locked;

  @override
  Widget build(BuildContext context) {
    if (locked) {
      return const _LockedTeaser(message: '揭晓后可查看词根词缀拆解。');
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: WordRootBreakdownPanel(
        word: word,
        compact: true,
        allowGuess: false,
        initiallyExpanded: true,
      ),
    );
  }
}

class _AssociationsTab extends ConsumerWidget {
  const _AssociationsTab({required this.word, required this.locked});

  final String word;
  final bool locked;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (locked) {
      return const _LockedTeaser(message: '揭晓后可浏览同根词与联想网络。');
    }
    final AsyncValue<WordRootCatalog> catalogAsync =
        ref.watch(wordRootCatalogProvider);
    final WordRootDetail? detail = catalogAsync.maybeWhen(
      data: (WordRootCatalog c) => c.resolveWord(word, allowGuess: false),
      orElse: () => null,
    );
    final List<WordRootWord> sameRoot =
        detail?.sameRootWords ?? const <WordRootWord>[];

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (sameRoot.isNotEmpty) ...<Widget>[
            Text(
              '同根',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: AppDesignTokens.brandGreenDark,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                for (final WordRootWord w in sameRoot.take(12))
                  ActionChip(
                    label: Text(w.word),
                    onPressed: () {},
                  ),
              ],
            ),
          ] else
            const _LockedTeaser(message: '暂无同根词数据；完成词根库同步后会自动填充。'),
          const SizedBox(height: 12),
          Text(
            '点词可加入插画词书复习队列（词根页签内可收藏同根词）',
            style: TextStyle(fontSize: 11, color: AppDesignTokens.textSecondary),
          ),
        ],
      ),
    );
  }
}