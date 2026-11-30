import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../router/app_router.dart';
import '../../import_course/data/bilibili_episode_prepare.dart';
import '../../library/presentation/library_catalog_provider.dart';
import '../../library/presentation/library_mock_data.dart';
import '../../player/presentation/player_mock_state.dart';
import '../../player/presentation/subtitle_file_persist.dart';
import '../../reading/domain/reading_chapter_anchors.dart';
import '../../reading/presentation/reading_library_provider.dart';
import '../../reading/presentation/reading_text_spans.dart';
import '../domain/daily_review.dart';
import 'review_clip_player_sheet.dart';

class ReviewReadingSnippet {
  const ReviewReadingSnippet({
    required this.excerpt,
    required this.locationLabel,
    required this.charOffset,
    required this.docId,
  });

  final String excerpt;
  final String locationLabel;
  final int charOffset;
  final String docId;
}

bool reviewSourceIsReading(ReviewSource source) {
  final String? episodeId = source.episodeId?.trim();
  return episodeId != null && episodeId.startsWith('reading:');
}

String? reviewSourceReadingDocId(ReviewSource source) {
  final String? episodeId = source.episodeId?.trim();
  if (episodeId == null || !episodeId.startsWith('reading:')) return null;
  final String docId = episodeId.substring('reading:'.length).trim();
  return docId.isEmpty ? null : docId;
}

ReviewReadingSnippet? resolveReviewReadingSnippet(
  WidgetRef ref,
  ReviewSource source,
) {
  final String? docId = reviewSourceReadingDocId(source);
  if (docId == null) return null;
  final doc = ref.read(readingLibraryProvider).docById(docId);
  if (doc == null) return null;

  final String needle = source.english.trim();
  final String plain = doc.plainText;
  if (plain.isEmpty) {
    return ReviewReadingSnippet(
      excerpt: '',
      locationLabel: source.sourceLabel.trim().isEmpty
          ? doc.displayTitle
          : source.sourceLabel.trim(),
      charOffset: 0,
      docId: docId,
    );
  }

  int idx = -1;
  if (needle.isNotEmpty) {
    idx = plain.indexOf(needle);
    if (idx < 0) {
      idx = plain.toLowerCase().indexOf(needle.toLowerCase());
    }
  }
  if (idx < 0) {
    final RegExp word = RegExp(
      r"(?<![A-Za-z0-9'])" + RegExp.escape(source.question.trim()) + r"(?![A-Za-z0-9'])",
      caseSensitive: false,
    );
    final Match? match = word.firstMatch(plain);
    if (match != null) {
      idx = match.start;
    }
  }

  String excerpt = '';
  int offset = 0;
  if (idx >= 0) {
    offset = idx;
    final ({int start, int end, String text}) bounds = sentenceBounds(
      plain,
      idx,
      idx + (needle.isNotEmpty ? needle.length : 1),
    );
    const int pad = 120;
    final int start = (bounds.start - pad).clamp(0, plain.length);
    final int end = (bounds.end + pad).clamp(0, plain.length);
    excerpt = plain.substring(start, end).replaceAll(RegExp(r'\s+'), ' ').trim();
    if (start > 0) excerpt = '…$excerpt';
    if (end < plain.length) excerpt = '$excerpt…';
  }

  final String baseLabel = source.sourceLabel.trim().isEmpty
      ? doc.displayTitle
      : source.sourceLabel.trim();
  final List<String> locationParts = <String>[baseLabel];
  if (idx >= 0) {
    final int pct =
        ((idx / plain.length) * 100).round().clamp(0, 100);
    locationParts.add('约 $pct%');
    final List<ReadingChapterAnchor> anchors =
        readingChapterAnchors(plain);
    String? chapter;
    for (final ReadingChapterAnchor anchor in anchors) {
      if (anchor.charOffset <= idx) {
        chapter = anchor.title;
      } else {
        break;
      }
    }
    if (chapter != null && chapter.trim().isNotEmpty) {
      locationParts.insert(1, chapter.trim());
    }
  }

  return ReviewReadingSnippet(
    excerpt: excerpt,
    locationLabel: locationParts.join(' · '),
    charOffset: offset,
    docId: docId,
  );
}

