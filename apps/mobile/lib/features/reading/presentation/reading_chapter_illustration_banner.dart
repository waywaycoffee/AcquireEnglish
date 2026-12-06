import 'package:flutter/material.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';
import '../domain/reading_chapter_illustrations.dart';
import 'reading_text_spans.dart';

/// Chapter header illustration / soft backdrop for the immersive reader.
class ReadingChapterIllustrationBanner extends StatelessWidget {
  const ReadingChapterIllustrationBanner({
    required this.illustration,
    required this.dark,
    this.asBackground = false,
    super.key,
  });

  final ReadingChapterIllustration illustration;
  final bool dark;
  final bool asBackground;

  @override
  Widget build(BuildContext context) {
    final Color border = dark
        ? AppDesignTokens.borderGray.withValues(alpha: 0.35)
        : AppDesignTokens.borderGray.withValues(alpha: 0.55);
    final Color captionColor = readingMutedColor(dark);

    final Widget image = ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Image.network(
        illustration.imageUrl,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        loadingBuilder:
            (BuildContext context, Widget child, ImageChunkEvent? ev) {
              if (ev == null) return child;
              return SizedBox(
                height: asBackground ? 0 : 160,
                child: Center(
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppDesignTokens.textSecondary.withValues(
                        alpha: 0.6,
                      ),
                    ),
                  ),
                ),
              );
            },
        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
      ),
    );

    if (asBackground) {
      return IgnorePointer(
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            Opacity(opacity: dark ? 0.08 : 0.06, child: image),
            ColoredBox(
              color: readingBackgroundColor(
                dark,
              ).withValues(alpha: dark ? 0.92 : 0.94),
            ),
          ],
        ),
      );
    }

    final String caption = illustration.caption.trim().isNotEmpty
        ? illustration.caption.trim()
        : illustration.chapterTitle.trim();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: border),
            color: dark
                ? AppDesignTokens.appWhite.withValues(alpha: 0.06)
                : AppDesignTokens.appWhite,
          ),
          clipBehavior: Clip.antiAlias,
          child: AspectRatio(aspectRatio: 16 / 9, child: image),
        ),
        if (caption.isNotEmpty) ...<Widget>[
          const SizedBox(height: 6),
          Text(
            caption,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11,
              color: captionColor.withValues(alpha: 0.85),
              fontStyle: FontStyle.italic,
            ),
          ),
        ],
        const SizedBox(height: 16),
      ],
    );
  }
}
