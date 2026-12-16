import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';

import '../../../constants/endpoints.dart';

import '../../library/presentation/library_mock_data.dart';
import '../../player/data/softsub_miss_cache.dart';
import '../../player/data/softsub_paths.dart';
import '../domain/bilibili_import.dart';
import 'bilibili_import_service.dart';
import 'bilibili_multipage.dart';
import 'subtitle_source_policy.dart';

/// One-shot resync marker after the wrong-official-CC duration fix (v5).
///
/// Returns true when this episode still needs a cold purge of local CC/ASR
/// that may have been produced against the wrong page's media.
Future<bool> consumeBilibiliSubtitleResyncNeeded({
  required String episodeId,
  String? sourceKey,
  Future<Directory> Function() appSupportDirectory =
      getApplicationSupportDirectory,
}) async {
  final String id = episodeId.trim();
  if (id.isEmpty) {
    return false;
  }
  final Directory root = await appSupportDirectory();
  final String safeId = id.replaceAll(RegExp(r'[\\/:*?"<>|]+'), '_');
  final String safeKey = (sourceKey ?? 'none')
      .trim()
      .replaceAll(RegExp(r'[\\/:*?"<>|]+'), '_');
  final File marker = File(
    '${root.path}${Platform.pathSeparator}bilibili_resync_v8'
    '${Platform.pathSeparator}$safeId'
    '${Platform.pathSeparator}$safeKey.done',
  );
  if (marker.existsSync()) {
    return false;
  }
  return true;
}

Future<void> markBilibiliSubtitleResyncDone({
  required String episodeId,
  String? sourceKey,
  Future<Directory> Function() appSupportDirectory =
      getApplicationSupportDirectory,
}) async {
  final String id = episodeId.trim();
  if (id.isEmpty) {
    return;
  }
  final Directory root = await appSupportDirectory();
  final String safeId = id.replaceAll(RegExp(r'[\\/:*?"<>|]+'), '_');
  final String safeKey = (sourceKey ?? 'none')
      .trim()
      .replaceAll(RegExp(r'[\\/:*?"<>|]+'), '_');
  final File marker = File(
    '${root.path}${Platform.pathSeparator}bilibili_resync_v8'
    '${Platform.pathSeparator}$safeId'
    '${Platform.pathSeparator}$safeKey.done',
  );
  await marker.parent.create(recursive: true);
  await marker.writeAsString(
    DateTime.now().toUtc().toIso8601String(),
    flush: true,
  );
}

class BilibiliEpisodePrepareResult {
  const BilibiliEpisodePrepareResult({
    this.localVideoPath,
    this.enSubtitlePath,
    this.zhSubtitlePath,
    this.note,
  });

  final String? localVideoPath;
  final String? enSubtitlePath;
  final String? zhSubtitlePath;
  final String? note;

  bool get hasAnySubtitle =>
      (enSubtitlePath != null && enSubtitlePath!.isNotEmpty) ||
      (zhSubtitlePath != null && zhSubtitlePath!.isNotEmpty);
}

bool isUsableLocalVideoPath(String? path) {
  final String value = path?.trim() ?? '';
  if (value.isEmpty ||
      value.startsWith('http://') ||
      value.startsWith('https://')) {
    return false;
  }
  final File file = File(value);
  return file.existsSync() && file.lengthSync() > 64 * 1024;
}

/// Folder names to try for one BV. Page 1 is stored as `BV…-p01`.
List<String> officialBilibiliSubtitleKeys(String idKey) =>
    BilibiliImport.officialSubtitleFolderKeys(idKey);

