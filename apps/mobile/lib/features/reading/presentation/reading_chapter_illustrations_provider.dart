import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../sync/data/acquire_api_client.dart';
import '../domain/reading_chapter_illustrations.dart';

final FutureProviderFamily<ReadingChapterIllustrationManifest?, String>
    readingChapterIllustrationsProvider =
    FutureProvider.family<ReadingChapterIllustrationManifest?, String>(
  (Ref ref, String docId) async {
    final String key = docId.trim();
    if (key.isEmpty) return null;
    final Map<String, dynamic>? json =
        await ref.read(acquireApiClientProvider).readingIllustrationsManifest(
              docId: key,
            );
    if (json == null || json.isEmpty) return null;
    final ReadingChapterIllustrationManifest manifest =
        ReadingChapterIllustrationManifest.fromJson(json);
    if (manifest.chapters.isEmpty) return null;
    return manifest;
  },
);