import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../digital_human/presentation/study_oral_coach_tab.dart';
import '../../../phrases/presentation/phrase_book_provider.dart';
import '../../../reading/data/reading_gloss.dart';
import '../../../shared/presentation/pad/app_design_tokens.dart';
import '../../../words/presentation/learner_level_provider.dart';
import '../../../words/presentation/word_book_provider.dart';
import '../../domain/episode_word_cards.dart';
import '../player_mock_state.dart';
import 'study_word_cards_tab.dart';

/// What the learner chose on the episode finish page.
class EpisodeFinishResult {
  const EpisodeFinishResult.replay() : card = null;

  const EpisodeFinishResult.card(EpisodeWordCard this.card);

  /// Non-null → jump back to the line this card came from.
  final EpisodeWordCard? card;
}

/// Shown once an episode plays to its end (not while looping).
///
/// Two things sit side by side: a short speaking session built from this
/// episode's subtitles, and this episode's word cards. Everything here reuses
/// the existing coach tab and word card tab — no new chat page, no new deck.
class EpisodeFinishPage extends ConsumerWidget {
  const EpisodeFinishPage({
    required this.episodeId,
    required this.lines,
    this.courseTitle = '',
    this.episodeTitle = '',
    super.key,
  });

  final String episodeId;
  final String courseTitle;
  final String episodeTitle;
  final List<PlayerSubtitleLine> lines;

  bool get _hasLines =>
      lines.any((PlayerSubtitleLine line) => line.english.trim().isNotEmpty);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final int learnThreshold = ref.watch(adaptiveReadingFreqThresholdProvider);
    final ReadingFrequencyLexicon? lexicon = ref
        .watch(readingFrequencyLexiconProvider)
        .asData
        ?.value;
    final List<EpisodeWordCard> cards = buildEpisodeWordCards(
      episodeId: episodeId,
      lines: lines,
      words: ref.watch(wordBookProvider),
      phrases: ref.watch(phraseBookProvider),
      learnThreshold: learnThreshold,
      freqRankOf: lexicon?.rankOf,
    );
    final String title = episodeTitle.trim().isNotEmpty
        ? episodeTitle.trim()
        : (courseTitle.trim().isNotEmpty ? courseTitle.trim() : '本集');
    final String subtitle = episodeTitle.trim().isNotEmpty
        ? courseTitle.trim()
        : '';

