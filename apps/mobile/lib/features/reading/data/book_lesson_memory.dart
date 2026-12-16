import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../authentication/presentation/auth_session.dart';
import '../domain/companion_review.dart';

/// Match the study account's normalized email, independently of token refresh.
/// An authenticated session without either identifier must not share guest data.
String bookLessonScope(WidgetRef ref) {
  final AuthSessionState session = ref.read(authSessionProvider);
  if (!session.isLoggedIn) return companionKey(<String>['guest']);
  final String email = session.email.trim().toLowerCase();
  if (email.isNotEmpty) return companionKey(<String>['account', email]);
  final String member = session.memberNo.trim();
  return member.isEmpty ? '' : companionKey(<String>['member', member]);
}

/// Page boundaries, including empty pages, affect the lesson's source indices.
String bookLessonFingerprint(List<String> pages, String level) =>
    companionKey(<String>[
      level.trim(),
      for (final String page in pages) page.trim().replaceAll('\r\n', '\n'),
    ]);

/// Local checkpoint per learner, book and content revision. Only teaching
/// prompts and progress belong here, never the full conversation or recordings.
class BookLessonMemory {
  BookLessonMemory({
    required String scope,
    required String bookId,
    required String fingerprint,
    SharedPreferencesAsync? prefs,
  }) : _prefs = prefs,
       _key = scope.isEmpty || bookId.trim().isEmpty || fingerprint.isEmpty
           ? ''
           : 'reading.lesson.v1.${companionKey(<String>[scope, bookId, fingerprint])}';

  final String _key;
  final SharedPreferencesAsync? _prefs;

  // Different routes can briefly own the same lesson. Queue both reads and
  // writes across instances so a rapid reopen sees the last enqueued save.
  static final Map<String, Completer<void>> _pending =
      <String, Completer<void>>{};

  Future<T> _serial<T>(
    Future<T> Function(SharedPreferencesAsync) action,
  ) async {
    final Completer<void>? previous = _pending[_key];
    final Completer<void> gate = Completer<void>();
    _pending[_key] = gate;
    try {
      if (previous != null) await previous.future;
      return await action(_prefs ?? SharedPreferencesAsync());
    } finally {
      if (identical(_pending[_key], gate)) _pending.remove(_key);
      gate.complete();
    }
  }

  Future<Map<String, dynamic>?> read() async {
    if (_key.isEmpty) return null;
    try {
      return await _serial(_load);
    } on Exception {
      return null;
      // SharedPreferencesAsync throws StateError if no platform is registered.
      // ignore: avoid_catching_errors
    } on StateError {
      return null;
    }
  }

  Future<Map<String, dynamic>?> _load(SharedPreferencesAsync prefs) async {
    try {
      final String? raw = await prefs.getString(_key);
      if (raw == null || raw.length > 100000) return null;
      final Object? value = jsonDecode(raw);
      if (value is! Map<String, dynamic>) return null;
      return _checkpoint(value);
    } on FormatException {
      return null;
      // getString documents TypeError for a preference of the wrong type.
      // ignore: avoid_catching_errors
    } on TypeError {
      return null;
    }
  }

  Future<void> save(Map<String, dynamic> value) async {
    if (_key.isEmpty) return;
    // Snapshot before the queue yields, including mutable history lists.
    final Map<String, dynamic>? next = _checkpoint(value);
    if (next == null) throw const FormatException('Invalid lesson checkpoint');
    await _serial<void>((SharedPreferencesAsync prefs) async {
      final Map<String, dynamic>? current = await _load(prefs);
      if (current != null) {
        final int round = current['round'] as int;
        final int incoming = next['round'] as int;
        if (incoming < round ||
            (incoming == round && current['done'] == true)) {
          return;
        }
      }
      // A single preference write commits the entire snapshot together.
      await prefs.setString(_key, jsonEncode(next));
    });
  }

  static const Map<String, int> _history = <String, int>{
    'recent': 8,
    'asked': 24,
    'weak': 24,
    'courseReview': 24,
  };
  static const Map<String, int> _text = <String, int>{
    'stage': 64,
    'prompt': 500,
    'echo': 256,
    'example': 160,
  };

  static String _clip(String text, int limit) => text.length <= limit
      ? text
      : String.fromCharCodes(text.runes.take(limit));

  static Map<String, dynamic>? _checkpoint(Map<String, dynamic> input) {
    final Object? round = input['round'];
    if (round is! int ||
        round < 0 ||
        input['done'] is! bool ||
        input['stage'] is! String ||
        (input['stage'] as String).trim().isEmpty) {
      return null;
    }
    final Map<String, dynamic> result = <String, dynamic>{
      'round': round,
      'done': input['done'],
      if (input['reduced'] is bool) 'reduced': input['reduced'],
    };
    for (final String field in const <String>[
      'version',
      'courseMinutes',
      'scene',
      'index',
      'vocab',
      'help',
      'misses',
      'correct',
      'attempts',
      'skipped',
    ]) {
      if (input[field] is int) result[field] = input[field];
    }
    for (final MapEntry<String, int> field in _text.entries) {
      final Object? text = input[field.key];
      if (text is String) result[field.key] = _clip(text, field.value);
    }
    for (final MapEntry<String, int> field in _history.entries) {
      final Object? values = input[field.key];
      if (values is! List<Object?>) continue;
      result[field.key] = <String>[
        for (final Object? text in values.skip(
          values.length > field.value ? values.length - field.value : 0,
        ))
          if (text is String) _clip(text, 500),
      ];
    }
    return result;
  }
}
