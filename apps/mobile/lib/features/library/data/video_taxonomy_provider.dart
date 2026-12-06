import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../sync/data/acquire_api_client.dart';

/// Canonical video taxonomy from API (fallback: bundled asset).
class VideoTaxonomyData {
  const VideoTaxonomyData({
    required this.raw,
    required this.fromNetwork,
  });

  final Map<String, dynamic> raw;
  final bool fromNetwork;

  String get version => '${raw['version'] ?? ''}';

  List<Map<String, dynamic>> get channels => _mapList(raw['channels']);

  List<Map<String, dynamic>> get series => _mapList(raw['series']);

  List<Map<String, dynamic>> get topicTags => _mapList(raw['topic_tags']);

  static List<Map<String, dynamic>> _mapList(Object? list) {
    if (list is! List<dynamic>) return const <Map<String, dynamic>>[];
    return <Map<String, dynamic>>[
      for (final dynamic item in list)
        if (item is Map) Map<String, dynamic>.from(item),
    ];
  }

  String? channelLabel(String id) {
    for (final Map<String, dynamic> c in channels) {
      if ('${c['id']}' == id) {
        final String zh = '${c['label_zh'] ?? ''}'.trim();
        if (zh.isNotEmpty) return zh;
      }
    }
    return null;
  }

  String? seriesLabel(String id) {
    for (final Map<String, dynamic> s in series) {
      if ('${s['id']}' == id) {
        final String label = '${s['label'] ?? s['label_zh'] ?? ''}'.trim();
        if (label.isNotEmpty) return label;
      }
    }
    return null;
  }

  /// Follow rails: series that are not course packages.
  List<String> followSeriesIds() {
    return <String>[
      for (final Map<String, dynamic> s in series)
        if (s['also_package'] != true) '${s['id']}',
    ];
  }
}

Future<VideoTaxonomyData> loadBundledVideoTaxonomy() async {
  final String text = await rootBundle.loadString(
    'assets/data/video_taxonomy.json',
  );
  final dynamic decoded = jsonDecode(text);
  return VideoTaxonomyData(
    raw: decoded is Map<String, dynamic>
        ? decoded
        : Map<String, dynamic>.from(decoded as Map),
    fromNetwork: false,
  );
}

final FutureProvider<VideoTaxonomyData> videoTaxonomyProvider =
    FutureProvider<VideoTaxonomyData>((Ref ref) async {
  final VideoTaxonomyData bundled = await loadBundledVideoTaxonomy();
  try {
    final AcquireApiClient api = ref.watch(acquireApiClientProvider);
    final Map<String, dynamic> data = await api.fetchVideoTaxonomy();
    if (data.isNotEmpty) {
      return VideoTaxonomyData(raw: data, fromNetwork: true);
    }
  } catch (_) {
    // Offline / older API: keep bundled JSON.
  }
  return bundled;
});
