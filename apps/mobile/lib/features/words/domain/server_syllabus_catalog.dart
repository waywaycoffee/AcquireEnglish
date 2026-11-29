import 'dart:convert';

import 'syllabus_book.dart';

/// Top-level so a large catalog JSON can be parsed off the UI isolate.
ServerSyllabusCatalog parseServerSyllabusCatalogJson(String raw) {
  if (raw.trim().isEmpty) return ServerSyllabusCatalog.empty;
  final Object? data = jsonDecode(raw);
  if (data is Map<String, dynamic>) {
    return ServerSyllabusCatalog.fromJson(data);
  }
  if (data is Map) {
    return ServerSyllabusCatalog.fromJson(Map<String, dynamic>.from(data));
  }
  return ServerSyllabusCatalog.empty;
}

class ServerSyllabusCatalogItem {
  const ServerSyllabusCatalogItem({
    required this.id,
    required this.title,
    required this.kind,
    required this.examTag,
    required this.disclaimer,
    required this.wordCount,
    required this.url,
    this.bytes = 0,
    this.coverUrl = '',
    this.marketplace = SyllabusMarketplace.empty,
  });

  factory ServerSyllabusCatalogItem.fromJson(Map<String, dynamic> json) {
    final Object? marketRaw = json['marketplace'] ?? json['commerce'];
    return ServerSyllabusCatalogItem(
      id: '${json['id'] ?? ''}'.trim(),
      title: '${json['title'] ?? ''}'.trim(),
      kind: SyllabusBookKind.fromName('${json['kind'] ?? ''}'),
      examTag: '${json['examTag'] ?? ''}'.trim(),
      disclaimer: '${json['disclaimer'] ?? ''}'.trim(),
      wordCount: (json['wordCount'] as num?)?.toInt() ?? 0,
      url: '${json['url'] ?? ''}'.trim(),
      bytes: (json['bytes'] as num?)?.toInt() ?? 0,
      coverUrl: '${json['coverUrl'] ?? json['cover_url'] ?? ''}'.trim(),
      marketplace: marketRaw is Map
          ? SyllabusMarketplace.fromJson(Map<String, dynamic>.from(marketRaw))
          : SyllabusMarketplace.empty,
    );
  }

  final String id;
  final String title;
  final SyllabusBookKind kind;
  final String examTag;
  final String disclaimer;
  final int wordCount;
  final String url;
  final int bytes;
  final String coverUrl;

  /// Present when the book JSON carries a marketplace stub. Not a purchase.
  final SyllabusMarketplace marketplace;

  String get unitLabel => switch (kind) {
    SyllabusBookKind.pattern => '句型',
    SyllabusBookKind.foundation => '条目',
    SyllabusBookKind.word => '词',
  };
}

class ServerSyllabusCatalog {
  const ServerSyllabusCatalog({
    this.version = 1,
    this.count = 0,
    this.baseUrl = '',
    this.items = const <ServerSyllabusCatalogItem>[],
  });

  factory ServerSyllabusCatalog.fromJson(Map<String, dynamic> json) {
    final List<ServerSyllabusCatalogItem> items =
        <ServerSyllabusCatalogItem>[];
    final Object? raw = json['items'];
    if (raw is List) {
      for (final Object? item in raw) {
        if (item is! Map) continue;
        final ServerSyllabusCatalogItem parsed =
            ServerSyllabusCatalogItem.fromJson(
              Map<String, dynamic>.from(item),
            );
        if (parsed.id.isNotEmpty) items.add(parsed);
      }
    }
    return ServerSyllabusCatalog(
      version: (json['version'] as num?)?.toInt() ?? 1,
      count: (json['count'] as num?)?.toInt() ?? items.length,
      baseUrl: '${json['base_url'] ?? ''}'.trim(),
      items: List<ServerSyllabusCatalogItem>.unmodifiable(items),
    );
  }

  static const ServerSyllabusCatalog empty = ServerSyllabusCatalog();

  final int version;
  final int count;
  final String baseUrl;
  final List<ServerSyllabusCatalogItem> items;

  List<ServerSyllabusCatalogItem> ofKind(SyllabusBookKind kind) => items
      .where((ServerSyllabusCatalogItem item) => item.kind == kind)
      .toList(growable: false);
}
