import 'package:flutter/foundation.dart';

import 'companion_teach_policy.dart';
import 'line_teachability.dart';

/// In-memory cache for companion auto-explain replies on the same cue.
///
/// Avoids re-billing DeepSeek / CosyVoice when the learner re-opens 伴读 on
/// a line that was already explained this process. Not persisted (OK: saves
/// the hot-repeat case; cold start still pays once).
class CompanionExplainCacheEntry {
  CompanionExplainCacheEntry({
    required this.reply,
    this.audioUrl = '',
    this.audioBase64 = '',
    DateTime? savedAt,
  }) : savedAt = savedAt ?? DateTime.now();

  final String reply;
  final String audioUrl;
  final String audioBase64;
  final DateTime savedAt;

  bool get hasAudio =>
      audioUrl.trim().isNotEmpty || audioBase64.trim().isNotEmpty;
}

class CompanionExplainCache {
  CompanionExplainCache._();

  static final Map<String, CompanionExplainCacheEntry> _entries =
      <String, CompanionExplainCacheEntry>{};

  static const int maxEntries = 48;

  /// Stable key: material + cue time bucket + excerpt fingerprint.
  static String key({
    required String materialId,
    required String excerpt,
    double? timeSeconds,
  }) {
    final String mid =
        materialId.trim().isEmpty ? 'unknown' : materialId.trim().toLowerCase();
    final String ex = _normalizeExcerpt(excerpt);
    final int bucket =
        timeSeconds == null ? -1 : (timeSeconds * 10).round(); // 100ms
    return '$mid|$bucket|$ex';
  }

  static String _normalizeExcerpt(String raw) {
    return raw
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'[^\w\s\u4e00-\u9fff]'), '');
  }

  static CompanionExplainCacheEntry? get(String cacheKey) {
    final String k = cacheKey.trim();
    if (k.isEmpty) return null;
    return _entries[k];
  }

  static CompanionExplainCacheEntry? lookup({
    required String materialId,
    required String excerpt,
    double? timeSeconds,
  }) {
    return get(
      key(
        materialId: materialId,
        excerpt: excerpt,
        timeSeconds: timeSeconds,
      ),
    );
  }

  static void put(
    String cacheKey,
    CompanionExplainCacheEntry entry,
  ) {
    final String k = cacheKey.trim();
    final String reply = entry.reply.trim();
    if (k.isEmpty || reply.isEmpty) return;
    _entries[k] = entry;
    while (_entries.length > maxEntries) {
      _entries.remove(_entries.keys.first);
    }
  }

  static void putLookup({
    required String materialId,
    required String excerpt,
    double? timeSeconds,
    required String reply,
    String audioUrl = '',
    String audioBase64 = '',
  }) {
    put(
      key(
        materialId: materialId,
        excerpt: excerpt,
        timeSeconds: timeSeconds,
      ),
      CompanionExplainCacheEntry(
        reply: reply,
        audioUrl: audioUrl,
        audioBase64: audioBase64,
      ),
    );
  }

  /// Whether [message] looks like the canned auto-explain prompt (cacheable).
  static bool isAutoExplainPrompt(String message) {
    final String m = message.trim();
    if (m.isEmpty) return false;
    if (m == kBanxueExplainPrompt) return true;
    if (m == kBanxueLightExplainPrompt) return true;
    if (m.contains('讲解当前素材的知识要点')) return true;
    if (m.contains('若几乎没有值得记的词或结构')) return true;
    if (m.contains('请用中文简要讲解这句')) return true;
    return false;
  }

  @visibleForTesting
  static void debugClear() => _entries.clear();
}
