import 'dart:convert';

import 'package:flutter/services.dart';

import '../domain/video_kp_sidecar.dart';

/// Loads bundled (and later OSS) video KP sidecars.
class VideoKpSidecarLoader {
  VideoKpSidecarLoader({AssetBundle? bundle})
      : _bundle = bundle ?? rootBundle;

  final AssetBundle _bundle;
  final Map<String, VideoKpSidecar?> _cache = <String, VideoKpSidecar?>{};

  static const Map<String, String> _bundledAssetByClipId = <String, String>{
    'dh-s01e01-pilot-intro': 'assets/data/kp/dh-s01e01-pilot-intro.json',
  };

  Future<VideoKpSidecar?> loadForEpisodeId(String episodeId) {
    return loadForClipId(VideoKpSidecar.clipIdFromEpisodeId(episodeId));
  }

  Future<VideoKpSidecar?> loadForClipId(String clipId) async {
    final String id = clipId.trim();
    if (id.isEmpty) return null;
    if (_cache.containsKey(id)) return _cache[id];
    final String? asset = _bundledAssetByClipId[id];
    if (asset == null) {
      _cache[id] = null;
      return null;
    }
    try {
      final String raw = await _bundle.loadString(asset);
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) {
        _cache[id] = null;
        return null;
      }
      final VideoKpSidecar sidecar = VideoKpSidecar.fromJson(
        Map<String, dynamic>.from(decoded),
      );
      final VideoKpSidecar normalized = sidecar.materialId.isEmpty
          ? VideoKpSidecar(
              materialId: id,
              materialType: sidecar.materialType,
              teachPoint: sidecar.teachPoint,
              clipStartMs: sidecar.clipStartMs,
              timeBasis: sidecar.timeBasis,
              qualityStatus: sidecar.qualityStatus,
              atoms: sidecar.atoms,
            )
          : sidecar;
      _cache[id] = normalized;
      return normalized;
    } catch (_) {
      _cache[id] = null;
      return null;
    }
  }

  void debugClearCache() => _cache.clear();
}

final VideoKpSidecarLoader videoKpSidecarLoader = VideoKpSidecarLoader();
