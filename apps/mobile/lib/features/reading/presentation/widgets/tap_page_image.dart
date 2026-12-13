import 'dart:io';

import 'package:flutter/material.dart';

import '../../data/tap_page_image_cache.dart';

/// 绘本页图：优先读磁盘缓存，其次下载一次落盘，最后才回退网络直连。
///
/// 首帧会短暂显示占位底色（下载中），换来的收益是同一本书第二次打开、
/// 以及往后翻页都直接读盘 —— 这是"打开很慢"最直接的解法。
class TapPageImage extends StatefulWidget {
  const TapPageImage({
    super.key,
    required this.url,
    this.fit = BoxFit.fill,
    this.backgroundColor,
  });

  final String url;
  final BoxFit fit;
  final Color? backgroundColor;

  @override
  State<TapPageImage> createState() => _TapPageImageState();
}

class _TapPageImageState extends State<TapPageImage> {
  File? _file;
  bool _resolved = false;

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
      _resolved = false;
      _bind();
    }
  }

  void _bind() {
    final String url = widget.url;
    if (url.isEmpty) {
      _resolved = true;
      return;
    }
    TapPageImageCache.cached(url).then((File? hit) {
      if (!mounted || widget.url != url) return;
      if (hit != null) {
        setState(() => _file = hit);
        return;
      }
      TapPageImageCache.fileFor(url).then((File? file) {
        if (!mounted || widget.url != url) return;
        setState(() {
          _file = file;
          _resolved = true;
        });
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final File? file = _file;
    if (file != null) {
      return Image.file(
        file,
        fit: widget.fit,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, __, ___) => _fallback(),
      );
    }
    if (!_resolved) {
      return ColoredBox(
        color: widget.backgroundColor ?? const Color(0xFFF2F2F2),
      );
    }
    return _fallback();
  }

  Widget _fallback() {
    if (widget.url.isEmpty) return const SizedBox.shrink();
    return Image.network(
      widget.url,
      fit: widget.fit,
      errorBuilder: (_, __, ___) => ColoredBox(
        color: widget.backgroundColor ?? const Color(0xFFF2F2F2),
      ),
    );
  }
}
