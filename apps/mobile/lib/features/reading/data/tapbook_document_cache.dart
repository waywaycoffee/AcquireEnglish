import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Local copy of one tapbook pack so a second open does not wait on the API.
///
/// Signed OSS URLs expire, so a copy older than [maxAge] is ignored and the
/// reader fetches a fresh pack.
class TapbookDocumentCache {
  const TapbookDocumentCache._();

  static const Duration maxAge = Duration(hours: 4);

  static Future<File> _file(String bookId) async {
    final Directory support = await getApplicationSupportDirectory();
    final Directory dir = Directory('${support.path}/tap_book_cache');
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    final String safe = bookId.replaceAll(RegExp('[^a-zA-Z0-9_-]'), '_');
    return File('${dir.path}/$safe.json');
  }

  static Future<Map<String, dynamic>?> readFresh(String bookId) async {
    try {
      final File file = await _file(bookId);
      if (!file.existsSync()) return null;
      final Object? decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return null;
      final int savedAt = (decoded['savedAt'] as num?)?.toInt() ?? 0;
      final int ageMs = DateTime.now().millisecondsSinceEpoch - savedAt;
      if (ageMs < 0 || ageMs > maxAge.inMilliseconds) return null;
      final Object? body = decoded['body'];
      if (body is Map<String, dynamic>) return body;
      if (body is Map) return Map<String, dynamic>.from(body);
    } catch (_) {
      return null;
    }
    return null;
  }

  static Future<void> write(String bookId, Map<String, dynamic> body) async {
    try {
      final File file = await _file(bookId);
      await file.writeAsString(
        jsonEncode(<String, dynamic>{
          'savedAt': DateTime.now().millisecondsSinceEpoch,
          'body': body,
        }),
      );
    } catch (_) {
      // A failed cache write must not block opening the book.
    }
  }
}
