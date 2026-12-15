import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../data/tap_page_image_cache.dart';

/// 绘本展示和点词坐标共用同一张解码图，避免为测量宽高再下载一遍。
class TapPageImage extends StatefulWidget {
  const TapPageImage({
    super.key,
    required this.url,
    this.fit = BoxFit.fill,
    this.backgroundColor,
    this.onAspect,
  });

  final String url;
  final BoxFit fit;
  final Color? backgroundColor;
  final ValueChanged<double>? onAspect;

  @override
  State<TapPageImage> createState() => _TapPageImageState();
}

class _TapPageImageState extends State<TapPageImage> {
  ImageStream? _stream;
  ImageStreamListener? _listener;
  ImageInfo? _frame;
  Timer? _timeout;
  bool _failed = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(TapPageImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) _load();
  }

  void _detach() {
    _timeout?.cancel();
    if (_listener != null) _stream?.removeListener(_listener!);
    _stream = null;
    _listener = null;
  }

  @override
  void dispose() {
    _generation++;
    _detach();
    _frame?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final int generation = ++_generation;
    _detach();
    _frame?.dispose();
    _frame = null;
    _failed = false;
    final String url = widget.url;
    if (url.isEmpty) return;
    final File? file = await TapPageImageCache.fileFor(url);
    if (generation != _generation) return;
    _listen(file == null ? NetworkImage(url) : FileImage(file));
  }

  void _listen(ImageProvider provider) {
    _detach();
    final ImageStream stream = provider.resolve(ImageConfiguration.empty);
    _stream = stream;
    final ImageStreamListener listener = ImageStreamListener(
      (ImageInfo info, bool _) {
        if (_stream != stream) {
          info.dispose();
          return;
        }
        _timeout?.cancel();
        _frame?.dispose();
        setState(() => _frame = info);
        widget.onAspect?.call(info.image.width / info.image.height);
      },
      onError: (Object _, StackTrace? _) {
        if (_stream != stream) return;
        // Do not serve the failed completer again when the learner taps retry.
        unawaited(provider.evict());
        // 文件损坏或在预取后被淘汰时，仍允许走直连。
        if (provider is FileImage) {
          _listen(NetworkImage(widget.url));
        } else {
          _showRetry();
        }
      },
    );
    _listener = listener;
    _timeout = Timer(const Duration(seconds: 15), () {
      unawaited(provider.evict());
      _showRetry();
    });
    stream.addListener(listener);
  }

  void _showRetry() {
    _detach();
    setState(() => _failed = true);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.url.isEmpty) return const SizedBox.shrink();
    final ImageInfo? frame = _frame;
    if (frame != null) {
      return RawImage(image: frame.image, scale: frame.scale, fit: widget.fit);
    }
    return ColoredBox(
      color: widget.backgroundColor ?? const Color(0xFFF2F2F2),
      child: Center(
        child: _failed
            ? FittedBox(
                fit: BoxFit.scaleDown,
                child: TextButton.icon(
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('插图加载失败，重试'),
                  onPressed: () {
                    setState(() => _failed = false);
                    _load();
                  },
                ),
              )
            : const Icon(Icons.image_outlined, color: Color(0xFF879A9A)),
      ),
    );
  }
}
