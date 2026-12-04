import 'package:shared_preferences/shared_preferences.dart';

import '../domain/tap_picture_book.dart';

/// Remembers the last opened TapBook and the page reached.
///
/// Keys intentionally mirror the older `tapbook.last_book` naming so any
/// progress already written by earlier builds keeps working.
class TapbookProgress {
  const TapbookProgress({this.bookId, this.pageIndex = 0});

  final String? bookId;
  final int pageIndex;
}

class TapbookProgressStore {
  const TapbookProgressStore._();

  static const String lastBookKey = 'tapbook.last_book';
  static const String pageKeyPrefix = 'tapbook.page.';
  static const String playbackModeKey = 'tapbook.playback_mode.v1';

  static String pageKey(String bookId) => '$pageKeyPrefix$bookId';

  static Future<TapbookProgress> read() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String? bookId = prefs.getString(lastBookKey)?.trim();
    if (bookId == null || bookId.isEmpty) {
      return const TapbookProgress();
    }
    return TapbookProgress(
      bookId: bookId,
      pageIndex: prefs.getInt(pageKey(bookId)) ?? 0,
    );
  }

  static Future<int> pageFor(String bookId) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    return prefs.getInt(pageKey(bookId)) ?? 0;
  }

  static Future<void> save({
    required String bookId,
    required int pageIndex,
  }) async {
    final String id = bookId.trim();
    if (id.isEmpty) return;
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(lastBookKey, id);
    await prefs.setInt(pageKey(id), pageIndex < 0 ? 0 : pageIndex);
  }

  static Future<TapPlaybackMode> readPlaybackMode() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    return TapPlaybackModeX.parse(prefs.getString(playbackModeKey));
  }

  static Future<void> savePlaybackMode(TapPlaybackMode mode) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(playbackModeKey, mode.storageValue);
  }
}
