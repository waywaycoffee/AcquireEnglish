import 'package:flutter/material.dart';

import '../../../../shared/presentation/pad/app_design_tokens.dart';
import 'atlas_media_urls.dart';

/// Network image that walks [atlasMediaUrlCandidates] on failure.
class AtlasNetworkImage extends StatefulWidget {
  const AtlasNetworkImage({
    required this.url,
    this.fit = BoxFit.cover,
    this.error,
    super.key,
  });

  final String url;
  final BoxFit fit;
  final Widget? error;

  @override
  State<AtlasNetworkImage> createState() => _AtlasNetworkImageState();
}

class _AtlasNetworkImageState extends State<AtlasNetworkImage> {
  late List<String> _candidates;
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _candidates = atlasMediaUrlCandidates(widget.url);
  }

  @override
  void didUpdateWidget(covariant AtlasNetworkImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _candidates = atlasMediaUrlCandidates(widget.url);
      _index = 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_candidates.isEmpty || _index >= _candidates.length) {
      return widget.error ??
          Icon(
            Icons.image_not_supported_outlined,
            color: AppDesignTokens.textSecondary,
          );
    }
    return Image.network(
      _candidates[_index],
      key: ValueKey<String>(_candidates[_index]),
      fit: widget.fit,
      headers: kAtlasImageHeaders,
      filterQuality: FilterQuality.medium,
      errorBuilder: (_, __, ___) {
        if (_index + 1 < _candidates.length) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) setState(() => _index += 1);
          });
          return ColoredBox(color: AppDesignTokens.softGray);
        }
        return widget.error ??
            Icon(
              Icons.image_not_supported_outlined,
              color: AppDesignTokens.textSecondary,
            );
      },
    );
  }
}
