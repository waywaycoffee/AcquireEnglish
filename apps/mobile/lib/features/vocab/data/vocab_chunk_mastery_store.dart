import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Whole-chunk lighting keys (`chunk:<normalized text>`).
class VocabChunkMasteryController extends Notifier<Set<String>> {
  static const String _key = 'vocab_chunk_lit_v1';

  @override
  Set<String> build() {
    Future<void>.microtask(_hydrate);
    return const <String>{};
  }

  static String keyFor(String text) =>
      'chunk:${text.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ')}';

  Future<void> _hydrate() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String? raw = prefs.getString(_key);
    if (raw == null || raw.isEmpty) return;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! List) return;
      state = <String>{for (final Object? e in decoded) if (e != null) '$e'};
    } catch (_) {}
  }

  Future<void> _persist() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(state.toList()));
  }

  bool isLit(String text) => state.contains(keyFor(text));

  Future<void> light(String text) async {
    final String k = keyFor(text);
    if (state.contains(k)) return;
    state = <String>{...state, k};
    await _persist();
  }
}

final vocabChunkMasteryProvider =
    NotifierProvider<VocabChunkMasteryController, Set<String>>(
  VocabChunkMasteryController.new,
);
