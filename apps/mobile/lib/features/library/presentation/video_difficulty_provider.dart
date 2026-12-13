import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../player/presentation/player_mock_state.dart';
import '../../player/presentation/player_subtitle_loader.dart';
import '../../reading/data/reading_gloss.dart';
import '../data/video_difficulty_store.dart';
import '../domain/video_difficulty.dart';
import 'library_catalog_provider.dart';
import 'library_mock_data.dart';

class VideoDifficultyState {
  const VideoDifficultyState({
    this.byCourseId = const <String, VideoDifficultyEstimate>{},
    this.scanning = false,
  });

  final Map<String, VideoDifficultyEstimate> byCourseId;
  final bool scanning;

  VideoDifficultyEstimate? operator [](String courseId) => byCourseId[courseId];

  VideoDifficultyState copyWith({
    Map<String, VideoDifficultyEstimate>? byCourseId,
    bool? scanning,
  }) {
    return VideoDifficultyState(
      byCourseId: byCourseId ?? this.byCourseId,
      scanning: scanning ?? this.scanning,
    );
  }
}

final NotifierProvider<VideoDifficultyNotifier, VideoDifficultyState>
videoDifficultyProvider =
    NotifierProvider<VideoDifficultyNotifier, VideoDifficultyState>(
      VideoDifficultyNotifier.new,
    );

class VideoDifficultyNotifier extends Notifier<VideoDifficultyState> {
  final VideoDifficultyStore _store = const VideoDifficultyStore();
  int _scanGeneration = 0;
  bool _bootstrapped = false;

  @override
  VideoDifficultyState build() {
    ref.listen<List<LibraryCourseData>>(libraryCatalogProvider, (
      List<LibraryCourseData>? previous,
      List<LibraryCourseData> next,
    ) {
      unawaited(_scanCourses(next));
    });
    unawaited(Future<void>.microtask(_bootstrap));
    return const VideoDifficultyState();
  }

  Future<void> _bootstrap() async {
    if (_bootstrapped) return;
    _bootstrapped = true;
    final Map<String, VideoDifficultyEstimate> cached = await _store.load();
    if (!ref.mounted) return;
    if (cached.isNotEmpty) {
      state = state.copyWith(
        byCourseId: <String, VideoDifficultyEstimate>{
          ...cached,
          ...state.byCourseId,
        },
      );
    }
    await _scanCourses(ref.read(libraryCatalogProvider));
  }

  Future<void> refresh() => _scanCourses(ref.read(libraryCatalogProvider));

  Future<void> _scanCourses(List<LibraryCourseData> courses) async {
    final int generation = ++_scanGeneration;
    final ReadingFrequencyLexicon lexicon = await ref.read(
      readingFrequencyLexiconProvider.future,
    );
    if (!ref.mounted || generation != _scanGeneration) return;

    state = state.copyWith(scanning: true);
    final Map<String, VideoDifficultyEstimate> next =
        Map<String, VideoDifficultyEstimate>.from(state.byCourseId);
    bool changed = false;

    for (final LibraryCourseData course in courses) {
      if (!ref.mounted || generation != _scanGeneration) return;
      final List<LibraryEpisodeItem> samples = _pickSubtitleEpisodes(course);
      if (samples.isEmpty) {
        continue;
      }
      final String fingerprint = difficultyFingerprint(
        samples.map(
          (LibraryEpisodeItem e) =>
              '${e.id}:${e.enSubtitleAsset ?? ''}:${e.cnSubtitleAsset ?? ''}',
        ),
      );
      final VideoDifficultyEstimate? existing = next[course.id];
      if (existing != null &&
          existing.fingerprint == fingerprint &&
          existing.tokenCount > 0) {
        continue;
      }

      final StringBuffer buffer = StringBuffer();
      int cueCount = 0;
      for (final LibraryEpisodeItem episode in samples) {
        final String? path = _englishSubtitlePath(episode);
        if (path == null || path.isEmpty) continue;
        // Browsing must not fetch remote subtitles for unplayed collections.
        if ((Uri.tryParse(path)?.hasAuthority ?? false) ||
            path.startsWith('/media/')) {
          continue;
        }
        try {
          final List<PlayerSubtitleLine> lines = await loadSubtitleLines(path);
          for (final PlayerSubtitleLine line in lines) {
            final String english = line.english.trim();
            if (english.isEmpty) continue;
            buffer.writeln(english);
            cueCount += 1;
            if (cueCount >= 450) break;
          }
        } catch (_) {
          // Skip unreadable tracks; keep scanning other episodes.
        }
        if (cueCount >= 450) break;
      }

      if (cueCount < 8) {
        continue;
      }

      final VideoDifficultyEstimate estimate = estimateVideoDifficulty(
        englishText: buffer.toString(),
        topFrequencyWords: lexicon.topWords,
        fingerprint: fingerprint,
      );
      if (!ref.mounted || generation != _scanGeneration) return;
      if (estimate.tokenCount == 0) continue;
      next.addAll(state.byCourseId);
      next[course.id] = estimate;
      changed = true;
      state = state.copyWith(
        byCourseId: Map<String, VideoDifficultyEstimate>.from(next),
      );
    }

    if (!ref.mounted || generation != _scanGeneration) return;
    if (changed) {
      await _store.save(next);
      if (!ref.mounted || generation != _scanGeneration) return;
    }
    state = state.copyWith(scanning: false);
  }

