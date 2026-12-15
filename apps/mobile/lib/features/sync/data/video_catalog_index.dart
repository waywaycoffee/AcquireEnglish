import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce/hive.dart';

import '../../import_course/domain/bilibili_import.dart';
import 'acquire_api_client.dart';

/// 视频目录的本地索引。
///
/// 竞品（小鹦看看）的目录条目基本固定、每天小改，所以它们可以把"目录 + 封面"
/// 提前落盘，打开页面读本地。这里对同一件事做落地：
/// - 服务端下发带 `version` 的目录清单；
/// - 版本没变就用本地那份，不发请求也不重建；
/// - 版本变了才整包覆盖，并交给封面预热逻辑。
class VideoCatalogIndex {
  const VideoCatalogIndex({
    required this.version,
    required this.items,
    required this.savedAt,
  });

  final String version;
  final List<AcquireDailyFeedItemDto> items;
  final int savedAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'version': version,
        'savedAt': savedAt,
        'items': <Map<String, dynamic>>[
          for (final AcquireDailyFeedItemDto item in items) _itemToJson(item),
        ],
      };

  static VideoCatalogIndex? fromJson(Map<String, dynamic> json) {
    final List<dynamic> raw = json['items'] as List<dynamic>? ?? const <dynamic>[];
    final List<AcquireDailyFeedItemDto> items = raw
        .whereType<Map<dynamic, dynamic>>()
        .map(
          (Map<dynamic, dynamic> e) =>
              AcquireDailyFeedItemDto.fromJson(e.cast<String, dynamic>()),
        )
        .where((AcquireDailyFeedItemDto i) => i.id.isNotEmpty)
        .toList(growable: false);
    if (items.isEmpty) return null;
    return VideoCatalogIndex(
      version: json['version'] as String? ?? '',
      items: items,
      savedAt: (json['savedAt'] as num?)?.toInt() ?? 0,
    );
  }

  static Map<String, dynamic> _itemToJson(AcquireDailyFeedItemDto item) =>
      <String, dynamic>{
        'id': item.id,
        'bvid': item.bvid,
        'title': item.title,
        'author': item.author,
        'coverUrl': item.coverUrl,
        'durationSec': item.durationSec,
        'watchUrl': item.watchUrl,
        'description': item.description,
        'tags': item.tags,
        'source': item.source,
        'reason': item.reason,
        'subtitleEnUrl': item.subtitleEnUrl,
        'subtitleZhUrl': item.subtitleZhUrl,
      };
}

class VideoCatalogIndexStore {
  static const String _key = 'video_catalog_index_v1';
  static const int _maxChars = 3 * 1024 * 1024;

  static VideoCatalogIndex? load() {
    if (!Hive.isBoxOpen('prefs')) return null;
    final String? raw = Hive.box<String>('prefs').get(_key);
    if (raw == null || raw.isEmpty) return null;
    try {
      return VideoCatalogIndex.fromJson(
        (jsonDecode(raw) as Map<dynamic, dynamic>).cast<String, dynamic>(),
      );
    } catch (error) {
      debugPrint('[catalogindex] decode failed: $error');
      return null;
    }
  }

  /// 目录清单最大 3MB，`jsonDecode` 是纯 CPU 的同步活。
  /// 以前在 provider 首次初始化时直接在 UI 线程解，进「看看」的第一帧
  /// 会被这 3MB 顶出上百毫秒；这里把解码放到 isolate。
  static Future<VideoCatalogIndex?> loadAsync() async {
    if (!Hive.isBoxOpen('prefs')) return null;
    final String? raw = Hive.box<String>('prefs').get(_key);
    if (raw == null || raw.isEmpty) return null;
    try {
      return await compute(_decodeCatalogIndexRaw, raw);
    } catch (error) {
      debugPrint('[catalogindex] decode failed: $error');
      return null;
    }
  }

  static VideoCatalogIndex? _decodeCatalogIndexRaw(String raw) {
    try {
      return VideoCatalogIndex.fromJson(
        (jsonDecode(raw) as Map<dynamic, dynamic>).cast<String, dynamic>(),
      );
    } catch (error) {
      debugPrint('[catalogindex] decode failed: $error');
      return null;
    }
  }

  static Future<void> save(VideoCatalogIndex index) async {
    if (!Hive.isBoxOpen('prefs')) return;
    final String raw = jsonEncode(index.toJson());
    if (raw.length > _maxChars) return;
    await Hive.box<String>('prefs').put(_key, raw);
  }
}

/// 目录索引：优先返回本地那份，只有版本变了才去网络取。
///
/// 失败时退回本地索引，保证列表页永远有内容可渲染，不因为一次网络抖动空白。
final FutureProvider<VideoCatalogIndex?> videoCatalogIndexProvider =
    FutureProvider<VideoCatalogIndex?>((Ref ref) async {
  final VideoCatalogIndex? local = await VideoCatalogIndexStore.loadAsync();
  if (local != null) {
    BilibiliImport.indexCatalogIds(local.items.map((AcquireDailyFeedItemDto item) => item.bvid));
  }
  try {
    final AcquireApiClient api = ref.watch(acquireApiClientProvider);
    final ({String version, List<AcquireDailyFeedItemDto> items}) remote =
        await api.videoManifest();
    if (remote.items.isEmpty) return local;
    if (local != null && local.version == remote.version) return local;
    final VideoCatalogIndex index = VideoCatalogIndex(
      version: remote.version,
      items: remote.items,
      savedAt: DateTime.now().millisecondsSinceEpoch,
    );
    BilibiliImport.indexCatalogIds(index.items.map((AcquireDailyFeedItemDto item) => item.bvid));
    await VideoCatalogIndexStore.save(index);
    debugPrint(
      '[catalogindex] updated v=${index.version} n=${index.items.length}',
    );
    return index;
  } catch (error) {
    debugPrint('[catalogindex] fetch failed, using local: $error');
    return local;
  }
});
