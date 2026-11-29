import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../authentication/presentation/auth_session.dart';
import '../../onboarding/presentation/auth_guide_keys.dart';
import '../../import_course/data/netdisk_local_download.dart';
import '../../library/data/course_pack_mapper.dart';
import '../../library/presentation/library_catalog_provider.dart';
import '../../library/presentation/library_mock_data.dart';
import '../data/acquire_api_client.dart';
import '../data/device_sync_bootstrap.dart';
import '../data/personal_import_sync.dart';
import 'daily_feed_provider.dart';

/// [ref] may be a [Ref] or [WidgetRef] (both expose `.read`).
Future<void> syncCloudCatalogAndFeed(
  dynamic ref, {
  bool pushLocal = false,
}) async {
  try {
    final AcquireApiClient api =
        ref.read(acquireApiClientProvider) as AcquireApiClient;
    final List<AcquireCourseDto> courses = await api.courses();
    // Never merge unplayable placeholder packs (cdn.example.com demo catalog).
    final List<LibraryCourseData> mapped = courses
        .where((AcquireCourseDto c) => !isPlaceholderCloudCourse(c))
        // B站/YouTube link-* assets are restored separately (local re-download).
        // Netdisk lessons already carry a signed /api/netdisk/play URL.
        .where(
          (AcquireCourseDto c) =>
              c.id.startsWith('netdisk-series-') ||
              c.id.startsWith('public-series-') ||
              !c.id.startsWith('link-') ||
              c.tags.any(
                (String tag) =>
                    tag.endsWith('_netdisk') ||
                    tag == 'netdisk' ||
                    tag == 'series' ||
                    tag == 'public' ||
                    tag == 'licensed',
              ),
        )
        .map(mapAcquireCourseToLibrary)
        .toList(growable: false);
    await (ref.read(libraryCatalogProvider.notifier) as LibraryCatalogNotifier)
        .mergeCloudCourses(mapped);
  } catch (_) {}
  try {
    // Cross-device / re-login: B站原链接重下视频，字幕从个人资产库拉取。
    await restorePersonalImportAssets(ref);
  } catch (_) {}
  try {
    await (ref.read(learningPreferencesProvider.notifier)
            as dynamic)
        .pullRemote();
  } catch (_) {}
  try {
    await (ref.read(dailyFeedProvider.notifier) as dynamic).refresh();
  } catch (_) {}
  // Reading / wordbook / settings / progress / FSRS / modules.
  try {
    await runDeviceSyncBootstrap(ref, pushLocal: pushLocal);
  } catch (_) {}
  // Free phone storage: drop netdisk_media files unused for 10+ days.
  try {
    final NetdiskMediaPurgeResult purged = await purgeStaleNetdiskMedia();
    if (purged.deletedFiles.isNotEmpty) {
      await (ref.read(libraryCatalogProvider.notifier) as LibraryCatalogNotifier)
          .revertPurgedNetdiskLocalVideos(purged.deletedFiles);
    }
  } catch (_) {}
}

/// First post-notice sync waits so the revealed home can paint. Later
/// invalidations (login, resume) run immediately.
bool _coldStartCatalogSyncDeferred = false;

Future<void> _deferColdStartCatalogSync() async {
  if (_coldStartCatalogSyncDeferred || !sessionBetaNoticeDismissed.value) {
    return;
  }
  _coldStartCatalogSyncDeferred = true;
  await Future<void>.delayed(const Duration(milliseconds: 1600));
}

/// Cold start + every login (token change) → restore personal video/subtitle assets.
final FutureProvider<void> cloudCatalogSyncProvider =
    FutureProvider<void>((Ref ref) async {
      // Rebuild when the user signs in / switches account on a new device.
      final String token = ref.watch(
        authSessionProvider.select((AuthSessionState s) => s.accessToken),
      );
      if (token.isEmpty) {
        return;
      }
      await _deferColdStartCatalogSync();
      if (!ref.mounted) return;
      await syncCloudCatalogAndFeed(ref);
    });
