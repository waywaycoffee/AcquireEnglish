import 'dart:async';

import 'package:common_learn_english/features/authentication/presentation/auth_session.dart';
import 'package:common_learn_english/features/reading/data/book_lesson_memory.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Preferences extends Fake implements SharedPreferencesAsync {
  final Map<String, String> values = <String, String>{};
  final List<Future<void> Function()> delays = <Future<void> Function()>[];

  @override
  Future<String?> getString(String key) async => values[key];

  @override
  Future<void> setString(String key, String value) async {
    if (delays.isNotEmpty) await delays.removeAt(0)();
    values[key] = value;
  }
}

class _Auth extends AuthSession {
  @override
  AuthSessionState build() => const AuthSessionState();

  void setUser(AuthSessionState session) => state = session;
}

void main() {
  final _Preferences prefs = _Preferences();
  BookLessonMemory memory({
    String scope = 'student@example.test',
    String book = 'sample-book',
    String fingerprint = 'content-signature',
  }) => BookLessonMemory(
    scope: scope,
    bookId: book,
    fingerprint: fingerprint,
    prefs: prefs,
  );
  Map<String, dynamic> progress(
    int scene, {
    int round = 0,
    bool done = false,
  }) => <String, dynamic>{
    'version': 1,
    'round': round,
    'stage': done ? 'complete' : 'quiz',
    'scene': scene,
    'index': 1,
    'vocab': 2,
    'help': 0,
    'misses': 1,
    'correct': 1,
    'attempts': 2,
    'skipped': 0,
    'done': done,
    'recent': <String>['Why was the crow thirsty?'],
    'asked': <String>['Q1'],
    'weak': <String>['thirsty'],
    'prompt': 'Try saying it together.',
    'echo': 'I am thirsty.',
    'example': 'After playing, I am thirsty.',
    'reduced': true,
  };

  setUp(() {
    prefs.values.clear();
    prefs.delays.clear();
  });

  testWidgets('scope stays stable after token refresh and separates guests', (
    WidgetTester tester,
  ) async {
    late WidgetRef ref;
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[authSessionProvider.overrideWith(_Auth.new)],
        child: Consumer(
          builder: (BuildContext context, WidgetRef current, _) {
            ref = current;
            return const SizedBox();
          },
        ),
      ),
    );
    final _Auth auth = ref.read(authSessionProvider.notifier) as _Auth;
    final String guest = bookLessonScope(ref);
    await memory(scope: guest).save(progress(0));
    auth.setUser(
      const AuthSessionState(accessToken: 'first', email: ' Ada@Example.test '),
    );
    final String ada = bookLessonScope(ref);
    expect(ada, isNot(guest));
    expect(ada, isNot(contains('@')));
    expect(await memory(scope: ada).read(), isNull);
    auth.setUser(
      const AuthSessionState(
        accessToken: 'second',
        email: 'ada@example.test',
        memberNo: 'AE-1',
      ),
    );
    expect(bookLessonScope(ref), ada);
    auth.setUser(
      const AuthSessionState(accessToken: 'other', memberNo: 'AE-2'),
    );
    expect(bookLessonScope(ref), isNot(ada));
    expect(bookLessonScope(ref), isNot(guest));
    auth.setUser(const AuthSessionState(accessToken: 'pending'));
    await memory(scope: bookLessonScope(ref)).save(progress(3));
    expect(await memory(scope: bookLessonScope(ref)).read(), isNull);
    auth.setUser(const AuthSessionState());
    expect(await memory(scope: bookLessonScope(ref)).read(), progress(0));
  });

  test(
    'page order, blank pages, edition and level invalidate a prior plan',
    () {
      String fp(List<String> pages, [String level = 'M']) =>
          bookLessonFingerprint(pages, level);
      final String original = fp(<String>['A\r\nB', '', 'C']);
      expect(fp(<String>[' A\nB ', '', 'C'], ' M '), original);
      expect(fp(<String>['A\nB', 'C']), isNot(original));
      expect(fp(<String>['C', '', 'A\nB']), isNot(original));
      expect(fp(<String>['A\nB', '', 'C'], 'L'), isNot(original));
      expect(fp(<String>['A\nB', '', 'D']), isNot(original));
    },
  );

  test(
    'resumes the same book, account and edition without storing identifiers',
    () async {
      await memory().save(progress(2));
      expect(await memory().read(), progress(2));
      expect(await memory(scope: 'other').read(), isNull);
      expect(await memory(book: 'another book').read(), isNull);
      expect(await memory(fingerprint: 'new-edition').read(), isNull);
      expect(
        prefs.values.keys.single,
        matches(RegExp(r'^reading\.lesson\.v1\.[a-f0-9]{64}$')),
      );
    },
  );

  test(
    'the newest checkpoint wins across routes, even with slow writes',
    () async {
      final Completer<void> slow = Completer<void>();
      prefs.delays.add(() => slow.future);
      final Future<void> first = memory().save(progress(0));
      final Map<String, dynamic> later = progress(2);
      final Future<void> second = memory().save(later);
      later['scene'] = 9;
      (later['weak'] as List<String>).add('new value');
      final Future<Map<String, dynamic>?> reopened = memory().read();
      await memory(book: 'unrelated').save(progress(3));
      expect(prefs.values, hasLength(1));
      slow.complete();
      await Future.wait(<Future<void>>[first, second]);
      expect(await reopened, progress(2));
      expect(await memory().read(), progress(2));
    },
  );

  test(
    'late saves cannot reopen a finished round or overwrite the next one',
    () async {
      final BookLessonMemory store = memory();
      await store.save(progress(3, done: true));
      await memory().save(progress(2));
      expect(await store.read(), progress(3, done: true));
      await store.save(progress(0, round: 1));
      await memory().save(progress(3, done: true));
      expect(await store.read(), progress(0, round: 1));
    },
  );

  test(
    'history is bounded and non-lesson fields never enter preferences',
    () async {
      final List<String> turns = List<String>.generate(
        40,
        (int i) => 'task-$i',
      );
      await memory().save(<String, dynamic>{
        ...progress(0),
        'recent': turns,
        'asked': turns,
        'weak': turns,
        'prompt': '😀' * 510,
        'accessToken': 'never-save',
        'apiKey': 'never-save',
        'recording': <int>[42],
        'studentTranscript': 'never-save',
      });
      final Map<String, dynamic> restored = (await memory().read())!;
      expect(restored['recent'], turns.skip(32).toList());
      expect(restored['asked'], turns.skip(16).toList());
      expect(restored['weak'], turns.skip(16).toList());
      expect(restored['prompt'], '😀' * 500);
      expect(prefs.values.values.single, isNot(contains('never-save')));
      expect(restored.containsKey('recording'), isFalse);
    },
  );

  test(
    'corrupt values and platform write errors cannot stall later saves',
    () async {
      await memory().save(progress(2));
      final String key = prefs.values.keys.single;
      for (final String broken in <String>[
        '[',
        'null',
        '{}',
        '{"round":"x"}',
      ]) {
        prefs.values[key] = broken;
        expect(await memory().read(), isNull);
      }
      prefs.delays.add(() async => throw Exception('Write failed'));
      final Future<void> failure = expectLater(
        memory().save(progress(0)),
        throwsException,
      );
      await memory().save(progress(1));
      await failure;
      expect(await memory().read(), progress(1));
    },
  );
}
