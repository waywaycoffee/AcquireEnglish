import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/syllabus_book.dart';
import '../../syllabus_books_provider.dart';

/// Lemma → illustration URL from every downloaded illustrated / Word Atlas book.
///
/// Not limited to the *active* study book — favorite cards still need art when
/// the user is grinding 高考核心 etc.
Map<String, String> buildAtlasImageIndex(Iterable<SyllabusBook> books) {
  final Map<String, String> out = <String, String>{};
  for (final SyllabusBook book in books) {
    final bool preferAtlas = book.id.startsWith('word_atlas');
    for (final SyllabusWord entry in book.words) {
      final String lemma = entry.word.trim().toLowerCase();
      final String raw = entry.imageUrl.trim();
      if (lemma.isEmpty || raw.isEmpty) continue;
      final String url = rewriteAtlasMediaUrl(raw);
      final String resolved = url.isNotEmpty ? url : raw;
      if (preferAtlas || !out.containsKey(lemma)) {
        out[lemma] = resolved;
      }
    }
  }
  return out;
}

String resolveAtlasImageUrl({
  required String lemma,
  String fallback = '',
  Map<String, String> index = const <String, String>{},
}) {
  final String key = lemma.trim().toLowerCase();
  final String direct = fallback.trim();
  if (direct.isNotEmpty) {
    final String rewritten = rewriteAtlasMediaUrl(direct);
    return rewritten.isNotEmpty ? rewritten : direct;
  }
  if (key.isEmpty) return '';
  final String? hit = index[key];
  if (hit != null && hit.isNotEmpty) return hit;
  // Last-resort public path used by mirrored Word Atlas assets on ECS.
  // Image widgets walk CDN mirrors; 404 falls back to typographic plate.
  if (RegExp(r'^[a-z][a-z0-9\-]*$').hasMatch(key)) {
    return 'https://acquireenglish.curlhairai.com/media/misc/word_atlas/img/$key.webp';
  }
  return '';
}

final atlasImageIndexProvider = Provider<Map<String, String>>((Ref ref) {
  final SyllabusBooksState books = ref.watch(syllabusBooksProvider);
  return buildAtlasImageIndex(books.imported);
});
