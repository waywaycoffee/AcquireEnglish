import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/shared_vocab_novel.dart';

/// Last successful shared-novel genre catalog for one word book.
///
/// Hub used to block on `/api/learning/shared-novels` with a bare spinner; when
/// the API stalled the module looked like a black screen. Hydrate from this
/// cache first, then refresh in the background.
class SharedNovelCatalogCache {
  const SharedNovelCatalogCache._();

  static String _key(String bookId) =>
      'shared_novel.catalog.v1.${bookId.trim()}';

  static String _savedAtKey(String bookId) =>
      'shared_novel.catalog.saved_at.v1.${bookId.trim()}';

  static Future<List<SharedNovelGenreItem>> read(String bookId) async {
    final String id = bookId.trim();
    if (id.isEmpty) return const <SharedNovelGenreItem>[];
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String? raw = prefs.getString(_key(id));
    if (raw == null || raw.isEmpty) {
      return const <SharedNovelGenreItem>[];
    }
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! List) return const <SharedNovelGenreItem>[];
      return decoded
          .whereType<Map<dynamic, dynamic>>()
          .map(
            (Map<dynamic, dynamic> row) =>
                SharedNovelGenreItem.fromJson(Map<String, dynamic>.from(row)),
          )
          .where((SharedNovelGenreItem item) => item.genre.isNotEmpty)
          .toList(growable: false);
    } on FormatException {
      return const <SharedNovelGenreItem>[];
    }
  }

  static Future<void> write(
    String bookId,
    List<SharedNovelGenreItem> items,
  ) async {
    final String id = bookId.trim();
    if (id.isEmpty) return;
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final List<Map<String, dynamic>> rows = items
        .map((SharedNovelGenreItem item) => item.toJson())
        .toList(growable: false);
    await prefs.setString(_key(id), jsonEncode(rows));
    await prefs.setInt(_savedAtKey(id), DateTime.now().millisecondsSinceEpoch);
  }
}