  /// Reuse subtitles already opened by the player, including cloud tracks.
  Future<void> notePlayback(String id, List<PlayerSubtitleLine> lines) async {
    if (id.isEmpty || lines.length < 8) return;
    try {
      final ReadingFrequencyLexicon lexicon = await ref.read(
        readingFrequencyLexiconProvider.future,
      );
      if (!ref.mounted || lexicon.topWords.isEmpty) return;
      final List<String> sample = lines
          .take(450)
          .map((PlayerSubtitleLine line) => line.english.trim())
          .where((String text) => text.isNotEmpty)
          .toList();
      if (sample.length < 8) return;
      final String fingerprint = 'play:${difficultyFingerprint(sample)}';
      final VideoDifficultyEstimate? old = state[id];
      if (old != null &&
          (old.fingerprint == fingerprint ||
              (!old.fingerprint.startsWith('play:') && old.tokenCount > 0))) {
        return;
      }
      final VideoDifficultyEstimate estimate = estimateVideoDifficulty(
        englishText: sample.join(' '),
        topFrequencyWords: lexicon.topWords,
        fingerprint: fingerprint,
      );
      if (estimate.tokenCount == 0) return;
      state = state.copyWith(
        byCourseId: <String, VideoDifficultyEstimate>{
          ...state.byCourseId,
          id: estimate,
        },
      );
      await _store.save(state.byCourseId);
    } catch (_) {
      // Difficulty is optional and must never interrupt playback.
    }
  }

  List<LibraryEpisodeItem> _pickSubtitleEpisodes(LibraryCourseData course) {
    return course.episodes
        .where((LibraryEpisodeItem e) => _englishSubtitlePath(e) != null)
        .take(3)
        .toList(growable: false);
  }

  String? _englishSubtitlePath(LibraryEpisodeItem episode) {
    final String? en = episode.enSubtitleAsset?.trim();
    if (en != null && en.isNotEmpty) return en;
    for (final LibrarySubtitleTrackItem track in episode.subtitleTracks) {
      final String code = track.languageCode.toLowerCase();
      if (code.startsWith('en') || code.contains('english')) {
        final String path = track.path.trim();
        if (path.isNotEmpty) return path;
      }
    }
    return null;
  }
}

/// Resolved CEFR for filter / badge: estimate first, then catalog level tag.
String? resolvedCourseCefr(
  LibraryCourseData course,
  VideoDifficultyEstimate? estimate,
) {
  if (estimate != null && estimate.tokenCount > 0) {
    return estimate.cefr;
  }
  final String? titleLevel =
      parseCefrLevel(course.title) ??
      (course.title.contains('零基础') ? 'A0' : null);
  // Legacy importers set A2 even when the source has no rating.
  if (course.level.trim().toUpperCase() == 'A2' &&
      const <String>{
        'bilibili',
        'youtube',
      }.contains(course.sourceLabel.toLowerCase())) {
    return titleLevel;
  }
  return parseCefrLevel(course.level) ?? titleLevel;
}

String displayCourseLevel(
  LibraryCourseData course,
  VideoDifficultyEstimate? estimate,
) {
  if (estimate != null && estimate.tokenCount > 0) {
    return estimate.displayLabel;
  }
  final String? level = resolvedCourseCefr(course, estimate);
  if (level == null) return '待评估';
  return parseCefrLevel(course.level) == level ? course.level.trim() : level;
}

String audienceLabel(
  LibraryCourseData course,
  VideoDifficultyEstimate? estimate,
) {
  final String? level = resolvedCourseCefr(course, estimate);
  if (level == null) {
    return '水平待评估';
  }
  final bool measured = estimate != null && estimate.tokenCount > 0;
  final String band = switch (level) {
    'A0' => '零基础',
    'A1' => '入门',
    'A2' => '基础',
    'B1' => '中级',
    'B2' => '中高级',
    'C1' => '高级',
    'C2' => '精通',
    _ => '',
  };
  final String range = measured
      ? level
      : RegExp(
              r'[A-C][0-2]\s*[-–—~至]\s*[A-C][0-2]',
            ).firstMatch(course.level.toUpperCase())?.group(0) ??
            level;
  return range == level
      ? '适合 ${measured ? "约 " : ""}$level · $band'
      : '适合 $range';
}
