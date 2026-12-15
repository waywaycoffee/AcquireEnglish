import 'dart:io';

import 'package:flutter/material.dart';

import '../../../shared/presentation/pad/app_design_tokens.dart';
import '../../data/tap_page_image_cache.dart';

/// 绘本页图：磁盘缓存命中立刻显示；没有则先走网络画出第一帧，落盘放到后台。
class TapPageImage extends StatefulWidget {
  const TapPageImage({
    super.key,
    required this.url,
    this.fit = BoxFit.fill,
    this.backgroundColor,
    this.onDisplayed,
  });

  final String url;
  final BoxFit fit;
  final Color? backgroundColor;
  final VoidCallback? onDisplayed;

  @override
  State<TapPageImage> createState() => _TapPageImageState();
}

class _TapPageImageState extends State<TapPageImage> {
  File? _file;
  bool _announced = false;

  @override
  void initState() {
    super.initState();
    _bind();
  }

  @override
  void didUpdateWidget(TapPageImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _file = null;
      _announced = false;
      _bind();
    }
  }

  void _announce() {
    if (_announced) return;
    _announced = true;
    final bool needsDisk = _file == null && widget.url.isNotEmpty;
    final String url = widget.url;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (needsDisk) TapPageImageCache.warm(url);
      widget.onDisplayed?.call();
    });
  }

  void _bind() {
    final String url = widget.url;
    if (url.isEmpty) return;
    TapPageImageCache.cached(url).then((File? hit) {
      if (!mounted || widget.url != url) return;
      if (hit != null) {
        setState(() => _file = hit);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final Color backdrop = widget.backgroundColor ?? AppDesignTokens.softGray;
    if (widget.url.isEmpty) return const SizedBox.shrink();
    final File? file = _file;
    if (file != null) {
      return Image.file(
        file,
        fit: widget.fit,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
        frameBuilder: (BuildContext context, Widget child, int? frame, bool sync) {
          if (frame != null || sync) _announce();
          return child;
        },
        errorBuilder: (_, __, ___) => _network(backdrop),
      );
    }
    return _network(backdrop);
  }

  Widget _network(Color backdrop) {
    return Image.network(
      widget.url,
      fit: widget.fit,
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
      frameBuilder: (BuildContext context, Widget child, int? frame, bool sync) {
        if (frame != null || sync) _announce();
        return child;
      },
      loadingBuilder: (BuildContext context, Widget child, ImageChunkEvent? progress) {
        if (progress == null) return child;
        return ColoredBox(color: backdrop);
      },
      errorBuilder: (_, __, ___) => ColoredBox(color: backdrop),
    );
  }
}
