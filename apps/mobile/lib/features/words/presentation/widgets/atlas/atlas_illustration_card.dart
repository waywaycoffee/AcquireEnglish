import 'package:flutter/material.dart';

import '../../../../shared/presentation/pad/app_design_tokens.dart';

/// Square illustration word card inspired by Word Atlas (词光).
///
/// Shows remote WebP art when [imageUrl] is set; otherwise a typographic plate.
class AtlasIllustrationCard extends StatelessWidget {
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

  static const List<Color> _hues = <Color>[
    Color(0xFFC4573A),
    Color(0xFF7F9B77),
    Color(0xFFD9A03A),
    Color(0xFF5F7FA3),
    Color(0xFFA86B8C),
    Color(0xFF4E7C76),
  ];

  Color get _plateHue {
    final int idx = word.isEmpty ? 0 : word.codeUnitAt(0) % _hues.length;
    return _hues[idx];
  }

  @override
  Widget build(BuildContext context) {
    final bool hasImg = imageUrl.trim().isNotEmpty;
    return Material(
      color: AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: height,
          width: double.infinity,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              if (hasImg)
                Image.network(
                  imageUrl,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => _Plate(
                    word: word,
                    hue: _plateHue,
                    showWord: showWord,
                  ),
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
                _Plate(word: word, hue: _plateHue, showWord: showWord),
              if (cefr.isNotEmpty || topic.isNotEmpty)
                Positioned(
                  left: 10,
                  top: 10,
                  child: Wrap(
                    spacing: 6,
                    children: <Widget>[
                      if (cefr.isNotEmpty) _Chip(label: cefr),
                      if (topic.isNotEmpty) _Chip(label: topic),
                    ],
                  ),
                ),
              if (showScenarioChrome)
                Positioned(
                  left: 10,
                  bottom: (showWord || gloss.isNotEmpty || ipa.isNotEmpty) ? 72 : 10,
                  child: _Chip(label: '情景插画'),
                ),
              if (showScenarioChrome)
                Positioned(
                  right: 10,
                  bottom: (showWord || gloss.isNotEmpty || ipa.isNotEmpty) ? 72 : 10,
                  child: Text(
                    '爱快英语',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.82),
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              if (showWord || gloss.isNotEmpty || ipa.isNotEmpty)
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
                          if (showWord)
                            Text(
                              word,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          if (ipa.isNotEmpty)
                            Text(
                              ipa,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.85),
                                fontSize: 13,
                              ),
                            ),
                          if (gloss.isNotEmpty)
                            Text(
                              gloss,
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
