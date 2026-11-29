import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Local mastery 0..1 per grammar node id.
class GrammarMasteryController extends Notifier<Map<String, double>> {
  static const String _key = 'grammar_mastery_v1';

  @override
  Map<String, double> build() {
    Future<void>.microtask(_hydrate);
    return const <String, double>{};
  }

  Future<void> _hydrate() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String? raw = prefs.getString(_key);
    if (raw == null || raw.isEmpty) return;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      state = <String, double>{
        for (final MapEntry<dynamic, dynamic> e in decoded.entries)
          '${e.key}': (e.value as num?)?.toDouble() ?? 0,
      };
    } catch (_) {}
  }

  Future<void> _persist() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(state));
  }

  double of(String id) => state[id] ?? 0;

  Future<void> setMastery(String id, double value) async {
    state = <String, double>{...state, id: value.clamp(0.0, 1.0)};
    await _persist();
  }

  Future<void> bump(String id, {double delta = 0.2}) async {
    await setMastery(id, of(id) + delta);
  }

  int litCount({double threshold = 0.6}) =>
      state.values.where((double v) => v >= threshold).length;
}

final grammarMasteryProvider =
    NotifierProvider<GrammarMasteryController, Map<String, double>>(
  GrammarMasteryController.new,
);