({LibraryCourseData course, LibraryEpisodeItem episode})? resolveReviewEpisode(
  WidgetRef ref,
  ReviewSource source,
) {
  final String? episodeId = source.episodeId?.trim();
  if (episodeId == null || episodeId.isEmpty) return null;
  if (episodeId.startsWith('reading:')) return null;
  for (final LibraryCourseData course in ref.read(libraryCatalogProvider)) {
    for (final LibraryEpisodeItem episode in course.episodes) {
      if (episode.id == episodeId) {
        return (course: course, episode: episode);
      }
    }
  }
  return null;
}

int? reviewSourceStartMs(ReviewSource source) {
  if (source.startMs != null) return source.startMs;
  return PlayerMockState.parseTimestampToMsPublic(source.time);
}

int reviewSourceClipDurationMs(ReviewSource source) {
  final int? start = reviewSourceStartMs(source);
  final int? end = source.endMs;
  if (start != null && end != null && end > start) {
    return (end - start).clamp(1200, 3500);
  }
  return 2000;
}

Future<void> playReviewSourceShortClip(
  BuildContext context,
  WidgetRef ref,
  ReviewSource source,
) async {
  final hit = resolveReviewEpisode(ref, source);
  final String? video = hit?.episode.videoAsset;
  final int? start = reviewSourceStartMs(source);
  if (hit == null ||
      video == null ||
      !isUsableLocalVideoPath(video) ||
      start == null) {
    openReviewSourceDestination(context, ref, source);
    return;
  }
  await showReviewClipPlayerSheet(
    context,
    title: source.sourceLabel,
    videoPath: video,
    startMs: start,
    durationMs: reviewSourceClipDurationMs(source),
  );
}

void openReviewSourceDestination(
  BuildContext context,
  WidgetRef ref,
  ReviewSource source, {
  ReviewReadingSnippet? reading,
  bool shadowing = false,
}) {
  final String? episodeId = source.episodeId?.trim();
  if (episodeId == null || episodeId.isEmpty) return;

  if (episodeId.startsWith('reading:')) {
    final String docId =
        episodeId.substring('reading:'.length).trim();
    if (docId.isEmpty) return;
    final int offset = reading?.charOffset ??
        resolveReviewReadingSnippet(ref, source)?.charOffset ??
        0;
    context.push(
      '/reading/${Uri.encodeComponent(docId)}?full=1&offset=${offset <= 0 ? 1 : offset}',
    );
    return;
  }

  final int? milliseconds = source.startMs;
  final String? time = milliseconds == null || milliseconds < 0
      ? source.time
      : formatSrtTimestamp(milliseconds);
  context.pushNamed(
    SGRoute.player.name,
    pathParameters: <String, String>{'episodeId': episodeId},
    queryParameters: <String, String>{
      if (time != null && time.isNotEmpty) 'startTime': time,
      'autoplay': '1',
      'loop': 'sentence',
      if (shadowing) 'activity': 'shadowing',
    },
  );
}

Future<void> activateReviewSourceEncounter(
  BuildContext context,
  WidgetRef ref,
  ReviewSource source, {
  VoidCallback? onSearchClip,
}) async {
  if (reviewSourceIsReading(source)) {
    final ReviewReadingSnippet? snippet =
        resolveReviewReadingSnippet(ref, source);
    openReviewSourceDestination(context, ref, source, reading: snippet);
    return;
  }
  final hit = resolveReviewEpisode(ref, source);
  final String? video = hit?.episode.videoAsset;
  final int? start = reviewSourceStartMs(source);
  if (hit != null &&
      video != null &&
      isUsableLocalVideoPath(video) &&
      start != null &&
      video.isNotEmpty) {
    await playReviewSourceShortClip(context, ref, source);
    return;
  }
  if (hit != null || (source.episodeId?.trim().isNotEmpty ?? false)) {
    openReviewSourceDestination(context, ref, source);
    return;
  }
  onSearchClip?.call();
}

bool reviewSourceHasLocalVideo(WidgetRef ref, ReviewSource source) {
  final hit = resolveReviewEpisode(ref, source);
  if (hit == null) return false;
  final String? video = hit.episode.videoAsset;
  return video != null &&
      isUsableLocalVideoPath(video) &&
      reviewSourceStartMs(source) != null;
}