/// Official CC saved by the Bilibili downloader: `Documents/bilibili/<BV>/zh.srt`.
///
/// The directory may be `BV…` or `BV…-p01`, and its letter case follows the
/// original id, so match the folder list instead of one exact path.
Future<String?> existingOfficialBilibiliSubtitle({
  required String? idKey,
  required String fileName,
}) async {
  final List<String> keys = officialBilibiliSubtitleKeys(idKey ?? '');
  if (keys.isEmpty) {
    return null;
  }
  final Directory docs = await getApplicationDocumentsDirectory();
  final String? cached = await _findLocalOfficialSubtitle(
    docs: docs,
    keys: keys,
    fileName: fileName,
  );
  if (cached != null) {
    return cached;
  }
  return _downloadOfficialSubtitleFromServer(
    docs: docs,
    bvKey: keys.first,
    fileName: fileName,
  );
}

/// Local lookup only (no network) for one BV folder list + file name.
Future<String?> _findLocalOfficialSubtitle({
  required Directory docs,
  required List<String> keys,
  required String fileName,
}) async {
  final Directory root = Directory('${docs.path}/bilibili');
  if (!root.existsSync()) {
    return null;
  }
  await for (final FileSystemEntity entity in root.list()) {
    if (entity is! Directory) {
      continue;
    }
    final String name = entity.uri.pathSegments
        .lastWhere((String segment) => segment.isNotEmpty, orElse: () => '')
        .toUpperCase();
    if (!keys.contains(name)) {
      continue;
    }
    final File file = File('${entity.path}${Platform.pathSeparator}$fileName');
    if (isUsableSubtitlePath(file.path)) {
      return file.path;
    }
  }
  return null;
}

/// BV ids whose server-side softsub fetch already failed this session.
final Set<String> _serverSoftsubMisses = <String>{};

/// How long a missing OSS official subtitle stays remembered on disk.
///
/// Without this, every app launch re-probed the same absent `BV/en.srt` and
/// `BV/zh.srt` keys, producing tens of thousands of /oss-redirect 404s a day.
const Duration kOfficialSubtitleMissTtl = Duration(hours: 24);

File _officialSubtitleMissMarker(Directory docs, String missKey) {
  final String safe = missKey.replaceAll(RegExp('[^A-Za-z0-9_.-]'), '_');
  return File(
    '${docs.path}${Platform.pathSeparator}bilibili'
    '${Platform.pathSeparator}.subtitle_misses'
    '${Platform.pathSeparator}$safe.miss',
  );
}

/// True while a recorded miss for [missKey] is younger than the TTL.
bool _isFreshOfficialSubtitleMiss(Directory docs, String missKey) {
  try {
    final File marker = _officialSubtitleMissMarker(docs, missKey);
    if (!marker.existsSync()) {
      return false;
    }
    final Duration age = DateTime.now().difference(marker.lastModifiedSync());
    return age.isNegative || age < kOfficialSubtitleMissTtl;
  } catch (_) {
    return false;
  }
}

void _rememberOfficialSubtitleMiss(Directory docs, String missKey) {
  _serverSoftsubMisses.add(missKey);
  try {
    final File marker = _officialSubtitleMissMarker(docs, missKey);
    marker.parent.createSync(recursive: true);
    marker.writeAsStringSync(DateTime.now().toIso8601String());
  } catch (_) {
    // Best effort only; an unwritable cache must not block subtitle lookup.
  }
}

/// Fallback: pull the OSS copy (`subtitles/bilibili/<BV>/<en|zh>.srt`).
///
/// The catalog has carried both tracks for every cleared B站 row, but the
/// player only looked at `Documents/bilibili/<BV>/`, which is populated by the
/// manual official-CC download. Result: almost every clip claimed "当前视频没有
/// 可跟读字幕". Fetch once, cache on disk, then the normal local lookup hits.
final Map<String, Future<String?>> _officialSubtitleInflight =
    <String, Future<String?>>{};

