import '../../library/presentation/library_mock_data.dart';

/// OSS-hosted drama highlight clips (API `/api/drama/highlights`).
class DramaHighlightClipDto {
  const DramaHighlightClipDto({
    required this.clipId,
    required this.title,
    required this.seriesSlug,
    required this.watchUrl,
    required this.subtitleEnUrl,
    this.subtitleZhUrl = '',
    this.season = 1,
    this.episode = 1,
    this.sourceEpisodeLabel = '',
    this.tags = const <String>[],
  });

  factory DramaHighlightClipDto.fromJson(Map<String, dynamic> json) {
    final List<dynamic> rawTags = json['tags'] as List<dynamic>? ?? const <dynamic>[];
    return DramaHighlightClipDto(
      clipId: (json['clip_id'] as String? ?? '').trim(),
      title: (json['title'] as String? ?? '').trim(),
      seriesSlug: (json['series_slug'] as String? ?? '').trim(),
      watchUrl: (json['watch_url'] as String? ?? '').trim(),
      subtitleEnUrl: (json['subtitle_en_url'] as String? ?? '').trim(),
      subtitleZhUrl: (json['subtitle_zh_url'] as String? ?? '').trim(),
      season: json['season'] as int? ?? 1,
      episode: json['episode'] as int? ?? 1,
      sourceEpisodeLabel: (json['source_episode_label'] as String? ?? '').trim(),
      tags: rawTags.map((dynamic t) => t.toString()).where((String s) => s.isNotEmpty).toList(),
    );
  }

  final String clipId;
  final String title;
  final String seriesSlug;
  final String watchUrl;
  final String subtitleEnUrl;
  final String subtitleZhUrl;
  final int season;
  final int episode;
  final String sourceEpisodeLabel;
  final List<String> tags;

  String get episodeId => 'dh-hl-$clipId';

  int get durationMinutes {
    // Manifest windows are ~2–2.5 minutes for the pilot.
    return 3;
  }
}

String dramaHighlightsCourseId(String seriesSlug) =>
    'drama-hl-${seriesSlug.trim().toLowerCase()}';

LibraryCourseData buildDramaHighlightsCourse({
  required String seriesSlug,
  required String seriesTitleZh,
  required List<DramaHighlightClipDto> clips,
  String? coverImage,
}) {
  final String courseId = dramaHighlightsCourseId(seriesSlug);
  final List<LibraryEpisodeItem> episodes = <LibraryEpisodeItem>[
    for (final DramaHighlightClipDto clip in clips)
      LibraryEpisodeItem(
        id: clip.episodeId,
        numberStr: clip.sourceEpisodeLabel.isNotEmpty
            ? clip.sourceEpisodeLabel
            : 'S${clip.season}E${clip.episode}',
        title: clip.title,
        durationMinutes: clip.durationMinutes,
        hasChineseSubtitles: clip.subtitleZhUrl.isNotEmpty,
        hasEnglishSubtitles: clip.subtitleEnUrl.isNotEmpty,
        completed: false,
        progressPercent: 0,
        coverImage: coverImage ?? '',
        videoAsset: clip.watchUrl,
        sourceUrl: clip.watchUrl,
        enSubtitleAsset:
            clip.subtitleEnUrl.isEmpty ? null : clip.subtitleEnUrl,
        cnSubtitleAsset:
            clip.subtitleZhUrl.isEmpty ? null : clip.subtitleZhUrl,
        subtitleTracks: <LibrarySubtitleTrackItem>[
          if (clip.subtitleEnUrl.isNotEmpty)
            LibrarySubtitleTrackItem(
              languageCode: 'en',
              languageLabel: 'English',
              path: clip.subtitleEnUrl,
            ),
          if (clip.subtitleZhUrl.isNotEmpty)
            LibrarySubtitleTrackItem(
              languageCode: 'zh',
              languageLabel: '中文',
              path: clip.subtitleZhUrl,
            ),
        ],
      ),
  ];

  return LibraryCourseData(
    id: courseId,
    title: '$seriesTitleZh · 精选片段',
    sourceLabel: '精选片段',
    category: 'drama-highlight',
    level: 'B1–B2',
    description: '云端短片段 · 英字幕跟读（无需下载整季）',
    coverImage: coverImage ?? '',
    totalEpisodes: episodes.length,
    completedEpisodes: 0,
    progressPercent: 0,
    totalWords: 0,
    lastStudiedStr: '',
    rating: 0,
    spokenLanguage: 'en',
    episodes: episodes,
  );
}