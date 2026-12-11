import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// 回填落盘：规范句进「句库」，错误表达进「错句本」。
///
/// 两份数据分开存，是因为用途不同：句库要能背、能复用到造句；
/// 错句本只做复盘，量会大很多，允许被裁剪。
class BossSpeakStore {
  BossSpeakStore(this._prefs);

  static const String _kSentences = 'bossSpeak.sentences.v1';
  static const String _kErrors = 'bossSpeak.errors.v1';
  static const int _maxErrors = 300;
  static const int _maxSentences = 500;

  final SharedPreferences _prefs;

  List<Map<String, dynamic>> sentences() => _read(_kSentences);

  List<Map<String, dynamic>> errors() => _read(_kErrors);

  /// 收藏规范句；同一句只留一条，重复收藏只更新时间。
  Future<void> saveSentence({
    required String sentence,
    String targetWord = '',
    String turnId = '',
    String source = 'boss',
  }) async {
    final String text = sentence.trim();
    if (text.isEmpty) return;
    final List<Map<String, dynamic>> rows = sentences();
    final String key = text.toLowerCase();
    rows.removeWhere(
      (Map<String, dynamic> row) => '${row['sentence'] ?? ''}'.toLowerCase() == key,
    );
    rows.insert(0, <String, dynamic>{
      'sentence': text,
      'target_word': targetWord,
      'turn_id': turnId,
      'source': source,
      'saved_at': DateTime.now().toIso8601String(),
    });
    await _write(_kSentences, rows.take(_maxSentences).toList(growable: false));
  }

  /// 记录错误表达：原文 + 错误标签 + 当时给的标准说法。
  Future<void> saveError({
    required String spoken,
    required String model,
    List<String> errorTags = const <String>[],
    String targetWord = '',
    String turnId = '',
    int penalty = 0,
  }) async {
    final String said = spoken.trim();
    if (said.isEmpty && errorTags.isEmpty) return;
    final List<Map<String, dynamic>> rows = errors();
    rows.insert(0, <String, dynamic>{
      'spoken': said,
      'model': model.trim(),
      'error_tags': errorTags,
      'target_word': targetWord,
      'turn_id': turnId,
      'penalty': penalty,
      'created_at': DateTime.now().toIso8601String(),
    });
    await _write(_kErrors, rows.take(_maxErrors).toList(growable: false));
  }

  /// 近 n 天同一错误标签的频次，用来决定要不要单独出一组巩固题。
  Map<String, int> tagCounts({int days = 14}) {
    final DateTime since = DateTime.now().subtract(Duration(days: days));
    final Map<String, int> out = <String, int>{};
    for (final Map<String, dynamic> row in errors()) {
      final DateTime? at = DateTime.tryParse('${row['created_at'] ?? ''}');
      if (at != null && at.isBefore(since)) continue;
      final List<dynamic> tags = (row['error_tags'] as List<dynamic>?) ?? const <dynamic>[];
      for (final dynamic tag in tags) {
        final String key = '$tag';
        out[key] = (out[key] ?? 0) + 1;
      }
    }
    return out;
  }

  List<Map<String, dynamic>> _read(String key) {
    final String? raw = _prefs.getString(key);
    if (raw == null || raw.isEmpty) return <Map<String, dynamic>>[];
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! List) return <Map<String, dynamic>>[];
      return decoded
          .whereType<Map<dynamic, dynamic>>()
          .map((Map<dynamic, dynamic> e) => e.cast<String, dynamic>())
          .toList(growable: true);
    } catch (_) {
      return <Map<String, dynamic>>[];
    }
  }

  Future<void> _write(String key, List<Map<String, dynamic>> rows) async {
    await _prefs.setString(key, jsonEncode(rows));
  }
}