    return Scaffold(
      backgroundColor: AppDesignTokens.softWhite,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Align(
                    alignment: Alignment.centerRight,
                    child: IconButton(
                      tooltip: '返回播放器',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(
                        Icons.close_rounded,
                        color: AppDesignTokens.textSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Center(
                    child: Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        color: AppDesignTokens.successSoft,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.check_rounded,
                        size: 34,
                        color: AppDesignTokens.brandGreenDark,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    '本集结束',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppDesignTokens.textSecondary,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.4,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppDesignTokens.textPrimary,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      height: 1.3,
                    ),
                  ),
                  if (subtitle.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppDesignTokens.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  if (_hasLines)
                    _ActionCard(
                      title: '用这集练 5 分钟',
                      detail: '外教用这一集的台词和你聊：发生了什么、你怎么看',
                      highlight: true,
                      onTap: () => _openEpisodeCoach(context),
                    )
                  else
                    const _HintCard(
                      text:
                          '这一集还没有可用的英文字幕，暂时不能开口。'
                          '回到播放器补好字幕后再来。',
                    ),
                  const SizedBox(height: 12),
                  _ActionCard(
                    title: '本集单词卡',
                    detail: cards.isEmpty
                        ? '这一集还没有可收的词'
                        : '${cards.length} 张，点一张回到那一句',
                    highlight: false,
                    enabled: cards.isNotEmpty,
                    onTap: cards.isEmpty
                        ? null
                        : () => _openWordCards(context, cards),
                  ),
                  const SizedBox(height: 12),
                  TextButton.icon(
                    onPressed: () => Navigator.of(
                      context,
                    ).pop(const EpisodeFinishResult.replay()),
                    icon: Icon(
                      Icons.replay_rounded,
                      color: AppDesignTokens.textSecondary,
                    ),
                    label: Text(
                      '重播本集',
                      style: TextStyle(
                        color: AppDesignTokens.textSecondary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openEpisodeCoach(BuildContext context) async {
    final String excerpt = _episodeExcerpt(lines);
    final String topic = episodeTitle.trim().isNotEmpty
        ? episodeTitle.trim()
        : (courseTitle.trim().isNotEmpty ? courseTitle.trim() : '本集视频');
    final Widget coach = StudyOralCoachTab(
      topicSummary: '本集 · $topic',
      articleExcerpt: excerpt,
      courseTitle: courseTitle,
      episodeTitle: episodeTitle,
      hasTranscript: excerpt.isNotEmpty,
      episodeId: episodeId,
      initialScenarioId: 'episode_story',
      sessionBudget: const Duration(minutes: 5),
      embedded: true,
    );
    final double sheetHeight = MediaQuery.sizeOf(context).height * 0.82;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: AppDesignTokens.appWhite,
      builder: (BuildContext sheetContext) {
        return SizedBox(
          height: sheetHeight,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        '用本集练 5 分钟',
                        style: TextStyle(
                          color: AppDesignTokens.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: '关闭',
                      onPressed: () => Navigator.pop(sheetContext),
                      icon: Icon(
                        Icons.close_rounded,
                        color: AppDesignTokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(child: coach),
            ],
          ),
        );
      },
    );
  }

  Future<void> _openWordCards(
    BuildContext context,
    List<EpisodeWordCard> cards,
  ) async {
    final double sheetHeight = MediaQuery.sizeOf(context).height * 0.82;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: AppDesignTokens.appWhite,
      builder: (BuildContext sheetContext) {
        return SizedBox(
          height: sheetHeight,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        '本集单词卡',
                        style: TextStyle(
                          color: AppDesignTokens.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: '关闭',
                      onPressed: () => Navigator.pop(sheetContext),
                      icon: Icon(
                        Icons.close_rounded,
                        color: AppDesignTokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: StudyWordCardsTab(
                  cards: cards,
                  episodeId: episodeId,
                  onJumpToCard: (EpisodeWordCard card) {
                    Navigator.of(sheetContext).pop();
                    Navigator.of(context).pop(EpisodeFinishResult.card(card));
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Condenses the episode transcript into a bounded prompt for the coach.
///
/// Same shape as the in-player excerpt: head, middle and tail so a long
/// episode still gives the coach a sense of the whole arc.
String _episodeExcerpt(List<PlayerSubtitleLine> lines, {int maxChars = 3500}) {
  final List<String> english = <String>[];
  for (final PlayerSubtitleLine line in lines) {
    final String en = line.english.trim();
    if (en.isEmpty || !RegExp('[A-Za-z]').hasMatch(en)) continue;
    english.add(en);
  }
  if (english.isEmpty) return '';
  final List<String> picked;
  if (english.length <= 30) {
    picked = english;
  } else {
    const int takeEach = 10;
    final int midStart = ((english.length - takeEach) / 2).floor().clamp(
      0,
      english.length,
    );
    picked = <String>[
      ...english.take(takeEach),
      ...english.skip(midStart).take(takeEach),
      ...english.skip(english.length - takeEach),
    ];
  }
  final StringBuffer buffer = StringBuffer();
  for (final String en in picked) {
    if (buffer.isNotEmpty && buffer.length + en.length + 1 > maxChars) break;
    if (buffer.isNotEmpty) buffer.write(' ');
    buffer.write(en);
  }
  return buffer.toString();
}

class _ActionCard extends StatelessWidget {
  const _ActionCard({
    required this.title,
    required this.detail,
    required this.highlight,
    this.enabled = true,
    this.onTap,
  });

  final String title;
  final String detail;
  final bool highlight;
  final bool enabled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final Color background = highlight
        ? AppDesignTokens.brandGreen
        : AppDesignTokens.appWhite;
    final Color titleColor = highlight
        ? AppDesignTokens.onAccent
        : AppDesignTokens.textPrimary;
    final Color detailColor = highlight
        ? AppDesignTokens.onAccent.withValues(alpha: 0.9)
        : AppDesignTokens.textSecondary;
    return Opacity(
      opacity: enabled ? 1 : 0.55,
      child: Material(
        color: background,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onTap : null,
          child: Container(
            padding: const EdgeInsets.fromLTRB(18, 16, 14, 16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: highlight
                  ? null
                  : Border.all(color: AppDesignTokens.borderGray),
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        title,
                        style: TextStyle(
                          color: titleColor,
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        detail,
                        style: TextStyle(
                          color: detailColor,
                          fontSize: 13,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  Icons.chevron_right_rounded,
                  color: highlight
                      ? AppDesignTokens.onAccent
                      : AppDesignTokens.textSecondary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HintCard extends StatelessWidget {
  const _HintCard({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppDesignTokens.infoSoft,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: AppDesignTokens.textSecondary,
          fontSize: 13,
          height: 1.5,
        ),
      ),
    );
  }
}
