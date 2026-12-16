import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:hive_ce/hive.dart';
import 'package:path_provider/path_provider.dart';

import '../../../constants/endpoints.dart';
import '../domain/reading_title_zh.dart';

/// Device-side jacket cache for reading shelf covers.
///
/// Remote files live on ECS under `/media/reading/covers/{key}.jpg`
/// (never shipped in the APK). After the first download, shelves paint from
/// `Documents/reading_covers/` so Huawei / flaky networks do not fall back
/// to the cloth hardcover.
const String _prefsCoversDirKey = 'reading_covers_dir_v1';

final Map<String, String> _memoryLocalByKey = <String, String>{};
String? _coversRoot;
final Map<String, Future<String?>> _inflight = <String, Future<String?>>{};

/// RAZ jackets are full page scans. A level grid starts dozens at once and
/// none finish until the pipe is split across all of them. Keep a few in
/// flight so the first row can paint. On-screen requests jump the queue
/// ahead of background prefetch.
const int _maxCoverDownloads = 4;
int _activeCoverDownloads = 0;
final List<Completer<void>> _coverWaiters = <Completer<void>>[];

Future<void> _acquireCoverDownload({required bool priority}) async {
  if (_activeCoverDownloads < _maxCoverDownloads) {
    _activeCoverDownloads++;
    return;
  }
  final Completer<void> gate = Completer<void>();
  if (priority) {
    _coverWaiters.insert(0, gate);
  } else {
    _coverWaiters.add(gate);
  }
  await gate.future;
  // The releasing download transferred this slot; do not increment again.
}

void _releaseCoverDownload() {
  if (_coverWaiters.isNotEmpty) {
    _coverWaiters.removeAt(0).complete();
    return;
  }
  _activeCoverDownloads = (_activeCoverDownloads - 1).clamp(0, _maxCoverDownloads);
}

/// Pictorial cover keys (`p:` title hash) from media/reading/covers/index.json.
/// Blank cloth bindings used an older `t:` generation and must not be reused.
const Map<String, String> kFeaturedReadingCoverKeys = <String, String>{
  'the wonderful wizard of oz': 'f78810b62852f92cd447',
  '绿野仙踪': 'f78810b62852f92cd447',
  'pride and prejudice': 'd7eb514022c72793574f',
  '傲慢与偏见': 'd7eb514022c72793574f',
  'frankenstein': 'd5b6470792097cce488b',
  '弗兰肯斯坦': 'd5b6470792097cce488b',
  'dracula': '3b0379b15a53e5f4979c',
  '德古拉': '3b0379b15a53e5f4979c',
  "alice's adventures in wonderland": '0ad87ab0c9efd6418cef',
  '爱丽丝漫游奇境': '0ad87ab0c9efd6418cef',
  'the adventures of sherlock holmes': '61061030b52a423ef1cc',
  '福尔摩斯探案集': '61061030b52a423ef1cc',
  'a christmas carol': 'c3a01b571e32124ae326',
  '圣诞颂歌': 'c3a01b571e32124ae326',
  'treasure island': 'c010f2287a1bb0b00231',
  '金银岛': 'c010f2287a1bb0b00231',
  "gulliver's travels": '2edce47870e988fe567e',
  '格列佛游记': '2edce47870e988fe567e',
  'adventures of huckleberry finn': 'bbcd4717f86210d8399a',
  '哈克贝利·费恩历险记': 'bbcd4717f86210d8399a',
  'moby dick': '74bf8a7dd9b9a99ebbde',
  '白鲸': '74bf8a7dd9b9a99ebbde',
  'twenty thousand leagues under the seas': 'df6b36bbf1c793d76c3a',
  'twenty thousand leagues under the sea': 'df6b36bbf1c793d76c3a',
  '海底两万里': 'df6b36bbf1c793d76c3a',
  'the call of the wild': '2716bc32d4cbf97a376e',
  '野性的呼唤': '2716bc32d4cbf97a376e',
  'little women': 'bdae150d506905d2855c',
  '小妇人': 'bdae150d506905d2855c',
  'jane eyre': 'f31e9bc83be6bb3e900e',
  '简·爱': 'f31e9bc83be6bb3e900e',
  'the picture of dorian gray': 'f7665fcc198960190590',
  '道林·格雷的画像': 'f7665fcc198960190590',
  'the war of the worlds': '2ba384d5bef4533c4bf0',
  '世界大战': '2ba384d5bef4533c4bf0',
  "harry potter and the sorcerer's stone": 'e938f2b58767e37e6428',
  'harry potter and the sorcerers stone': 'e938f2b58767e37e6428',
  "harry potter and the philosopher's stone": 'e938f2b58767e37e6428',
  '哈利·波特与魔法石': 'e938f2b58767e37e6428',
  'harry potter and the chamber of secrets': 'f455d6fe31d752327a40',
  '哈利·波特与密室': 'f455d6fe31d752327a40',
  'harry potter and the prisoner of azkaban': '412a0ce3e40562e5f74a',
  '哈利·波特与阿兹卡班的囚徒': '412a0ce3e40562e5f74a',
  'harry potter and the goblet of fire': 'cb985030e24ec3e3e4bc',
  '哈利·波特与火焰杯': 'cb985030e24ec3e3e4bc',
  'harry potter and the order of the phoenix': '82c9dc7abd4a1b90bc09',
  '哈利·波特与凤凰社': '82c9dc7abd4a1b90bc09',
  'harry potter and the half-blood prince': '08ba80fdfc9ad1a54dd5',
  '哈利·波特与混血王子': '08ba80fdfc9ad1a54dd5',
  'harry potter and the deathly hallows': '3b4bd2a5cd25b07eb6b0',
  '哈利·波特与死亡圣器': '3b4bd2a5cd25b07eb6b0',
};

