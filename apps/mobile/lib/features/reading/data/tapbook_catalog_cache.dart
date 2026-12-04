import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Last successful TapBook shelf catalog (device-side).
///
/// Shelf used to block on `/api/reading/tapbooks` with a bare spinner; when the
/// API stalled the module looked like a black screen. Hydrate from this cache
/// first, then refresh in the background.
class TapbookCatalogCache {
  const TapbookCatalogCache._();

  static const String _key = 'tapbook.catalog.v1';
  static const String _savedAtKey = 'tapbook.catalog.saved_at.v1';

  static Future<List<Map<String, dynamic>>> read() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String? raw = prefs.getString(_key);
    if (raw == null || raw.isEmpty) {
      return const <Map<String, dynamic>>[];
    }
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! List) return const <Map<String, dynamic>>[];
      return decoded
          .whereType<Map>()
          .map((Map<dynamic, dynamic> row) => Map<String, dynamic>.from(row))
          .toList(growable: false);
    } on FormatException {
      return const <Map<String, dynamic>>[];
    }
  }

  static Future<DateTime?> savedAt() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final int? ms = prefs.getInt(_savedAtKey);
    if (ms == null || ms <= 0) return null;
    return DateTime.fromMillisecondsSinceEpoch(ms);
  }

  static Future<void> write(List<Map<String, dynamic>> books) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(books));
    await prefs.setInt(_savedAtKey, DateTime.now().millisecondsSinceEpoch);
  }
}
