import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

const String _kUnlockedAt = 'growthBadgeUnlockedAt.v1';
const String _kCelebrated = 'growthBadgeCelebrated.v1';
const String _kToastDay = 'growthBadgeToastDay.v1';

/// Local persistence for badge unlock / celebration / toast day keys.
class GrowthBadgeStore {
  Map<String, String> _memoryUnlocked = <String, String>{};
  Set<String> _memoryCelebrated = <String>{};
  Map<String, String> _memoryToastDay = <String, String>{};

  Future<SharedPreferences?> _prefs() async {
    try {
      return await SharedPreferences.getInstance();
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, String>> readUnlockedAt() async {
    final SharedPreferences? prefs = await _prefs();
    if (prefs == null) return Map<String, String>.from(_memoryUnlocked);
    return _decodeMap(prefs.getString(_kUnlockedAt));
  }

  Future<void> writeUnlockedAt(Map<String, String> value) async {
    _memoryUnlocked = Map<String, String>.from(value);
    final SharedPreferences? prefs = await _prefs();
    if (prefs == null) return;
    await prefs.setString(_kUnlockedAt, jsonEncode(value));
  }

  Future<Set<String>> readCelebrated() async {
    final SharedPreferences? prefs = await _prefs();
    if (prefs == null) return Set<String>.from(_memoryCelebrated);
    final List<String>? rows = prefs.getStringList(_kCelebrated);
    return rows?.toSet() ?? <String>{};
  }

  Future<void> writeCelebrated(Set<String> value) async {
    _memoryCelebrated = Set<String>.from(value);
    final SharedPreferences? prefs = await _prefs();
    if (prefs == null) return;
    await prefs.setStringList(_kCelebrated, value.toList(growable: false));
  }

  Future<Map<String, String>> readToastDay() async {
    final SharedPreferences? prefs = await _prefs();
    if (prefs == null) return Map<String, String>.from(_memoryToastDay);
    return _decodeMap(prefs.getString(_kToastDay));
  }

  Future<void> writeToastDay(Map<String, String> value) async {
    _memoryToastDay = Map<String, String>.from(value);
    final SharedPreferences? prefs = await _prefs();
    if (prefs == null) return;
    await prefs.setString(_kToastDay, jsonEncode(value));
  }

  Map<String, String> _decodeMap(String? raw) {
    if (raw == null || raw.trim().isEmpty) return <String, String>{};
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) return <String, String>{};
      return decoded.map(
        (Object? key, Object? value) => MapEntry<String, String>(
          '$key',
          '$value',
        ),
      );
    } catch (_) {
      return <String, String>{};
    }
  }
}