/// Stable relative cover path for Wizard of Oz (seeded on ECS / OSS).
const String kWizardOfOzCoverRelative =
    '/media/reading/covers/f78810b62852f92cd447.jpg';

String? featuredReadingCoverRelativeForTitle(String title) {
  // Curly apostrophes (Alice’s / Gulliver’s) and bilingual wrappers must
  // match the straight-ASCII keys below.
  final String normalized = normalizeReadingTitleKey(title)
      .replaceAll('‘', "'")
      .replaceAll('ʼ', "'")
      .replaceAll('ë', 'e')
      .replaceAll('é', 'e')
      .replaceAll(RegExp(r'[\(（][^\)）]*[\)）]'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (normalized.isEmpty) {
    return null;
  }
  for (final MapEntry<String, String> e in kFeaturedReadingCoverKeys.entries) {
    if (normalized == e.key ||
        normalized.contains(e.key) ||
        (normalized.length >= 8 && e.key.endsWith(' $normalized'))) {
      return '/media/reading/covers/${e.value}.jpg';
    }
  }
  return null;
}

Future<Directory> readingCoverDirectory() async {
  if (_coversRoot != null && _coversRoot!.isNotEmpty) {
    final Directory cached = Directory(_coversRoot!);
    if (!cached.existsSync()) {
      await cached.create(recursive: true);
    }
    return cached;
  }
  final Directory docs = await getApplicationDocumentsDirectory();
  final Directory dir = Directory('${docs.path}/reading_covers');
  if (!dir.existsSync()) {
    await dir.create(recursive: true);
  }
  _coversRoot = dir.path;
  _persistCoversRoot(dir.path);
  return dir;
}

void _persistCoversRoot(String path) {
  if (!Hive.isBoxOpen('prefs')) {
    return;
  }
  unawaited(Hive.box<String>('prefs').put(_prefsCoversDirKey, path));
}

String? _readPersistedCoversRoot() {
  if (_coversRoot != null && _coversRoot!.isNotEmpty) {
    return _coversRoot;
  }
  if (!Hive.isBoxOpen('prefs')) {
    return null;
  }
  final String? saved =
      Hive.box<String>('prefs').get(_prefsCoversDirKey)?.trim();
  if (saved == null || saved.isEmpty) {
    return null;
  }
  _coversRoot = saved;
  return saved;
}

String readingCoverCacheKey(String coverUrlOrDocId) {
  final String raw = coverUrlOrDocId.trim();
  if (raw.isEmpty) {
    return '';
  }
  final RegExpMatch? media = RegExp(
    r'/media/reading/covers/([a-f0-9]{8,40})\.(?:jpe?g|png|webp)',
    caseSensitive: false,
  ).firstMatch(raw);
  if (media != null) {
    return media.group(1)!.toLowerCase();
  }
  // K12 textbook jackets: /media/reading/k12/{book_id}/cover.jpg
  final RegExpMatch? k12 = RegExp(
    r'/media/reading/k12/([a-z0-9_\-]+)/cover\.(?:jpe?g|png|webp)',
    caseSensitive: false,
  ).firstMatch(raw);
  if (k12 != null) {
    return 'k12_${k12.group(1)!.toLowerCase()}';
  }
  // Many picture books share a long URL prefix, including the series path.
  final Uri? uri = Uri.tryParse(raw);
  if (uri != null && (uri.hasAuthority || raw.startsWith('/'))) {
    return 'url_${sha256.convert(utf8.encode(raw))}';
  }
  // Doc id / arbitrary string → filesystem-safe key.
  final String cleaned = raw
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9_\-]'), '_')
      .replaceAll(RegExp(r'_+'), '_')
      .replaceAll(RegExp(r'^_|_$'), '');
  if (cleaned.isEmpty) {
    return '';
  }
  return cleaned.length <= 64 ? cleaned : cleaned.substring(0, 64);
}

String resolveReadingCoverRemoteUrl(String? coverUrl) {
  final String value = (coverUrl ?? '').trim();
  if (value.isEmpty) {
    return '';
  }
  if (value.startsWith('http://') || value.startsWith('https://')) {
    return value;
  }
  final String base = Endpoints.normalizeBaseUrl(Endpoints.baseUrl)
      .replaceAll(RegExp(r'/$'), '');
  if (value.startsWith('/')) {
    return '$base$value';
  }
  if (value.startsWith('media/')) return '$base/$value';
  if (value.startsWith('reading/')) return '$base/media/$value';
  if (value.startsWith('covers/')) return '$base/media/reading/$value';
  if (RegExp(r'\.(jpe?g|png|webp)$', caseSensitive: false).hasMatch(value)) {
    return '$base/media/reading/covers/$value';
  }
  return '$base/media/reading/covers/$value.jpg';
}

File? _localHit(String key, Directory dir) {
  if (key.isEmpty) {
    return null;
  }
  final String? remembered = _memoryLocalByKey[key];
  if (remembered != null) {
    final File rememberedFile = File(remembered);
    if (rememberedFile.existsSync() && rememberedFile.lengthSync() > 1024) {
      return rememberedFile;
    }
    _memoryLocalByKey.remove(key);
  }
  for (final String name in <String>[
    '$key.jpg',
    '$key.jpeg',
    '$key.png',
    '$key.webp',
  ]) {
    final File file = File('${dir.path}/$name');
    if (file.existsSync() && file.lengthSync() > 1024) {
      _memoryLocalByKey[key] = file.path;
      return file;
    }
  }
  return null;
}

/// Instant local path when already cached (sync, for first paint).
String? cachedReadingCoverPathSync(String coverUrlOrDocId) {
  final String key = readingCoverCacheKey(coverUrlOrDocId);
  if (key.isEmpty) {
    return null;
  }
  final String? remembered = _memoryLocalByKey[key];
  if (remembered != null) {
    try {
      final File file = File(remembered);
      if (file.existsSync() && file.lengthSync() > 1024) {
        return remembered;
      }
    } catch (_) {}
    _memoryLocalByKey.remove(key);
  }
  final String? root = _readPersistedCoversRoot();
  if (root == null) {
    return null;
  }
  try {
    return _localHit(key, Directory(root))?.path;
  } catch (_) {
    return null;
  }
}

/// Download (or reuse) a jacket into Documents/reading_covers.
///
/// [priority] is for a cover that is on screen. Background prefetch stays
/// behind those so a RAZ shelf is not stuck behind a library warm-up.
Future<String?> ensureReadingCoverCached(
  String coverUrl, {
  bool priority = true,
}) async {
  final String remote = resolveReadingCoverRemoteUrl(coverUrl);
  if (remote.isEmpty) {
    return null;
  }
  final String key = readingCoverCacheKey(coverUrl);
  if (key.isEmpty) {
    return null;
  }
  final Future<String?>? existing = _inflight[key];
  if (existing != null) {
    return existing;
  }
  final Future<String?> job = () async {
    final Directory dir = await readingCoverDirectory();
    final File? hit = _localHit(key, dir);
    if (hit != null) {
      return hit.path;
    }
    await _acquireCoverDownload(priority: priority);
    final File out = File('${dir.path}/$key.jpg');
    final File part = File('${out.path}.part');
    final Dio dio = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 20),
          receiveTimeout: const Duration(seconds: 60),
          followRedirects: true,
          maxRedirects: 5,
          responseType: ResponseType.bytes,
          headers: const <String, String>{
            'User-Agent':
                'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 '
                '(KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36',
            'Accept': 'image/jpeg,image/*,*/*',
          },
          validateStatus: (int? code) =>
              code != null && code >= 200 && code < 400,
        ),
      );
    try {
      final Response<List<int>> resp = await dio.get<List<int>>(remote);
      final List<int>? bytes = resp.data;
      if (bytes == null || bytes.length < 1024 ||
          resp.headers.value(Headers.contentTypeHeader)?.startsWith('text/') == true) {
        return null;
      }
      await part.writeAsBytes(bytes, flush: true);
      if (out.existsSync()) {
        await out.delete();
      }
      await part.rename(out.path);
      _memoryLocalByKey[key] = out.path;
      return out.path;
    } catch (_) {
      try {
        if (part.existsSync()) {
          await part.delete();
        }
      } catch (_) {}
      return null;
    } finally {
      _releaseCoverDownload();
      dio.close();
    }
  }();
  _inflight[key] = job;
  try {
    return await job;
  } finally {
    _inflight.remove(key);
  }
}

/// Warm local jackets for a list of ECS cover URLs (deduped).
Future<void> prefetchReadingCovers(Iterable<String> coverUrls) async {
  final List<String> urls = coverUrls
      .map((String u) => u.trim())
      .where((String u) => u.isNotEmpty)
      .toSet()
      .toList(growable: false);
  if (urls.isEmpty) {
    return;
  }
  await Future.wait(
    urls.map((String url) => ensureReadingCoverCached(url, priority: false)),
  );
}
