import 'package:flutter/material.dart';

import '../../../constants/assets.dart';
import '../../shared/presentation/media/cover_image.dart';
import '../domain/syllabus_book.dart';
import 'word_book_library_theme.dart';

/// Standing hardcover used on the 词书 library shelves.
class WordBookCover extends StatelessWidget {
  const WordBookCover({
    required this.title,
    this.badge = '',
    this.progressLabel = '',
    this.width = 78,
    this.height = 132,
    this.selected = false,
    this.coverUrl = '',
    this.onTap,
    super.key,
  });

  final String title;
  final String badge;
  final String progressLabel;
  final double width;
  final double height;
  final bool selected;
  final String coverUrl;
  final VoidCallback? onTap;

  String? get _coverAsset {
    if (title == kSceneMemoryBookTitle || title.contains('情景记忆')) {
      return Assets.wordBookSceneMemory;
    }
    return null;
  }

  bool get _isSceneMemoryCover {
    final String? asset = _coverAsset;
    return asset != null && asset == Assets.wordBookSceneMemory;
  }

  @override
  Widget build(BuildContext context) {
    final String? coverAsset = _coverAsset;
    final bool sceneDepth = _isSceneMemoryCover;
    final String remote = coverUrl.trim();
    final Widget face = coverAsset != null
        ? Image.asset(
            coverAsset,
            // 立体书封面：完整显示书脊与页边，避免 cover 裁切。
            fit: sceneDepth ? BoxFit.contain : BoxFit.cover,
            filterQuality:
                sceneDepth ? FilterQuality.high : FilterQuality.medium,
          )
        : remote.isNotEmpty
        ? CoverImage(
            path: remote,
            fit: BoxFit.cover,
            errorBuilder: (BuildContext context, Object error, StackTrace? stack) {
              return _ClothFace(
                title: title,
                badge: badge,
                progressLabel: progressLabel,
                selected: selected,
              );
            },
          )
        : _ClothFace(
            title: title,
            badge: badge,
            progressLabel: progressLabel,
            selected: selected,
          );

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        width: width,
        height: height,
        transform: Matrix4.translationValues(0, selected ? -6 : 0, 0),
        decoration: BoxDecoration(
          color: sceneDepth ? const Color(0xFFF3F1EC) : null,
          borderRadius: BorderRadius.circular(sceneDepth ? 6 : 3),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Colors.black.withValues(
                alpha: selected
                    ? 0.35
                    : sceneDepth
                        ? 0.28
                        : 0.22,
              ),
              blurRadius: selected
                  ? 12
                  : sceneDepth
                      ? 14
                      : 8,
              offset: Offset(
                selected ? 4 : (sceneDepth ? 2 : 3),
                selected ? 6 : (sceneDepth ? 8 : 4),
              ),
            ),
          ],
          border: selected
              ? Border.all(color: const Color(0xFFF2E6DA), width: 2)
              : null,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(sceneDepth ? 6 : 3),
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              ColoredBox(
                color: sceneDepth
                    ? const Color(0xFFF3F1EC)
                    : WordBookLibraryTheme.coverColor(title),
                child: sceneDepth
                    ? Padding(
                        padding: const EdgeInsets.all(3),
                        child: face,
                      )
                    : face,
              ),
              if (progressLabel.isNotEmpty &&
                  (coverAsset != null || remote.isNotEmpty))
                Positioned(
                  left: 6,
                  right: 6,
                  bottom: 6,
                  child: Text(
                    progressLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.92),
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      shadows: const <Shadow>[
                        Shadow(blurRadius: 4, color: Colors.black54),
                      ],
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

class _ClothFace extends StatelessWidget {
  const _ClothFace({
    required this.title,
    required this.badge,
    required this.progressLabel,
    required this.selected,
  });

  final String title;
  final String badge;
  final String progressLabel;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final Color color = WordBookLibraryTheme.coverColor(title);
    final bool lightInk = color.computeLuminance() > 0.55;
    final Color ink = lightInk ? const Color(0xFF3A2212) : Colors.white;
    final Color muted = lightInk
        ? const Color(0xFF3A2212).withValues(alpha: 0.65)
        : Colors.white70;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: <Color>[
            Color.lerp(color, Colors.black, 0.18)!,
            color,
            Color.lerp(color, Colors.white, 0.06)!,
          ],
          stops: const <double>[0, 0.1, 1],
        ),
        border: Border(
          left: BorderSide(
            color: Colors.white.withValues(alpha: selected ? 0.55 : 0.28),
            width: selected ? 2 : 1,
          ),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 10, 7, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              badge.isEmpty ? 'WORD' : badge,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: muted,
                fontSize: 9,
                letterSpacing: 0.3,
                fontWeight: FontWeight.w700,
              ),
            ),
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  title,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: ink,
                    fontFamily: 'serif',
                    fontSize: 13,
                    height: 1.15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            if (progressLabel.isNotEmpty)
              Text(
                progressLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: muted, fontSize: 10),
              ),
          ],
        ),
      ),
    );
  }
}
