/// One instance per open unit. Never persist signed playback URLs.
typedef VideoSeries = ({String id, Map<String, String> lessons});

class VideoSeriesCache {
  VideoSeriesCache(this.scope);
  final String scope;
  String get storageKey => '$scope.originalSeries.v1';
  VideoSeries? _series;
  DateTime? _until;

  void invalidate() {
    _series = null;
    _until = null;
  }

  Future<String?> lookup({
    required DateTime now,
    required bool Function(String) matches,
    required String? hint,
    required Future<VideoSeries?> Function(String) detail,
    required Future<List<VideoSeries>> Function() catalog,
    required Future<void> Function(String) remember,
  }) async {
    String? locate(VideoSeries? source) {
      if (source == null) return null;
      for (final entry in source.lessons.entries) {
        if (!matches(entry.key)) continue;
        final Uri? url = Uri.tryParse(entry.value);
        if (url == null || !url.path.contains('/netdisk/play/')) continue;
        final int? exp = int.tryParse(url.queryParameters['exp'] ?? '');
        if (exp != null && exp <= now.millisecondsSinceEpoch ~/ 1000 + 60)
          continue;
        return entry.value;
      }
      return null;
    }

    if (_until?.isAfter(now) == true) {
      final String? cached = locate(_series);
      if (cached != null) return cached;
    }
    invalidate();
    if (hint != null && hint.startsWith('netdisk-series-')) {
      final VideoSeries? found = await detail(hint);
      if (found?.id == hint && locate(found) != null) _series = found;
    }
    _series ??= (await catalog()).where((s) => locate(s) != null).firstOrNull;
    final VideoSeries? selected = _series;
    if (selected == null) return null;
    _until = now.add(const Duration(minutes: 8));
    if (selected.id.startsWith('netdisk-series-')) await remember(selected.id);
    return locate(selected);
  }
}

/// Limit retries per interruption, including repeated native error events.
class VideoRetryBudget {
  int _attempts = 0;
  Duration? next() {
    if (_attempts >= 2) return null;
    return Duration(milliseconds: _attempts++ == 0 ? 500 : 1600);
  }

  void reset() => _attempts = 0;
}
