import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../router/app_router.dart';
import '../../import_course/data/bilibili_episode_prepare.dart';
import '../../library/presentation/library_catalog_provider.dart';
import '../../library/presentation/library_mock_data.dart';
import '../../player/presentation/player_mock_state.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../shared/domain/subtitle_letter_case.dart';
import '../../shared/presentation/media/cover_image.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../player/presentation/subtitle_file_persist.dart';
import '../data/review_clip_frame_cache.dart';
import '../domain/daily_review.dart';
import 'review_clip_player_sheet.dart';
import 'review_source_interaction.dart';

/// Compact 原句 + 来源 strip for rich word card (讲解 / post-reveal).
class ReviewSourceEncounterStrip extends ConsumerStatefulWidget {
  const ReviewSourceEncounterStrip({
    required this.source,
    required this.word,
    required this.letterCase,
    this.speaking = false,
    this.onSpeakSentence,
    this.onSelectRelatedSource,
    this.onLaunchClip,
    this.dense = false,
    super.key,
  });

  final ReviewSource source;
  final String word;
  final String letterCase;
  final bool speaking;
  final Future<void> Function()? onSpeakSentence;
  final ValueChanged<ReviewSourceLink>? onSelectRelatedSource;
  final VoidCallback? onLaunchClip;
  final bool dense;

  @override
  ConsumerState<ReviewSourceEncounterStrip> createState() =>
      _ReviewSourceEncounterStripState();
}

