import 'dart:async';

import 'package:flutter/material.dart';

import '../../shared/presentation/media/cover_image.dart';
import '../data/reading_cover_cache.dart';

/// Stable title-based cover for built-in and imported books.
/// When [coverUrl] is set (ECS Open Library cache), download once then paint
/// from Documents/reading_covers; fall back to cloth if the image fails.
class ReadingBookCover extends StatelessWidget {
  const ReadingBookCover({
    required this.title,
    this.level = '',
    this.subtitle = '',
    this.paletteIndex,
    this.coverUrl = '',
    super.key,
  });

  final String title;
  final String level;

  /// Row position; cycles [palette] so neighbours differ. Falls back to a
  /// title hash.
  final int? paletteIndex;

  final String subtitle;

  /// Optional ECS-hosted classic cover (`/media/reading/covers/...`).
  final String coverUrl;

  /// Cloth colors from the reference shelf (green, rust, navy, mustard,
  /// burgundy, plum, then extras).
  static const List<Color> palette = <Color>[
    Color(0xFF2E4634),
    Color(0xFFA4553A),
    Color(0xFF1F3557),
    Color(0xFFCFA03C),
    Color(0xFF5E2430),
    Color(0xFF4E2228),
    Color(0xFF1F4F55),
    Color(0xFF55602E),
    Color(0xFF3A4A63),
    Color(0xFF8A3B2C),
  ];

  static int seedOf(String title) =>
      title.runes.fold<int>(0, (int value, int rune) => value + rune);

  @override
  Widget build(BuildContext context) {
    final int seed = seedOf(title);
    final Color color = palette[(paletteIndex ?? seed) % palette.length];
    final String url = coverUrl.trim();

    final Widget flatFallback = _FlatClothCover(
      title: title,
      level: level,
      color: color,
    );
    // K12 / ECS jackets: fill the poster tile with the real cover art.
    return AspectRatio(
      aspectRatio: 0.68,
      child: url.isEmpty
          ? flatFallback
          : _RemoteFlatJacket(url: url, fallback: flatFallback),
    );
  }
}

class _FlatClothCover extends StatelessWidget {
  const _FlatClothCover({
    required this.title,
    required this.level,
    required this.color,
  });

  final String title;
  final String level;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final bool lightInk = color.computeLuminance() > 0.55;
    final Color ink = lightInk ? const Color(0xFF3A2A18) : Colors.white;
    final Color muted = lightInk
        ? const Color(0xFF3A2A18).withValues(alpha: 0.7)
        : Colors.white70;

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(3),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x40000000),
            blurRadius: 8,
            offset: Offset(3, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(3),
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            const _ClothWeave(),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: <Color>[
                    Color.lerp(color, Colors.black, 0.18)!,
                    color,
                    Color.lerp(color, Colors.white, 0.06)!,
                  ],
                  stops: const <double>[0, 0.08, 1],
                ),
              ),
            ),
            Container(
              margin: const EdgeInsets.fromLTRB(6, 0, 0, 0),
              padding: const EdgeInsets.fromLTRB(10, 12, 8, 10),
              decoration: BoxDecoration(
                border: Border(
                  left: BorderSide(color: Colors.white.withValues(alpha: 0.28)),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    level.isEmpty ? 'ENGLISH' : level,
                    style: TextStyle(
                      color: muted,
                      fontSize: 9,
                      letterSpacing: 0.4,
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
                          fontSize: 15,
                          height: 1.15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  Divider(color: muted.withValues(alpha: 0.5), height: 8),
                  Text(
                    'ACQUIRE ENGLISH',
                    style: TextStyle(
                      color: muted,
                      fontSize: 7,
                      letterSpacing: 0.3,
                    ),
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

/// Flat poster jacket (K12 textbooks): cache then paint real cover art.
class _RemoteFlatJacket extends StatefulWidget {
  const _RemoteFlatJacket({required this.url, required this.fallback});

  final String url;
  final Widget fallback;

  @override
  State<_RemoteFlatJacket> createState() => _RemoteFlatJacketState();
}

class _RemoteFlatJacketState extends State<_RemoteFlatJacket> {
  String? _localPath;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _localPath = cachedReadingCoverPathSync(widget.url);
    if (_localPath == null) {
      unawaited(_cache());
    }
  }

  @override
  void didUpdateWidget(covariant _RemoteFlatJacket oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _failed = false;
      _localPath = cachedReadingCoverPathSync(widget.url);
      if (_localPath == null) {
        unawaited(_cache());
      }
    }
  }

  Future<void> _cache() async {
    final String? path = await ensureReadingCoverCached(widget.url);
    if (!mounted) return;
    if (path != null && path.isNotEmpty) {
      setState(() => _localPath = path);
    }
  }

  @override
  Widget build(BuildContext context) {
    final String paint = (_localPath != null && _localPath!.isNotEmpty)
        ? _localPath!
        : resolveReadingCoverRemoteUrl(widget.url);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(3),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x40000000),
            blurRadius: 8,
            offset: Offset(3, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(3),
        child: _failed || paint.isEmpty
            ? widget.fallback
            : CoverImage(
                path: paint,
                fit: BoxFit.cover,
                errorBuilder:
                    (BuildContext context, Object error, StackTrace? st) {
                  if (!_failed) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) {
                        setState(() => _failed = true);
                      }
                    });
                  }
                  return widget.fallback;
                },
              ),
      ),
    );
  }
}

class _ClothWeave extends StatelessWidget {
  const _ClothWeave();

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      'assets/img/bookshelf/bookcloth.png',
      repeat: ImageRepeat.repeat,
      scale: 2,
      fit: BoxFit.none,
      alignment: Alignment.topLeft,
      errorBuilder: (BuildContext context, Object error, StackTrace? st) =>
          const ColoredBox(color: Color(0xFF808080)),
    );
  }
}
