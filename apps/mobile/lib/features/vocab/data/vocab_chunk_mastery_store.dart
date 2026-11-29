import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Whole-chunk mastery keys (`chunk:<normalized text>`).
///
/// Persistence key kept as `vocab_chunk_lit_v1` for existing installs; UX
/// meaning is **已掌握 / 学会了**, not a bare checklist tick.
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

  bool isMastered(String text) => state.contains(keyFor(text));

  /// Power-user override: mark this chunk as already acquired.
  Future<void> markMastered(String text) async {
    final String k = keyFor(text);
    if (state.contains(k)) return;
    state = <String>{...state, k};
    await _persist();
  }

  /// 熄灭 / 「我还不会」.
  Future<void> unmarkMastered(String text) async {
    final String k = keyFor(text);
    if (!state.contains(k)) return;
    state = <String>{...state}..remove(k);
    await _persist();
  }

  /// Extinguish any stored chunk that contains [lemma] as a whole token.
  Future<int> extinguishLemma(String rawLemma) async {
    final String lemma = rawLemma.trim().toLowerCase();
    if (lemma.isEmpty || state.isEmpty) return 0;
    final RegExp token = RegExp(
      r'(^|[^a-z])' + RegExp.escape(lemma) + r'([^a-z]|$)',
    );
    final Set<String> next = <String>{};
    int removed = 0;
    for (final String key in state) {
      final String body = key.startsWith('chunk:') ? key.substring(6) : key;
      if (token.hasMatch(body)) {
        removed += 1;
        continue;
      }
      next.add(key);
    }
    if (removed == 0) return 0;
    state = next;
    await _persist();
    return removed;
  }
}

final NotifierProvider<VocabChunkMasteryController, Set<String>>
    vocabChunkMasteryProvider =
    NotifierProvider<VocabChunkMasteryController, Set<String>>(
  VocabChunkMasteryController.new,
);