Future<String?> _downloadOfficialSubtitleFromServer({
  required Directory docs,
  required String bvKey,
  required String fileName,
}) {
  final String bv = bvKey.split('-').first.trim();
  final String missKey = '$bv/$fileName';
  if (bv.isEmpty ||
      _serverSoftsubMisses.contains(missKey) ||
      _isFreshOfficialSubtitleMiss(docs, missKey)) {
    return Future<String?>.value();
  }
  // Several screens ask for the same subtitle at once on first open; share
  // one request instead of firing a duplicate pair that both 404.
  final String inflightKey = '${docs.path}|$missKey';
  final Future<String?>? running = _officialSubtitleInflight[inflightKey];
  if (running != null) {
    return running;
  }
  final Future<String?> job = _downloadOfficialSubtitleFromServerOnce(
    docs: docs,
    bv: bv,
    missKey: missKey,
    fileName: fileName,
  ).whenComplete(() => _officialSubtitleInflight.remove(inflightKey));
  _officialSubtitleInflight[inflightKey] = job;
  return job;
}

Future<String?> _downloadOfficialSubtitleFromServerOnce({
  required Directory docs,
  required String bv,
  required String missKey,
  required String fileName,
}) async {
  final String rel = 'subtitles/bilibili/$bv/$fileName';
  // 跨会话的缺失记忆：OSS 上多数 BV 本来就没有这两条字幕，
  // 不加这一层就会每次打开视频都重新探测一遍（实测一天近万次 404）。
  if (await SoftsubMissCache.isFresh(rel)) {
    _serverSoftsubMisses.add(missKey);
    return null;
  }
  final String base =
      Endpoints.normalizeBaseUrl(Endpoints.baseUrl).replaceAll(RegExp(r'/$'), '');
  final String url =
      '$base/api/content/media/oss-redirect?rel=${Uri.encodeComponent(rel)}';
  try {
    final Response<List<int>> res = await Dio().get<List<int>>(
      url,
      options: Options(
        responseType: ResponseType.bytes,
        followRedirects: true,
        receiveTimeout: const Duration(seconds: 25),
        sendTimeout: const Duration(seconds: 10),
      ),
    );
    final List<int>? bytes = res.data;
    if (bytes == null || bytes.length < 64) {
      _rememberOfficialSubtitleMiss(docs, missKey);
      await SoftsubMissCache.remember(rel);
      return null;
    }
    final String text = utf8.decode(bytes, allowMalformed: true);
    if (!text.contains('-->')) {
      _rememberOfficialSubtitleMiss(docs, missKey);
      await SoftsubMissCache.remember(rel);
      return null;
    }
    final Directory dir = Directory('${docs.path}/bilibili/$bv');
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    final File file = File('${dir.path}${Platform.pathSeparator}$fileName');
    await file.writeAsBytes(bytes, flush: true);
    return isUsableSubtitlePath(file.path) ? file.path : null;
  } on DioException catch (error) {
    if (error.response?.statusCode == 404) {
      // Confirmed absent on OSS: remember for a few days instead of re-probing.
      _rememberOfficialSubtitleMiss(docs, missKey);
      await SoftsubMissCache.remember(rel);
    } else {
      // Transient (offline/timeout/5xx): only skip within this session.
      _serverSoftsubMisses.add(missKey);
    }
    return null;
  } catch (_) {
    _serverSoftsubMisses.add(missKey);
    return null;
  }
}

bool isRemoteSubtitlePath(String? path) {
  final SoftsubPathKind kind = classifySoftsubPath(path);
  return kind == SoftsubPathKind.importsApi ||
      kind == SoftsubPathKind.mediaRelative ||
      kind == SoftsubPathKind.httpUrl;
}

/// Local file **or** cloud `/media` / `/api/imports` / http(s) softsub URL.
///
/// Delegates to [softsubPathLooksPresent] so netdisk + B站 + ECS media share
/// one definition (avoids false ASR when only the path shape is remote).
bool isUsableSubtitlePath(String? path) => softsubPathLooksPresent(path);

