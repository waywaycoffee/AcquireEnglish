import 'package:flutter/material.dart';

import '../../../import_course/data/bilibili_cover_refresh.dart';
import '../../../shared/presentation/media/cover_image.dart';
import 'cover_recovery.dart';

class LibraryCoursePoster extends StatelessWidget {
  const LibraryCoursePoster({
    required this.title,
    required this.path,
    required this.borderRadius,
    this.alternatives = const <String>[],
    this.localVideo,
    this.bvid = '',
    this.fit = BoxFit.cover,
    super.key,
  });

  final List<String> alternatives;
  final String? localVideo;
  final String bvid;
  final String title;
  final String path;
  final BorderRadius borderRadius;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final List<String> paths = <String>{path, ...alternatives}
        .map((String p) => p.trim())
        .map((String p) => p.startsWith('//') ? 'https:$p' : p)
        .where(isDisplayableCover)
        .take(4)
        .toList();
    final Widget fallback = _PosterPlaceholder(
      title: title,
      borderRadius: borderRadius,
    );
    Widget render(int index) {
      if (index < paths.length) {
        return CoverImage(
          placeholder: fallback,
          path: paths[index],
          fit: fit,
          errorBuilder: (_, _, _) => render(index + 1),
        );
      }
      final String video = localVideo?.trim() ?? '';
      if (video.isEmpty && bvid.isEmpty) return fallback;
      return _RecoveredCover(
        key: ValueKey<(String, String)>((video, bvid)),
        bvid: bvid,
        source: video,
        fit: fit,
        fallback: fallback,
      );
    }

    return ClipRRect(borderRadius: borderRadius, child: render(0));
  }
}

class _RecoveredCover extends StatefulWidget {
  const _RecoveredCover({
    required this.source,
    required this.bvid,
    required this.fit,
    required this.fallback,
    super.key,
  });
  final String source;
  final String bvid;
  final BoxFit fit;
  final Widget fallback;
  @override
  State<_RecoveredCover> createState() => _RecoveredCoverState();
}

class _RecoveredCoverState extends State<_RecoveredCover> {
  late final Future<String?> _poster = recoverVideoPoster(
    widget.source,
    widget.bvid,
  );
  @override
  Widget build(BuildContext context) => FutureBuilder<String?>(
    future: _poster,
    builder: (_, AsyncSnapshot<String?> s) => s.data == null
        ? widget.fallback
        : CoverImage(
            placeholder: widget.fallback,
            path: s.data!,
            fit: widget.fit,
            errorBuilder: (_, _, _) => widget.fallback,
          ),
  );
}

class LibraryCoursePosterTitle extends StatelessWidget {
  const LibraryCoursePosterTitle({required this.title, super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      maxLines: 3,
      textAlign: TextAlign.center,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w900,
        height: 1.15,
        color: Colors.white,
      ),
    );
  }
}

class _PosterPlaceholder extends StatelessWidget {
  const _PosterPlaceholder({required this.title, required this.borderRadius});

  final String title;
  final BorderRadius borderRadius;

  @override
  Widget build(BuildContext context) {
    final int seed = title.runes.fold<int>(
      0,
      (int n, int c) => (n * 31 + c) % 360,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            HSLColor.fromAHSL(1, seed.toDouble(), .49, .36).toColor(),
            const Color(0xff19162d),
          ],
        ),
      ),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints box) => Stack(
          fit: StackFit.expand,
          children: <Widget>[
            const Positioned(
              right: -12,
              bottom: -14,
              child: Icon(
                Icons.movie_creation_outlined,
                size: 82,
                color: Colors.white12,
              ),
            ),
            Center(
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: SizedBox(
                    width: box.maxWidth.clamp(88, 250),
                    child: LibraryCoursePosterTitle(
                      title: title.isEmpty ? '视频' : title,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
