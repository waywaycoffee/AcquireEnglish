import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:hive_ce/hive.dart';

/// In-progress 「今日新学」pipeline (认选拼句扩). Cleared when the batch finishes.
class NewWordSessionDraft {
  const NewWordSessionDraft({
    required this.wordKeys,
    required this.stage,
    required this.index,
    required this.round,
    required this.updatedAt,
    this.deferred = const <String>{},
    this.mistakes = const <String>{},
    this.saved = const <String>{},
    this.phonicsOpen = false,
    this.sentenceIndex = 0,
    this.sentenceFilled = false,
    this.complete = false,
  });

  final List<String> wordKeys;
  final int stage;
  final int index;
  final int round;
  final DateTime updatedAt;
  final Set<String> deferred;
  final Set<String> mistakes;
  final Set<String> saved;
  final bool phonicsOpen;
  final int sentenceIndex;
  final bool sentenceFilled;
  final bool complete;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'wordKeys': wordKeys,
        'stage': stage,
        'index': index,
        'round': round,
        'updatedAt': updatedAt.toIso8601String(),
        'deferred': deferred.toList(),
        'mistakes': mistakes.toList(),
        'saved': saved.toList(),
        'phonicsOpen': phonicsOpen,
        'sentenceIndex': sentenceIndex,
        'sentenceFilled': sentenceFilled,
        'complete': complete,
      };

  factory NewWordSessionDraft.fromJson(Map<String, dynamic> json) =>
      NewWordSessionDraft(
        wordKeys: (json['wordKeys'] as List<dynamic>? ?? const <dynamic>[])
            .cast<String>(),
        stage: (json['stage'] as num?)?.toInt() ?? 0,
        index: (json['index'] as num?)?.toInt() ?? 0,
        round: (json['round'] as num?)?.toInt() ?? 0,
        updatedAt: DateTime.tryParse('${json['updatedAt'] ?? ''}') ??
            DateTime.fromMillisecondsSinceEpoch(0),
        deferred: (json['deferred'] as List<dynamic>? ?? const <dynamic>[])
            .cast<String>()
            .toSet(),
        mistakes: (json['mistakes'] as List<dynamic>? ?? const <dynamic>[])
            .cast<String>()
            .toSet(),
        saved: (json['saved'] as List<dynamic>? ?? const <dynamic>[])
            .cast<String>()
            .toSet(),
        phonicsOpen: json['phonicsOpen'] == true,
        sentenceIndex: (json['sentenceIndex'] as num?)?.toInt() ?? 0,
        sentenceFilled: json['sentenceFilled'] == true,
        complete: json['complete'] == true,
      );
}

class NewWordSessionDraftStore {
  const NewWordSessionDraftStore({
    required this.account,
    this.bookId = '',
    this.mode = '',
  });

  final String account;

  /// When set, draft is isolated per syllabus book so switching books cannot
  /// keep replaying the previous batch (e.g. always starting at ability).
  final String bookId;

  /// Study method scope (`sequential` / `shuffle` / …) so drafts do not leak
  /// across 「按顺序背」vs「打乱顺序」.
  final String mode;

  String get storageKey {
    final String book = bookId.trim();
    final String method = mode.trim();
    final String scope = book.isEmpty
        ? (method.isEmpty ? account : '$account||$method')
        : (method.isEmpty ? '$account|$book' : '$account|$book|$method');
    return 'new-word-session-v1:${sha256.convert(utf8.encode(scope))}';
  }

  NewWordSessionDraft? load(DateTime now) {
    if (!Hive.isBoxOpen('prefs')) return null;
    final String? raw = Hive.box<String>('prefs').get(storageKey);
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final NewWordSessionDraft draft = NewWordSessionDraft.fromJson(
        Map<String, dynamic>.from(jsonDecode(raw) as Map),
      );
      if (draft.complete || draft.wordKeys.isEmpty) return null;
      if (now.difference(draft.updatedAt) > const Duration(hours: 36)) {
        return null;
      }
      if (draft.updatedAt.isAfter(now.add(const Duration(minutes: 5)))) {
        return null;
      }
      final String expectedBook = bookId.trim();
      if (expectedBook.isNotEmpty) {
        final String prefix = 'syllabus:$expectedBook:';
        for (final String key in draft.wordKeys) {
          if (!key.startsWith(prefix)) return null;
        }
      }
      return draft;
    } catch (_) {
      return null;
    }
  }

  Future<void> save(NewWordSessionDraft draft) async {
    if (!Hive.isBoxOpen('prefs')) return;
    await Hive.box<String>('prefs').put(storageKey, jsonEncode(draft.toJson()));
  }

  Future<void> clear() async {
    if (!Hive.isBoxOpen('prefs')) return;
    await Hive.box<String>('prefs').delete(storageKey);
  }
}
