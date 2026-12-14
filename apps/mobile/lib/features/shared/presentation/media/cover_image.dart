import 'dart:async';
import 'dart:math' as math;

import '../perf/frame_jank_meter.dart';

import 'dart:io';

import 'package:flutter/material.dart';

import '../../../../constants/endpoints.dart';
import 'cover_disk_cache.dart';
import 'cover_image_provider.dart';

class CoverImage extends StatelessWidget {
  const CoverImage({
    required this.path,
    required this.fit,
    this.errorBuilder,
    this.placeholder,
    this.cacheExtent,
    super.key,
  });

  final String path;
  final BoxFit fit;
  final ImageErrorWidgetBuilder? errorBuilder;
  final Widget? placeholder;

  ImageFrameBuilder? get _frameBuilder => placeholder == null
      ? null
      : (BuildContext context, Widget child, int? frame, bool synchronous) =>
            frame == null && !synchronous ? placeholder! : child;

  /// Longest-edge decode cap in logical px. Null = layout-driven (local) or
  /// full remote decode. Prefer setting this on small home / list tiles.
  final double? cacheExtent;

  @override
  Widget build(BuildContext context) {
    final Stopwatch coverSw = Stopwatch()..start();
    final Widget built = _buildInner(context);
    if (FrameJankMeter.enabled) {
      FrameJankMeter.spanAccum('lib.cover', coverSw.elapsedMicroseconds);
    }
    return built;
  }

  Widget _buildInner(BuildContext context) {
    final String normalized = _normalizeRemote(path);
    final bool remote = _isRemote(normalized);
    final ImageProvider<Object>? localProvider = remote
        ? null
        : coverImageProviderForPath(normalized);
    if (!remote && localProvider == null) {
      return _buildFallback(
        context,
        StateError('Unsupported or empty local cover path: $path'),
      );
    }

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double logicalSize =
            cacheExtent ??
            math.max(
              constraints.hasBoundedWidth ? constraints.maxWidth : 0,
              constraints.hasBoundedHeight ? constraints.maxHeight : 0,
            );
        final double pixelSize = logicalSize > 0
            ? logicalSize * MediaQuery.devicePixelRatioOf(context)
            : 1024;
        // Bucket sizes to reuse cached thumbnails while resizing the window.
        // Bound the longest edge and preserve the source aspect ratio.
        final int decodeSize = ((pixelSize / 64).ceil() * 64).clamp(64, 2048);
        // Prefer Image.network for all remotes: cacheWidth-only keeps aspect,
        // and avoids ResizeImage(NetworkImage) which re-decodes on rebuilds
        // and was a major source of video-home jank when many posters paint.
        if (remote) {
          final Map<String, String> headers = _remoteHeadersFor(normalized);
          final File? cached = CoverDiskCache.cachedFile(normalized);
          if (cached != null) {
            return Image(
              image: CoverDiskCache.provider(cached, decodeSize),
              fit: fit,
              errorBuilder: errorBuilder,
              frameBuilder: _frameBuilder,
              gaplessPlayback: placeholder == null,
              filterQuality: FilterQuality.low,
            );
          }
          // 冷启动首屏：先用网络图顶上，同时落盘，下一次进入直接读文件。
          unawaited(CoverDiskCache.ensure(normalized, headers: headers));
          return Image.network(
            normalized,
            headers: headers,
            fit: fit,
            errorBuilder: errorBuilder,
            frameBuilder: _frameBuilder,
            gaplessPlayback: placeholder == null,
            filterQuality: FilterQuality.low,
            cacheWidth: decodeSize,
          );
        }
        return Image(
          image: ResizeImage(
            localProvider!,
            width: decodeSize,
            height: decodeSize,
            policy: ResizeImagePolicy.fit,
          ),
          fit: fit,
          errorBuilder: errorBuilder,
          frameBuilder: _frameBuilder,
          gaplessPlayback: placeholder == null,
          filterQuality: FilterQuality.low,
        );
      },
    );
  }

  bool _isBilibili(String url) {
    final String lower = url.toLowerCase();
    return lower.contains('bilibili') ||
        lower.contains('hdslb.com') ||
        lower.contains('biliimg');
  }

  bool _isRemote(String value) {
    return value.startsWith('http://') || value.startsWith('https://');
  }

  Map<String, String> _remoteHeadersFor(String url) {
    final bool bilibili = _isBilibili(url);
    if (!bilibili) {
      return const <String, String>{
        'User-Agent':
            'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 '
            '(KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36',
      };
    }
    return const <String, String>{
      'Referer': 'https://www.bilibili.com',
      'User-Agent':
          'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 '
          '(KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36',
    };
  }

  String _normalizeRemote(String value) {
    final String trimmed = value.trim();
    if (trimmed.startsWith('//')) {
      return 'https:$trimmed';
    }
    if (trimmed.startsWith('http://')) {
      return 'https://${trimmed.substring('http://'.length)}';
    }
    // Relative ECS media / OSS-redirect paths → absolute API host URL.
    if (trimmed.startsWith('/media/') ||
        trimmed.startsWith('/api/content/media/')) {
      final String base = Endpoints.normalizeBaseUrl(
        Endpoints.baseUrl,
      ).replaceAll(RegExp(r'/$'), '');
      return '$base$trimmed';
    }
    return trimmed;
  }

  Widget _buildFallback(BuildContext context, Object error) {
    if (errorBuilder != null) {
      return errorBuilder!(context, error, null);
    }
    return const SizedBox.shrink();
  }
}
