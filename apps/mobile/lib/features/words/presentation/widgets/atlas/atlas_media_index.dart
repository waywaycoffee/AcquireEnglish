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

/// Lemma spellings to try against [buildAtlasImageIndex] (shared by 认/选/拼/句/扩).
///
/// Order: exact → hyphen/space variants → common inflection stems.
List<String> atlasLemmaVariants(String raw) {
  final String base = raw.trim().toLowerCase().replaceAll('’', "'");
  if (base.isEmpty) return const <String>[];
  final Set<String> out = <String>{base};
  void add(String value) {
    final String v = value.trim();
    if (v.isNotEmpty) out.add(v);
  }

  final String spaced = base.replaceAll(RegExp(r'[\s_]+'), ' ');
  add(spaced);
  add(spaced.replaceAll(' ', '-'));
  add(spaced.replaceAll(' ', ''));
  add(base.replaceAll(RegExp(r"[^a-z0-9\- ]"), ''));
  final String letters = base.replaceAll(RegExp(r"[^a-z]"), '');
  if (letters.length >= 4 && letters == base) {
    if (letters.endsWith('ies') && letters.length > 4) {
      add('${letters.substring(0, letters.length - 3)}y');
    }
    if (letters.endsWith('es') && letters.length > 4) {
      add(letters.substring(0, letters.length - 2));
    }
    if (letters.endsWith('s') && !letters.endsWith('ss')) {
      add(letters.substring(0, letters.length - 1));
    }
    if (letters.endsWith('ing') && letters.length > 5) {
      final String stem = letters.substring(0, letters.length - 3);
      add(stem);
      add('${stem}e');
      if (stem.length > 2 && stem[stem.length - 1] == stem[stem.length - 2]) {
        add(stem.substring(0, stem.length - 1));
      }
    }
    if (letters.endsWith('ed') && letters.length > 4) {
      final String stem = letters.substring(0, letters.length - 2);
      add(stem);
      add('${stem}e');
      if (stem.length > 2 && stem[stem.length - 1] == stem[stem.length - 2]) {
        add(stem.substring(0, stem.length - 1));
      }
      if (letters.endsWith('ied')) {
        add('${letters.substring(0, letters.length - 3)}y');
      }
    }
    if (letters.endsWith('ly') && letters.length > 4) {
      add(letters.substring(0, letters.length - 2));
    }
  }
  return out.toList(growable: false);
}

/// Index-only lookup (no network guess). Empty when no downloaded book has art.
String lookupAtlasImageInIndex(String lemma, Map<String, String> index) {
  if (index.isEmpty) return '';
  for (final String variant in atlasLemmaVariants(lemma)) {
    final String? hit = index[variant];
    if (hit != null && hit.isNotEmpty) return hit;
  }
  return '';
}

/// Single entry for 认选拼句扩: own URL → shared lemma index → mirrored path.
String resolveAtlasImageUrl({
  required String lemma,
  String fallback = '',
  Map<String, String> index = const <String, String>{},
}) {
  final String direct = fallback.trim();
  if (direct.isNotEmpty) {
    final String rewritten = rewriteAtlasMediaUrl(direct);
    return rewritten.isNotEmpty ? rewritten : direct;
  }
  final String hit = lookupAtlasImageInIndex(lemma, index);
  if (hit.isNotEmpty) return hit;
  final String key = lemma.trim().toLowerCase();
  if (key.isEmpty) return '';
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
