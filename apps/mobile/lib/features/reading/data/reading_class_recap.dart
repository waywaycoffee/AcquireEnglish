import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../authentication/presentation/account_storage.dart';
import '../domain/companion_review.dart';
import 'book_lesson_memory.dart';

/// The owning page supplies the scope captured at lesson start. A late response
/// must never be attributed to whoever happens to be logged in now.
void rememberReadingLine(
  WidgetRef ref, {
  required String scope,
  required String bookId,
  required String title,
  required bool child,
  required String text,
}) {
  if (bookId.trim().isEmpty ||
      text.trim().isEmpty ||
      ref.read(studyAccountProvider).isEmpty ||
      scope != bookLessonScope(ref)) {
    return;
  }
  unawaited(
    ReadingClassRecaps(scope)
        .append(bookId: bookId, title: title, child: child, text: text)
        .catchError((Object _) {
          // A cache error must not delay or interrupt the lesson.
        }),
  );
}

typedef RecapLine = ({int at, bool child, String text});
typedef ClassRecap = ({String book, String title, List<RecapLine> lines});
typedef RecapState = ({bool enabled, List<ClassRecap> classes});

/// Keep text in the app-private cache, excluded from Android Auto Backup.
/// Never add these files to the study sync payload. An absent file always
/// means off, including after clearing the app cache or changing devices.
class ReadingClassRecaps {
  ReadingClassRecaps(
    this.scope, {
    this.cache = getTemporaryDirectory,
    this.now = DateTime.now,
  });
  final String scope;
  final Future<Directory> Function() cache;
  final DateTime Function() now;

  static const int _limit = 5;
  static const int _lineLimit = 40;
  static const RecapState _off = (enabled: false, classes: <ClassRecap>[]);
  static Future<void> _previous = Future<void>.value();

  // Serialize page changes, the consent switch and clearing. No delayed
  // teacher response can re-create a transcript after opting out.
  Future<T> _serial<T>(Future<T> Function(File) work) {
    final Future<T> next = _previous.then((_) async {
      if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(scope)) {
        throw ArgumentError('Missing account');
      }
      final Directory dir = await cache();
      return work(File('${dir.path}/reading-recap-v1-$scope.json'));
    });
    _previous = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  Future<void> _save(File file, List<ClassRecap> classes) => file.writeAsString(
    jsonEncode(<Object>[
      for (final ClassRecap entry in classes)
        <String, Object>{
          'book': entry.book,
          'title': entry.title,
          'lines': <Object>[
            for (final RecapLine row in entry.lines)
              <Object>[row.at, row.child, row.text],
          ],
        },
    ]),
  );

  Future<RecapState> _read(File file, int end) async {
    if (!await file.exists()) return _off;
    final int begin = end - const Duration(days: 7).inMilliseconds;
    final List<ClassRecap> classes = <ClassRecap>[];
    bool expired = false;
    try {
      if (await file.length() > 600000) throw const FormatException();
      final Object? decoded = jsonDecode(await file.readAsString());
      if (decoded is! List<Object?>) throw const FormatException();
      for (final Object? row in decoded.take(_limit)) {
        if (row case {
          'book': final String book,
          'title': final String title,
          'lines': final List<Object?> raw,
        }) {
          final List<RecapLine> lines = <RecapLine>[
            for (final Object? line in raw.take(_lineLimit))
              if (line case [
                final int at,
                final bool child,
                final String text,
              ] when at > begin && at <= end)
                (at: at, child: child, text: text),
          ];
          if (lines.length != raw.length) expired = true;
          if (lines.isNotEmpty) {
            classes.add((book: book, title: title, lines: lines));
          }
        }
      }
    } on FormatException {
      await file.delete();
      return _off;
    }
    if (expired) await _save(file, classes);
    return (enabled: true, classes: classes);
  }

  Future<RecapState> read() =>
      _serial((File file) => _read(file, now().millisecondsSinceEpoch));

  Future<void> setEnabled(bool value) => _serial((File file) async {
    if (value) {
      if (!await file.exists()) await _save(file, <ClassRecap>[]);
    } else if (await file.exists()) {
      await file.delete();
    }
  });

  Future<void> clear() => _serial((File file) async {
    if (await file.exists()) await _save(file, <ClassRecap>[]);
  });

  Future<void> append({
    required String bookId,
    required String title,
    required bool child,
    required String text,
  }) => _serial((File file) async {
    final int at = now().millisecondsSinceEpoch;
    final RecapState state = await _read(file, at);
    if (!state.enabled || bookId.trim().isEmpty || text.trim().isEmpty) return;
    final String book = companionKey(<String>[bookId]);
    final List<ClassRecap> classes = state.classes;
    final List<RecapLine> lines = <RecapLine>[];
    if (classes.isNotEmpty &&
        classes.first.book == book &&
        at - classes.first.lines.last.at <
            const Duration(minutes: 30).inMilliseconds) {
      lines.addAll(classes.removeAt(0).lines);
    }
    if (lines.length >= _lineLimit) lines.removeAt(0);
    lines.add((
      at: at,
      child: child,
      text: String.fromCharCodes(text.trim().runes.take(300)),
    ));
    classes.insert(0, (
      book: book,
      title: String.fromCharCodes(title.trim().runes.take(100)),
      lines: lines,
    ));
    await _save(file, classes.take(_limit).toList());
  });
}
