import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../library/presentation/library_catalog_provider.dart';
import '../../library/presentation/library_mock_data.dart';
import '../../sync/data/acquire_api_client.dart';
import '../domain/drama_catalog.dart';
import 'drama_highlights_course_builder.dart';

final dramaHighlightsClipsProvider =
    FutureProvider.family<List<DramaHighlightClipDto>, String>(
  (Ref ref, String seriesSlug) async {
    final AcquireApiClient api = ref.watch(acquireApiClientProvider);
    return api.fetchDramaHighlights(seriesSlug: seriesSlug);
  },
);

/// Pull OSS highlight clips into the in-memory library catalog for playback.
Future<void> refreshDramaHighlightsIntoCatalog(
  WidgetRef ref, {
  required String seriesSlug,
  required String seriesTitleZh,
  String? coverImage,
}) async {
  try {
    final List<DramaHighlightClipDto> clips =
        await ref.read(acquireApiClientProvider).fetchDramaHighlights(
              seriesSlug: seriesSlug,
            );
    if (clips.isEmpty) {
      return;
    }
    final LibraryCourseData course = buildDramaHighlightsCourse(
      seriesSlug: seriesSlug,
      seriesTitleZh: seriesTitleZh,
      clips: clips,
      coverImage: coverImage,
    );
    await ref.read(libraryCatalogProvider.notifier).upsertDramaHighlightsCourse(
          course,
        );
  } catch (_) {
    // Offline / API not deployed yet — shelf still works without highlights.
  }
}

DramaCatalogEntry? dramaCatalogEntryForSlug(String slug) {
  final String want = slug.trim().toLowerCase();
  for (final DramaCatalogEntry entry in kDramaCatalog) {
    if (entry.id == want) {
      return entry;
    }
  }
  return null;
}