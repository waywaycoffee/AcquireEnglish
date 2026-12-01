import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/presentation/pad/app_design_tokens.dart';
import 'atlas_media_index.dart';
import 'atlas_media_urls.dart' show kAtlasImageHeaders;

/// Square illustration word card inspired by Word Atlas (词光).
///
/// Shows remote WebP art when [imageUrl] is set; otherwise a typographic plate.
/// On load failure, walks [atlasMediaUrlCandidates] before falling back.
class AtlasIllustrationCard extends ConsumerStatefulWidget {
  const AtlasIllustrationCard({
    required this.word,
    this.imageUrl = '',
    this.gloss = '',
    this.ipa = '',
    this.cefr = '',
    this.topic = '',
    this.showWord = true,
    this.showScenarioChrome = false,
    this.height = 200,
    this.onTap,
    super.key,
  });

  final String word;
  final String imageUrl;
  final String gloss;
  final String ipa;
  final String cefr;
  final String topic;
  final bool showWord;
  final bool showScenarioChrome;
  final double height;
  final VoidCallback? onTap;

  @override
  ConsumerState<AtlasIllustrationCard> createState() =>
      _AtlasIllustrationCardState();
}

class _AtlasIllustrationCardState
    extends ConsumerState<AtlasIllustrationCard> {
  static const List<Color> _hues = <Color>[
    Color(0xFFC4573A),
    Color(0xFF7F9B77),
    Color(0xFFD9A03A),
    Color(0xFF5F7FA3),
    Color(0xFFA86B8C),
    Color(0xFF4E7C76),
  ];

  late List<String> _candidates;
  int _index = 0;

  Color get _plateHue {
    final String word = widget.word;
    final int idx = word.isEmpty ? 0 : word.codeUnitAt(0) % _hues.length;
    return _hues[idx];
  }

  void _rebuildCandidates() {
    Map<String, String> index = const <String, String>{};
    try {
      index = ref.read(atlasImageIndexProvider);
    } catch (_) {
      // Widget tests / rare hosts without ProviderScope still render a plate.
    }
    _candidates = atlasIllustrationCandidates(
      lemma: widget.word,
      fallback: widget.imageUrl,
      index: index,
    );
    _index = 0;
  }

  @override
  void initState() {
    super.initState();
    _rebuildCandidates();
  }

  @override
  void didUpdateWidget(covariant AtlasIllustrationCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageUrl != widget.imageUrl ||
        oldWidget.word != widget.word) {
      _rebuildCandidates();
    }
  }

  void _advanceCandidate() {
    if (_index + 1 >= _candidates.length) return;
    setState(() => _index += 1);
  }

  @override
  Widget build(BuildContext context) {
    // Refresh when companion word_atlas* packs finish importing.
    ref.listen<Map<String, String>>(atlasImageIndexProvider, (
      Map<String, String>? previous,
      Map<String, String> next,
    ) {
      if (!mounted) return;
      if (previous == null || previous.length != next.length) {
        setState(_rebuildCandidates);
      }
    });
    final bool hasImg =
        _candidates.isNotEmpty && _index < _candidates.length;
    return Material(
      color: AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: widget.onTap,
        child: SizedBox(
          height: widget.height,
          width: double.infinity,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              if (hasImg)
                Image.network(
                  _candidates[_index],
                  key: ValueKey<String>(_candidates[_index]),
                  fit: BoxFit.cover,
                  headers: kAtlasImageHeaders,
                  filterQuality: FilterQuality.medium,
                  errorBuilder: (_, __, ___) {
                    if (_index + 1 < _candidates.length) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) _advanceCandidate();
                      });
                      return ColoredBox(
                        color: AppDesignTokens.softGray,
                        child: Center(
                          child: SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppDesignTokens.textSecondary,
                            ),
                          ),
                        ),
                      );
                    }
                    return _Plate(
                      word: widget.word,
                      hue: _plateHue,
                      showWord: widget.showWord,
                    );
                  },
                  loadingBuilder: (
                    BuildContext context,
                    Widget child,
                    ImageChunkEvent? progress,
                  ) {
                    if (progress == null) return child;
                    return ColoredBox(
                      color: AppDesignTokens.softGray,
                      child: Center(
                        child: SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppDesignTokens.textSecondary,
                          ),
                        ),
                      ),
                    );
                  },
                )
              else
                _Plate(
                  word: widget.word,
                  hue: _plateHue,
                  showWord: widget.showWord,
                ),
              if (widget.cefr.isNotEmpty || widget.topic.isNotEmpty)
                Positioned(
                  left: 10,
                  top: 10,
                  child: Wrap(
                    spacing: 6,
                    children: <Widget>[
                      if (widget.cefr.isNotEmpty) _Chip(label: widget.cefr),
                      if (widget.topic.isNotEmpty) _Chip(label: widget.topic),
                    ],
                  ),
                ),
              if (widget.showScenarioChrome)
                Positioned(
                  left: 10,
                  bottom: (widget.showWord ||
                          widget.gloss.isNotEmpty ||
                          widget.ipa.isNotEmpty)
                      ? 72
                      : 10,
                  child: _Chip(label: '情景插画'),
                ),
              if (widget.showScenarioChrome)
                Positioned(
                  right: 10,
                  bottom: (widget.showWord ||
                          widget.gloss.isNotEmpty ||
                          widget.ipa.isNotEmpty)
                      ? 72
                      : 10,
                  child: Text(
                    '爱快英语',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.82),
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              if (widget.showWord ||
                  widget.gloss.isNotEmpty ||
                  widget.ipa.isNotEmpty)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: <Color>[
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.72),
                        ],
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 28, 14, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          if (widget.showWord)
                            Text(
                              widget.word,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          if (widget.ipa.isNotEmpty)
                            Text(
                              widget.ipa,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.85),
                                fontSize: 13,
                              ),
                            ),
                          if (widget.gloss.isNotEmpty)
                            Text(
                              widget.gloss,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.92),
                                fontSize: 13,
                                height: 1.3,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Plate extends StatelessWidget {
  const _Plate({
    required this.word,
    required this.hue,
    required this.showWord,
  });

  final String word;
  final Color hue;
  final bool showWord;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: hue.withValues(alpha: 0.35),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              word.isEmpty ? '?' : word.substring(0, 1).toUpperCase(),
              style: TextStyle(
                fontSize: 56,
                fontWeight: FontWeight.w900,
                color: hue,
              ),
            ),
            if (showWord)
              Text(
                word,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppDesignTokens.textPrimary,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
