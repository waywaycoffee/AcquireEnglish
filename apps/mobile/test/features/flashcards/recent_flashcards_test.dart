import 'dart:async';

import 'package:common_learn_english/features/authentication/presentation/auth_session.dart';
import 'package:common_learn_english/features/flashcards/data/flashcards_client.dart';
import 'package:common_learn_english/features/flashcards/domain/flashcard_models.dart';
import 'package:common_learn_english/features/flashcards/flashcards_providers.dart';
import 'package:common_learn_english/features/flashcards/presentation/recent_flashcards.dart';
import 'package:common_learn_english/features/shell/presentation/study_hub_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Session extends AuthSession {
  _Session(this.token);
  final String token;
  @override
  AuthSessionState build() => AuthSessionState(accessToken: token);
  void useToken(String value) => state = AuthSessionState(accessToken: value);
}

FlashcardCard _card(String name, {int score = 0}) => FlashcardCard(
  id: 'id-$name',
  words: <FlashcardWord>[
    FlashcardWord(lemma: name),
    const FlashcardWord(lemma: 'book'),
    const FlashcardWord(lemma: 'read'),
  ],
  storyZh: '故事',
  translated: score > 0,
  bestScore: score,
  rarity: 'SSR',
);

class _Api extends Fake implements FlashcardsClient {
  _Api(this.cards);
  List<FlashcardCard> cards;
  bool fail = false;
  int requests = 0;
  Future<List<PoolWord>>? pending;

  @override
  Future<List<FlashcardCard>> listCards({
    String before = '',
    int limit = 20,
  }) async {
    requests++;
    if (fail) throw StateError('offline');
    return cards;
  }

  @override
  Future<List<PoolWord>> listPool({int limit = 120}) async =>
      pending ?? const <PoolWord>[PoolWord(id: 1, lemma: 'leaf')];
}

Future<GoRouter> _show(
  WidgetTester tester,
  _Api api, {
  Brightness brightness = Brightness.light,
  bool fullPage = false,
  double width = 390,
  double scale = 1,
  _Session? session,
  _Api? second,
}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final GoRouter router = GoRouter(
    routes: <RouteBase>[
      GoRoute(
        path: '/',
        builder: (_, _) => fullPage
            ? const StudyHubScreen()
            : const Scaffold(
                body: SingleChildScrollView(
                  padding: EdgeInsets.symmetric(horizontal: 20),
                  child: RecentFlashcards(),
                ),
              ),
      ),
      for (final String path in <String>[
        '/login',
        '/words/flashcards',
        '/words/flashcards/:id',
      ])
        GoRoute(
          path: path,
          builder: (_, GoRouterState state) =>
              Scaffold(body: Text(state.uri.toString())),
        ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: <Override>[
        authSessionProvider.overrideWith(() => session ?? _Session('one')),
        flashcardsClientProvider.overrideWith((Ref ref) {
          final String token = ref.watch(authSessionProvider).accessToken;
          return token == 'two' ? second! : api;
        }),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        theme: ThemeData(brightness: brightness),
        builder: (BuildContext context, Widget? child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

void main() {
  for (final Brightness brightness in Brightness.values) {
    testWidgets('recent cards precede the study grid in $brightness', (
      WidgetTester tester,
    ) async {
      final _Api api = _Api(<FlashcardCard>[
        _card('kite'),
        _card('cloud'),
        _card('tree', score: 85),
      ]);
      final GoRouter router = await _show(
        tester,
        api,
        fullPage: true,
        brightness: brightness,
      );
      expect(find.text('最近闪卡').hitTestable(), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('最近闪卡')).dy,
        lessThan(tester.getTopLeft(find.text('语法闯关')).dy),
      );
      expect(
        tester.getTopLeft(find.text('kite')).dx,
        lessThan(tester.getTopLeft(find.text('cloud')).dx),
      );
      expect(find.text('待翻译'), findsNWidgets(2));
      expect(find.text('最好 85 分').hitTestable(), findsOneWidget);
      for (final (String label, String path) in <(String, String)>[
        ('tree', '/words/flashcards/id-tree'),
        ('全部卡册', '/words/flashcards?tab=1'),
        ('词袋 · leaf', '/words/flashcards'),
      ]) {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        expect(find.text(path), findsOneWidget);
        router.pop();
        await tester.pumpAndSettle();
      }
      expect(api.requests, 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    });
  }

  testWidgets(
    'small screen, large text, swipe up to six cards and reset for a new draw',
    (WidgetTester tester) async {
      final _Api api = _Api(<FlashcardCard>[
        for (final String name in <String>[
          'one',
          'two',
          'three',
          'four',
          'five',
          'six',
          'seven',
        ])
          _card(name),
      ]);
      await _show(tester, api, width: 320, scale: 1.6);
      expect(find.text('one').hitTestable(), findsOneWidget);
      for (int i = 0; i < 3; i++) {
        await tester.drag(find.byType(ListView), const Offset(-500, 0));
        await tester.pumpAndSettle();
      }
      expect(find.text('six').hitTestable(), findsOneWidget);
      expect(find.text('seven'), findsNothing);
      api.cards.insert(0, _card('new'));
      ProviderScope.containerOf(
        tester.element(find.byType(RecentFlashcards)),
        listen: false,
      ).invalidate(flashcardLibraryProvider);
      await tester.pumpAndSettle();
      expect(find.text('new').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('login, retry and empty album lead to real destinations', (
    WidgetTester tester,
  ) async {
    final _Session session = _Session('');
    final _Api api = _Api(<FlashcardCard>[])..fail = true;
    final GoRouter router = await _show(tester, api, session: session);
    expect(api.requests, 0);
    await tester.tap(find.text('登录'));
    await tester.pumpAndSettle();
    expect(find.text('/login'), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();
    session.useToken('one');
    await tester.pumpAndSettle();
    api.fail = false;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.text('词袋 · leaf'), findsOneWidget);
    await tester.tap(find.text('查看词袋'));
    await tester.pumpAndSettle();
    expect(find.text('/words/flashcards'), findsOneWidget);
    expect(api.requests, 2);
  });

  testWidgets(
    'a late pool response from another account cannot repopulate the shelf',
    (WidgetTester tester) async {
      final _Session session = _Session('one');
      final Completer<List<PoolWord>> latePool = Completer<List<PoolWord>>();
      final _Api api = _Api(<FlashcardCard>[_card('old')])
        ..pending = latePool.future;
      final _Api other = _Api(<FlashcardCard>[_card('fresh')]);
      await _show(tester, api, session: session, second: other);
      expect(find.textContaining('old ·'), findsOneWidget);
      session.useToken('two');
      await tester.pumpAndSettle();
      latePool.complete(const <PoolWord>[PoolWord(id: 1, lemma: 'private')]);
      await tester.pumpAndSettle();
      expect(find.textContaining('old ·'), findsNothing);
      expect(find.textContaining('fresh ·'), findsOneWidget);
      expect(find.text('词袋 · leaf'), findsOneWidget);
      expect(find.textContaining('private'), findsNothing);
    },
  );
}