class _ReviewSourceEncounterStripState
    extends ConsumerState<ReviewSourceEncounterStrip> {
  bool _moreSourcesOpen = false;

  Future<void> _openEncounter() async {
    await activateReviewSourceEncounter(
      context,
      ref,
      widget.source,
      onSearchClip: widget.onLaunchClip,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.source.hasLearnedEncounter) {
      return const SizedBox.shrink();
    }

    final bool isReading = reviewSourceIsReading(widget.source);
    final ReviewReadingSnippet? reading = isReading
        ? resolveReviewReadingSnippet(ref, widget.source)
        : null;
    final bool hasLocalVideo = reviewSourceHasLocalVideo(ref, widget.source);

    final String sentence = formatSubtitleLetterCase(
      widget.source.english.trim(),
      widget.letterCase,
    );
    final String chinese = widget.source.chinese.trim();
    final String label = widget.source.sourceLabel.trim();
    final String? time = widget.source.time?.trim();
    final List<ReviewSourceLink> alternates =
        widget.source.alternateEncounterLinks;
    final String sourceLine = isReading && reading != null
        ? reading.locationLabel
        : <String>[
            if (label.isNotEmpty) label,
            if (time != null && time.isNotEmpty) time,
          ].join(' · ');
    final String tapHint = isReading
        ? '点击查看阅读前后文与定位'
        : hasLocalVideo
            ? '点击播放约 2 秒原片片段'
            : '点击回到原片或检索例句';

    return Material(
      color: AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => unawaited(_openEncounter()),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppDesignTokens.borderGray),
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(12, widget.dense ? 8 : 10, 12, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (sentence.isNotEmpty) ...<Widget>[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              '原句',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: AppDesignTokens.brandGreenDark,
                              ),
                            ),
                            const SizedBox(height: 4),
                            _HighlightedSentence(
                              sentence: sentence,
                              word: widget.word,
                              darkTheme: true,
                            ),
                            if (chinese.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  chinese,
                                  style: TextStyle(
                                    fontSize: 12,
                                    height: 1.45,
                                    color: AppDesignTokens.textSecondary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (widget.onSpeakSentence != null)
                        IconButton(
                          tooltip: '朗读原句',
                          visualDensity: VisualDensity.compact,
                          onPressed: widget.speaking
                              ? null
                              : () => unawaited(widget.onSpeakSentence!()),
                          icon: const Icon(Icons.volume_up_rounded, size: 20),
                          color: AppDesignTokens.brandGreenDark,
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
                if (isReading &&
                    reading != null &&
                    reading.excerpt.isNotEmpty) ...<Widget>[
                  Text(
                    '前后文',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: AppDesignTokens.brandGreenDark,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    reading.excerpt,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.5,
                      color: AppDesignTokens.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                if (sourceLine.isNotEmpty)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Icon(
                        isReading
                            ? Icons.menu_book_outlined
                            : Icons.ondemand_video_outlined,
                        size: 16,
                        color: AppDesignTokens.textSecondary,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              '来源',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: AppDesignTokens.brandGreenDark,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              sourceLine,
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.4,
                                fontWeight: FontWeight.w700,
                                color: AppDesignTokens.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.play_circle_outline,
                        size: 18,
                        color: AppDesignTokens.brandGreenDark,
                      ),
                    ],
                  ),
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    '爱快英语 · $tapHint',
                    style: TextStyle(
                      fontSize: 10,
                      color: AppDesignTokens.textSecondary,
                    ),
                  ),
                ),
                if (alternates.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: () =>
                          setState(() => _moreSourcesOpen = !_moreSourcesOpen),
                      child: Text(
                        _moreSourcesOpen
                            ? '收起更多来源'
                            : '更多来源（${alternates.length}）',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: AppDesignTokens.brandGreenDark,
                        ),
                      ),
                    ),
                  ),
                  if (_moreSourcesOpen)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: <Widget>[
                          for (final ReviewSourceLink link in alternates)
                            _RelatedSourceChip(
                              link: link,
                              selected: false,
                              onTap: widget.onSelectRelatedSource == null
                                  ? null
                                  : () => widget.onSelectRelatedSource!(link),
                            ),
                        ],
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// BaiCiZhan-style context block: frame/cover + subtitle example + source + clip.
class ReviewSourceContextPanel extends ConsumerStatefulWidget {
  const ReviewSourceContextPanel({
    required this.source,
    required this.word,
    required this.onSpeakSentence,
    this.speaking = false,
    this.compact = false,
    this.hideSentence = false,
    this.onSelectRelatedSource,
    this.onLaunchClip,
    super.key,
  });

  final ReviewSource source;
  final String word;
  final Future<void> Function() onSpeakSentence;
  final bool speaking;
  final bool compact;
  /// When true (e.g. cloze front), keep source/clip but hide the subtitle line.
  final bool hideSentence;
  /// Switch example/frame to another distinct video/article/book hit.
  final ValueChanged<ReviewSourceLink>? onSelectRelatedSource;
  final VoidCallback? onLaunchClip;

  @override
  ConsumerState<ReviewSourceContextPanel> createState() =>
      _ReviewSourceContextPanelState();
}

class _ReviewSourceContextPanelState
    extends ConsumerState<ReviewSourceContextPanel> {
  final ReviewClipFrameCache _frames = const ReviewClipFrameCache();
  String? _framePath;
  bool _loadingFrame = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadFrame());
  }

  @override
  void didUpdateWidget(covariant ReviewSourceContextPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source.episodeId != widget.source.episodeId ||
        oldWidget.source.startMs != widget.source.startMs ||
        oldWidget.source.time != widget.source.time) {
      _framePath = null;
      unawaited(_loadFrame());
    }
  }

  ({LibraryCourseData course, LibraryEpisodeItem episode})? _resolveEpisode() {
    final String? episodeId = widget.source.episodeId?.trim();
    if (episodeId == null || episodeId.isEmpty) return null;
    for (final LibraryCourseData course in ref.read(libraryCatalogProvider)) {
      for (final LibraryEpisodeItem episode in course.episodes) {
        if (episode.id == episodeId) {
          return (course: course, episode: episode);
        }
      }
    }
    return null;
  }

  int? _startMs() {
    if (widget.source.startMs != null) return widget.source.startMs;
    return PlayerMockState.parseTimestampToMsPublic(widget.source.time);
  }

  int _clipDurationMs() {
    final int? start = _startMs();
    final int? end = widget.source.endMs;
    if (start != null && end != null && end > start) {
      return (end - start).clamp(1200, 3500);
    }
    return 2000;
  }

  Future<void> _loadFrame() async {
    final hit = _resolveEpisode();
    final String? video = hit?.episode.videoAsset;
    final int? start = _startMs();
    if (hit == null ||
        video == null ||
        !isUsableLocalVideoPath(video) ||
        start == null) {
      return;
    }
    setState(() => _loadingFrame = true);
    try {
      final File? file = await _frames.resolve(
        episodeId: hit.episode.id,
        videoPath: video,
        positionMs: start,
      );
      if (!mounted) return;
      setState(() {
        _framePath = file?.path;
        _loadingFrame = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingFrame = false);
    }
  }

  Future<void> _playClip() async {
    await playReviewSourceShortClip(context, ref, widget.source);
  }

  Future<void> _activateEncounter() async {
    await activateReviewSourceEncounter(
      context,
      ref,
      widget.source,
      onSearchClip: widget.onLaunchClip,
    );
  }

  void _openFullPlayer({bool shadowing = false}) {
    final ReviewReadingSnippet? reading = reviewSourceIsReading(widget.source)
        ? resolveReviewReadingSnippet(ref, widget.source)
        : null;
    openReviewSourceDestination(
      context,
      ref,
      widget.source,
      reading: reading,
      shadowing: shadowing,
    );
  }

  String? _coverFallback(
    ({LibraryCourseData course, LibraryEpisodeItem episode})? hit,
  ) {
    if (hit == null) return null;
    final String episodeCover = hit.episode.coverImage.trim();
    if (episodeCover.isNotEmpty) return episodeCover;
    final String courseCover = hit.course.coverImage.trim();
    if (courseCover.isNotEmpty) return courseCover;
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final String letterCase = ref.watch(
      learningSettingsProvider.select(
        (LearningSettingsState settings) => settings.subtitleLetterCase,
      ),
    );
    final String sentence = widget.hideSentence
        ? ''
        : formatSubtitleLetterCase(widget.source.english.trim(), letterCase);
    final String chinese =
        widget.hideSentence ? '' : widget.source.chinese.trim();
    final String label = widget.source.sourceLabel.trim();
    final String? time = widget.source.time?.trim();
    final bool isReading = reviewSourceIsReading(widget.source);
    final ReviewReadingSnippet? reading = isReading
        ? resolveReviewReadingSnippet(ref, widget.source)
        : null;
    final hit = _resolveEpisode();
    final String? cover = _framePath ?? _coverFallback(hit);
    final bool hasVideo = hit != null &&
        isUsableLocalVideoPath(hit.episode.videoAsset);
    final bool hasContext = sentence.isNotEmpty ||
        label.isNotEmpty ||
        cover != null ||
        hasVideo ||
        widget.source.relatedSources.isNotEmpty;
    if (!hasContext) return const SizedBox.shrink();

    final double imageHeight = widget.compact ? 132 : 168;

    final bool darkCard = widget.compact;
  final Color panelFill =
        darkCard ? AppDesignTokens.appWhite : const Color(0xFFF0F7FF);
    final Color panelBorder = darkCard
        ? AppDesignTokens.borderGray
        : const Color(0xFFBFDBFE);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: panelFill,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: panelBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (cover != null && cover.isNotEmpty) ...<Widget>[
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: SizedBox(
                height: imageHeight,
                width: double.infinity,
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    CoverImage(path: cover, fit: BoxFit.cover),
                    if (_loadingFrame)
                      const ColoredBox(
                        color: Color(0x33000000),
                        child: Center(
                          child: SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      ),
                    if (hasVideo)
                      Positioned(
                        right: 10,
                        bottom: 10,
                        child: Material(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(999),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(999),
                            onTap: () => unawaited(_playClip()),
                            child: const Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Icon(
                                    Icons.play_arrow_rounded,
                                    color: Colors.white,
                                    size: 18,
                                  ),
                                  SizedBox(width: 4),
                                  Text(
                                    '约2秒',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
          ] else if (hasVideo) ...<Widget>[
            OutlinedButton.icon(
              onPressed: () => unawaited(_playClip()),
              icon: const Icon(Icons.play_circle_outline_rounded),
              label: const Text('播放原片约 2 秒'),
            ),
            const SizedBox(height: 8),
          ],
          if (sentence.isNotEmpty) ...<Widget>[
            Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => unawaited(_activateEncounter()),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      IconButton(
                        tooltip: '朗读原句',
                        onPressed: widget.speaking
                            ? null
                            : () => unawaited(widget.onSpeakSentence()),
                        icon: const Icon(Icons.volume_up_rounded),
                        visualDensity: VisualDensity.compact,
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              '原句',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: AppDesignTokens.brandGreenDark,
                              ),
                            ),
                            const SizedBox(height: 4),
                            _HighlightedSentence(
                              sentence: sentence,
                              word: widget.word,
                              darkTheme: widget.compact,
                            ),
                            if (chinese.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  chinese,
                                  style: TextStyle(
                                    fontSize: 13,
                                    height: 1.45,
                                    color: AppDesignTokens.textSecondary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (isReading &&
                reading != null &&
                reading.excerpt.isNotEmpty) ...<Widget>[
              Text(
                '前后文',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: AppDesignTokens.brandGreenDark,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                reading.excerpt,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.5,
                  color: AppDesignTokens.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
            ],
            const SizedBox(height: 4),
          ],
          Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => unawaited(_activateEncounter()),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
            children: <Widget>[
              Icon(
                hasVideo ? Icons.ondemand_video_rounded : Icons.menu_book_rounded,
                size: 16,
                color: AppDesignTokens.textSecondary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '来源',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: AppDesignTokens.brandGreenDark,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isReading && reading != null
                          ? reading.locationLabel
                          : <String>[
                              if (label.isNotEmpty) label,
                              if (time != null && time.isNotEmpty) time,
                            ].join(' · '),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppDesignTokens.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              if (hasVideo ||
                  (widget.source.episodeId ?? '')
                      .trim()
                      .startsWith('reading:'))
                TextButton(
                  onPressed: _openFullPlayer,
                  child: Text(
                    (widget.source.episodeId ?? '')
                            .trim()
                            .startsWith('reading:')
                        ? '打开原文'
                        : '打开原片',
                  ),
                ),
              if (hasVideo)
                TextButton(
                  onPressed: () => _openFullPlayer(shadowing: true),
                  child: const Text('跟读这句'),
                ),
            ],
                ),
              ),
            ),
          ),
          if (widget.source.relatedSources.length > 1) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              widget.compact ? '更多来源' : '还出现在这些出处',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: AppDesignTokens.textSecondary,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                for (final ReviewSourceLink link
                    in widget.source.relatedSources)
                  _RelatedSourceChip(
                    link: link,
                    selected: _isSelectedRelated(link),
                    onTap: widget.onSelectRelatedSource == null
                        ? null
                        : () => widget.onSelectRelatedSource!(link),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  bool _isSelectedRelated(ReviewSourceLink link) {
    final String? episode = widget.source.episodeId?.trim();
    if (episode != null &&
        episode.isNotEmpty &&
        link.episodeId != null &&
        link.episodeId!.trim() == episode) {
      return true;
    }
    return link.label == widget.source.sourceLabel ||
        link.displayLabel == widget.source.sourceLabel;
  }
}

class _RelatedSourceChip extends StatelessWidget {
  const _RelatedSourceChip({
    required this.link,
    required this.selected,
    this.onTap,
  });

  final ReviewSourceLink link;
  final bool selected;
  final VoidCallback? onTap;

  IconData get _icon {
    switch (link.mediaKind.trim()) {
      case '文章':
        return Icons.article_outlined;
      case '书籍':
        return Icons.menu_book_outlined;
      case '视频':
        return Icons.ondemand_video_outlined;
      default:
        return Icons.place_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    return FilterChip(
      selected: selected,
      showCheckmark: false,
      avatar: Icon(_icon, size: 16),
      label: Text(
        link.displayLabel,
        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
      ),
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      onSelected: onTap == null ? null : (_) => onTap!(),
    );
  }
}

class _HighlightedSentence extends StatelessWidget {
  const _HighlightedSentence({
    required this.sentence,
    required this.word,
    this.darkTheme = false,
  });

  final String sentence;
  final String word;
  final bool darkTheme;

  @override
  Widget build(BuildContext context) {
    final String needle = word.trim();
    final TextStyle base = TextStyle(
      fontSize: darkTheme ? 14 : 16,
      height: 1.5,
      fontWeight: FontWeight.w700,
      color: darkTheme
          ? AppDesignTokens.textPrimary
          : const Color(0xFF111827),
    );
    if (needle.isEmpty) {
      return Text(sentence, style: base);
    }
    final RegExp re = RegExp(
      RegExp.escape(needle),
      caseSensitive: false,
    );
    final List<InlineSpan> spans = <InlineSpan>[];
    int cursor = 0;
    for (final Match match in re.allMatches(sentence)) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: sentence.substring(cursor, match.start)));
      }
      spans.add(
        TextSpan(
          text: sentence.substring(match.start, match.end),
          style: TextStyle(
            color: darkTheme
                ? AppDesignTokens.brandGreenDark
                : const Color(0xFF1D4ED8),
            fontWeight: FontWeight.w900,
            backgroundColor: darkTheme
                ? const Color(0xFF243028)
                : const Color(0xFFDBEAFE),
          ),
        ),
      );
      cursor = match.end;
    }
    if (cursor < sentence.length) {
      spans.add(TextSpan(text: sentence.substring(cursor)));
    }
    if (spans.isEmpty) {
      spans.add(TextSpan(text: sentence));
    }
    return Text.rich(TextSpan(style: base, children: spans));
  }
}