/// Softsub path allowed for this episode's watch URL / BV-page.
///
/// Rejects:
/// - unusable paths
/// - `episode_subtitles/*` (ASR cache — load only via fingerprinted locate)
/// - `bilibili/<other BV or page>/` softsubs (合集/分P 串台)
String? acceptEpisodeSubtitlePath({
  required String? path,
  String? sourceUrl,
  LibraryCourseData? course,
  LibraryEpisodeItem? episode,
  String? videoAsset,
  String? sourceKey,
}) {
  if (!isUsableSubtitlePath(path)) {
    return null;
  }
  final String p = path!.trim();
  final bool scopedAsr =
      p.contains(
        '${Platform.pathSeparator}episode_subtitles${Platform.pathSeparator}',
      ) ||
      p.contains('/episode_subtitles/') ||
      p.contains(r'\episode_subtitles\');
  if (scopedAsr) {
    // ASR cache is per episodeId folder — only accept when the path embeds
    // this episode's id (never treat as cross-episode "official" softsub).
    final String epId = (episode?.id ?? '').trim();
    if (epId.isEmpty) {
      return null;
    }
    final String safeId = epId.replaceAll(RegExp(r'[^\w\-.]'), '_');
    if (p.contains(epId) || (safeId.isNotEmpty && p.contains(safeId))) {
      return p;
    }
    return null;
  }
  // Remote `/media` / http tracks are server-scoped; keep them.
  if (isRemoteSubtitlePath(p)) {
    return p;
  }
  final String? source =
      (sourceUrl ?? '').trim().isNotEmpty
      ? sourceUrl!.trim()
      : bilibiliSourceForEpisode(
          course: course,
          episode: episode,
          videoAsset: videoAsset,
        );
  final String? expected =
      (sourceKey ?? '').trim().isNotEmpty
      ? sourceKey!.trim()
      : bilibiliEpisodeCacheKey(
          course: course,
          episode: episode,
          sourceUrl: source,
          videoAsset: videoAsset,
        );
  final bool underBilibili =
      p.contains('${Platform.pathSeparator}bilibili${Platform.pathSeparator}') ||
      p.contains('/bilibili/') ||
      p.contains(r'\bilibili\');
  if (underBilibili) {
    if ((source ?? '').isNotEmpty &&
        !bilibiliSubtitleBelongsToSource(subtitlePath: p, source: source)) {
      return null;
    }
    if ((expected ?? '').isNotEmpty &&
        !bilibiliMediaKeysAligned(bilibiliIdKeyFromPath(p), expected)) {
      return null;
    }
  }
  return p;
}

/// On-disk subtitle only (ASR / offline tools must not treat URLs as files).
bool isUsableLocalSubtitlePath(String? path) {
  final String value = path?.trim() ?? '';
  if (value.isEmpty || isRemoteSubtitlePath(value)) {
    return false;
  }
  final File file = File(value);
  return file.existsSync() && file.lengthSync() > 16;
}

/// Pull official subs + ensure a local MP4 before playback.
///
/// English learning needs an EN track when possible. Having only a local ZH
/// file must **not** skip the network fetch, or the player shows Chinese-only
/// cues forever. Video download is skipped when [currentVideoAsset] is already
/// a usable local MP4; otherwise [ensureLocalCacheForAsr] reuses the import
/// cache when present.
Future<BilibiliEpisodePrepareResult> prepareBilibiliEpisode({
  required BilibiliImportService service,
  required String source,
  String? currentVideoAsset,
  String? existingEnSubtitlePath,
  String? existingZhSubtitlePath,
  CancelToken? cancelToken,
  void Function(String message)? onProgress,
  Future<void> Function({
    required String? enSubtitlePath,
    required String? zhSubtitlePath,
    String? note,
  })?
  onSubtitlesReady,
}) async {
  String? enPath =
      isUsableSubtitlePath(existingEnSubtitlePath)
          ? existingEnSubtitlePath!.trim()
          : null;
  String? zhPath =
      isUsableSubtitlePath(existingZhSubtitlePath)
          ? existingZhSubtitlePath!.trim()
          : null;
  // Reject CC files that belong to another BV (合集串台).
  if (enPath != null &&
      !bilibiliSubtitleBelongsToSource(subtitlePath: enPath, source: source)) {
    // ignore: avoid_print
    print('bilibili.prepare drop foreign en=$enPath source=$source');
    enPath = null;
  }
  if (zhPath != null &&
      !bilibiliSubtitleBelongsToSource(subtitlePath: zhPath, source: source)) {
    // ignore: avoid_print
    print('bilibili.prepare drop foreign zh=$zhPath source=$source');
    zhPath = null;
  }
  String? note;
  final int sourcePage = BilibiliImport.extractPage(source) ?? 1;
  final String? expectedKey = bilibiliEpisodeCacheKey(sourceUrl: source);
  final bool pathLooksForeign =
      (enPath != null &&
          !bilibiliMediaKeysAligned(
            bilibiliIdKeyFromPath(enPath),
            expectedKey,
          )) ||
      (zhPath != null &&
          !bilibiliMediaKeysAligned(
            bilibiliIdKeyFromPath(zhPath),
            expectedKey,
          ));
  // P2+ / mismatched folder keys may still hold unrelated cues under a
  // plausible path — wipe and re-pull. Duration mismatches are caught later
  // in the player once media length is known.
  final bool forceOfficialRefresh =
      sourcePage > 1 ||
      bilibiliIdKeyIsSecondaryPage(expectedKey) ||
      pathLooksForeign;
  if (forceOfficialRefresh) {
    // Ignore misaligned *local* paths for this prepare, but keep cloud
    // `/media` / http(s) tracks (official series like oral_core_9000).
    if (!isRemoteSubtitlePath(enPath)) {
      enPath = null;
    }
    if (!isRemoteSubtitlePath(zhPath)) {
      zhPath = null;
    }
  }
  final bool hasLocalEnglish = enPath != null && enPath.isNotEmpty;
  final bool hasLocalChinese = zhPath != null && zhPath.isNotEmpty;
  final bool hasCloudPair =
      isRemoteSubtitlePath(enPath) && isRemoteSubtitlePath(zhPath);

  // Skip network when both EN+ZH softsubs are already usable (local or cloud).
  // EN-only must still fetch so we pick up official ZH instead of EN→ZH compute.
  if (hasCloudPair) {
    onProgress?.call('有中文字幕，有英文字幕');
  } else if (hasLocalEnglish && hasLocalChinese && !forceOfficialRefresh) {
    onProgress?.call('有中文字幕，有英文字幕');
  } else {
    onProgress?.call(
      hasLocalEnglish && !hasLocalChinese
          ? '本地已有英文字幕，正在补拉官方中文…'
          : hasLocalChinese
          ? '本地仅有中文字幕，正在补拉英文字幕…'
          : '正在拉取 B 站官方字幕…',
    );
    try {
      final Map<String, String?> tracks = await service
          .fetchOfficialSubtitleTracks(source);
      final String? fetchedEn = tracks['en'];
      final String? fetchedZh = tracks['zh'];
      note = tracks['note'];
      if (fetchedEn != null && fetchedEn.isNotEmpty) {
        enPath = fetchedEn;
      }
      final SubtitleSourceDecision sourcePolicy =
          SubtitleSourcePolicy.decideEpisode(
            sourceUrl: source,
            pagePart: source,
          );
      if (fetchedZh != null &&
          fetchedZh.isNotEmpty &&
          !sourcePolicy.ignoreOfficialChinese) {
        // Fresh official track wins over a possibly串台 local ZH.
        zhPath = fetchedZh;
      }
      // Never auto-delete local softsubs. Empty fetch keeps existing files;
      // user can regenerate manually if they are wrong.
      if ((enPath == null || enPath.isEmpty) &&
          (zhPath == null || zhPath.isEmpty) &&
          (note == null || note.isEmpty)) {
        note = service.hasLoginCookie
            ? '该视频暂无可用中/英官方字幕'
            : '官方字幕需要先登录 B 站账号';
      } else if ((enPath == null || enPath.isEmpty) &&
          zhPath != null &&
          zhPath.isNotEmpty) {
        note = '已保存中文官方/AI 字幕；该集暂无英文字幕，可用「AI 补全」生成英文';
      }
      // ignore: avoid_print
      print(
        'bilibili.prepare subs cookie=${service.hasLoginCookie} '
        'en=${enPath != null} zh=${zhPath != null} note=$note',
      );
    } catch (e) {
      note = '官方字幕拉取失败：$e';
      // ignore: avoid_print
      print('bilibili.prepare subtitle error: $e');
    }

    if (onSubtitlesReady != null &&
        (((enPath ?? '').isNotEmpty) || ((zhPath ?? '').isNotEmpty))) {
      try {
        await onSubtitlesReady(
          enSubtitlePath: enPath,
          zhSubtitlePath: zhPath,
          note: note,
        );
      } catch (e) {
        // ignore: avoid_print
        print('bilibili.prepare persist subs error: $e');
      }
    }
  }

  if (isUsableLocalVideoPath(currentVideoAsset)) {
    onProgress?.call('使用本地视频');
    return BilibiliEpisodePrepareResult(
      localVideoPath: currentVideoAsset!.trim(),
      enSubtitlePath: enPath,
      zhSubtitlePath: zhPath,
      note: note,
    );
  }

  // Catalog may still hold a watch URL after import while the MP4 already
  // sits in bilibili_media/ — reuse it before any CDN download.
  onProgress?.call('正在检查本地视频缓存…');
  try {
    final String? cached = await service.findExistingLocalCache(source);
    if (isUsableLocalVideoPath(cached)) {
      onProgress?.call('使用已缓存视频');
      return BilibiliEpisodePrepareResult(
        localVideoPath: cached!.trim(),
        enSubtitlePath: enPath,
        zhSubtitlePath: zhPath,
        note: note,
      );
    }
    // Stale catalog path (moved/cleared) — probe with the page-aware source,
    // never a bare BV stripped from a multipage filename.
    final String? staleProbe =
        bilibiliEpisodeCacheKey(sourceUrl: source) ??
        bilibiliIdKeyFromPath(currentVideoAsset);
    if (staleProbe != null && staleProbe.isNotEmpty) {
      final String? byName = await service.findExistingLocalCache(
        source.contains('bilibili.com') ? source : staleProbe,
      );
      if (isUsableLocalVideoPath(byName)) {
        onProgress?.call('使用已缓存视频');
        return BilibiliEpisodePrepareResult(
          localVideoPath: byName!.trim(),
          enSubtitlePath: enPath,
          zhSubtitlePath: zhPath,
          note: note,
        );
      }
    }
    final String localPath = await service.ensureLocalCacheForAsr(
      source,
      cancelToken: cancelToken,
      onProgress: (double? progress, String message) {
        onProgress?.call(message);
      },
    );
    // ignore: avoid_print
    print('bilibili.prepare local video=$localPath');
    if (!isUsableLocalVideoPath(localPath)) {
      throw StateError('本地下载结果无效');
    }
    return BilibiliEpisodePrepareResult(
      localVideoPath: localPath,
      enSubtitlePath: enPath,
      zhSubtitlePath: zhPath,
      note: note,
    );
  } catch (e) {
    final String text = '$e';
    if (text.contains('用户取消') ||
        (cancelToken?.isCancelled ?? false)) {
      rethrow;
    }
    // ignore: avoid_print
    print('bilibili.prepare video error: $e');
    return BilibiliEpisodePrepareResult(
      enSubtitlePath: enPath,
      zhSubtitlePath: zhPath,
      note: note == null || note.isEmpty
          ? '本地下载失败：$e'
          : '$note；本地下载失败：$e',
    );
  }
}
