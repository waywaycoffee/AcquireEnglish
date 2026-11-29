import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../sync/data/acquire_api_client.dart';
import '../domain/reading_chapter_illustrations.dart';
import '../domain/reading_doc.dart';
import 'reading_library_provider.dart';

/// Do not annotate as FutureProviderFamily — only exported from riverpod/misc.dart.
final readingChapterIllustrationsProvider =
    FutureProvider.family<ReadingChapterIllustrationManifest?, String>(
  (Ref ref, String docId) async {
    final String key = docId.trim();
    if (key.isEmpty) return null;
    final ReadingDoc? doc = ref.read(readingLibraryProvider).docById(key);
    final Map<String, dynamic>? json =
        await ref.read(acquireApiClientProvider).readingIllustrationsManifest(
              docId: key,
              title: doc?.title ?? '',
              titleZh: doc?.titleZh ?? '',
              sourcePath: doc?.netdiskPath ?? '',
              sourceLabel: doc?.sourceLabel ?? '',
            );
    if (json == null || json.isEmpty) return null;
    final ReadingChapterIllustrationManifest manifest =
        ReadingChapterIllustrationManifest.fromJson(json);
    if (manifest.chapters.isEmpty) return null;
    return manifest;
  },
);