import 'dart:async';

import 'package:common_learn_english/features/authentication/presentation/account_storage.dart';
import 'package:common_learn_english/features/flashcards/flashcards_providers.dart';
import 'package:common_learn_english/features/flashcards/presentation/flashcard_collect_chip.dart';
import 'package:common_learn_english/features/shared/presentation/reward_presentations.dart';
import 'package:common_learn_english/features/shared/presentation/study_motion.dart';
import 'package:common_learn_english/features/word_guard/presentation/fx/reward_events.dart';
import 'package:common_learn_english/features/word_guard/presentation/fx/reward_toast_host.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/src/framework.dart' show Override;

Widget _app(Widget child, {bool quiet = false}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: quiet),
    child: Scaffold(body: Center(child: child)),
  ),
);

class _DeferredPool extends FlashcardPool {
  final List<Completer<bool>> requests = <Completer<bool>>[];
  @override
  FlashcardPoolState build() => const FlashcardPoolState();
  @override
  Future<bool> collect({
    required String lemma,
    String pos = '',
    String ipa = '',
    String gloss = '',
    String module = 'vocab',
    String refId = '',
  }) {
    final Completer<bool> call = Completer<bool>();
    requests.add(call);
    return call.future;
  }
}

void main() {
  testWidgets(
    'a late or rejected save never marks the next word as collected',
    (WidgetTester tester) async {
      final _DeferredPool pool = _DeferredPool();
      final ProviderContainer container = ProviderContainer(
        overrides: <Override>[flashcardPoolProvider.overrideWith(() => pool)],
      );
      addTearDown(container.dispose);
      Widget card(String word) => UncontrolledProviderScope(
        container: container,
        child: _app(FlashcardCollectChip(lemma: word)),
      );
      await tester.pumpWidget(card('park'));
      await tester.tap(find.text('收进词袋'));
      await tester.pump();
      await tester.pumpWidget(card('walk'));
      pool.requests.single.complete(true);
      await tester.pump();
      expect(find.text('park'), findsNothing);
      expect(find.text('已收进词袋'), findsNothing);
      await tester.tap(find.text('收进词袋'));
      pool.requests.last.complete(false);
      await tester.pump();
      expect(find.text('walk'), findsNothing);
      expect(find.text('已收进词袋'), findsNothing);
      await tester.tap(find.text('收进词袋'));
      pool.requests.last.complete(true);
      await tester.pump();
      await tester.pump();
      expect(find.text('已收进词袋'), findsOneWidget);
      expect(find.text('walk'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text('walk'), findsNothing);
    },
  );
  testWidgets('photo labels stagger once and stay visible across reordering', (
    WidgetTester tester,
  ) async {
    Widget labels(List<String> names) => Row(
      children: <Widget>[
        for (final (int i, String name) in names.indexed)
          LabelReveal(key: ValueKey<String>(name), index: i, child: Text(name)),
      ],
    );
    double opacity(String name) => tester
        .widget<Opacity>(
          find.descendant(
            of: find.byKey(ValueKey<String>(name)),
            matching: find.byType(Opacity),
          ),
        )
        .opacity;
    await tester.pumpWidget(_app(labels(<String>['book', 'ball'])));
    await tester.pump(const Duration(milliseconds: 32));
    expect(opacity('book'), greaterThan(opacity('ball')));
    await tester.pumpAndSettle();
    await tester.pumpWidget(_app(labels(<String>['ball', 'book'])));
    expect(opacity('book'), 1);
    expect(opacity('ball'), 1);
    await tester.pumpWidget(
      _app(labels(<String>['book', 'ball']), quiet: true),
    );
    expect(
      find.descendant(
        of: find.byType(LabelReveal),
        matching: find.byType(Opacity),
      ),
      findsNothing,
    );
  });
  for (final bool quiet in <bool>[false, true]) {
    testWidgets(
      'horizontal card gestures commit once, short or vertical drag cancels, quiet=$quiet',
      (WidgetTester tester) async {
        final List<int> steps = <int>[];
        await tester.pumpWidget(
          _app(
            StudySwipe(
              onSwipe: steps.add,
              child: const SizedBox(width: 320, height: 180),
            ),
            quiet: quiet,
          ),
        );
        final Finder card = find.byType(StudySwipe);
        await tester.timedDrag(
          card,
          const Offset(-36, 0),
          const Duration(milliseconds: 600),
        );
        await tester.pumpAndSettle();
        await tester.drag(card, const Offset(0, 110));
        await tester.pumpAndSettle();
        expect(steps, isEmpty);
        await tester.drag(card, const Offset(-124, 0));
        await tester.drag(card, const Offset(124, 0));
        await tester.pumpAndSettle();
        expect(steps, <int>[1, -1]);
      },
    );
    testWidgets(
      'page drag and chapter change keep one controller and live content, quiet=$quiet',
      (WidgetTester tester) async {
        final PageController controller = PageController();
        addTearDown(controller.dispose);
        Widget reader(int chapter) => _app(
          NovelShot(
            chapter: chapter,
            child: PageView.builder(
              controller: controller,
              itemCount: 2,
              itemBuilder: (BuildContext context, int i) => NovelPage(
                index: i,
                controller: controller,
                child: ListView(children: <Widget>[Text('page $i')]),
              ),
            ),
          ),
          quiet: quiet,
        );
        await tester.pumpWidget(reader(1));
        final Element before = tester.element(find.text('page 0'));
        controller.jumpTo(100);
        await tester.pump();
        expect(tester.element(find.text('page 0')), same(before));
        // Motion must not create a fullscreen alpha layer for ordinary drags.
        expect(
          find.descendant(
            of: find.byType(NovelPage),
            matching: find.byType(Opacity),
          ),
          findsNothing,
        );
        controller.jumpToPage(0);
        await tester.pumpWidget(reader(2));
        expect(controller.positions.length, 1);
        expect(tester.element(find.text('page 0')), same(before));
        expect(
          tester.getCenter(find.byType(PageView)).dx,
          quiet ? equals(400.0) : greaterThan(400.0),
        );
        await tester.pumpWidget(reader(1));
        await tester.pumpAndSettle();
        expect(tester.getCenter(find.byType(PageView)).dx, 400);
      },
    );
    testWidgets(
      'favorite trail is temporary and touch transparent, quiet=$quiet',
      (WidgetTester tester) async {
        int taps = 0;
        await tester.pumpWidget(
          _app(
            Builder(
              builder: (BuildContext context) => TextButton(
                onPressed: () {
                  if (++taps == 1) showFavoriteFlight(context, 'walk');
                },
                child: const Text('Save'),
              ),
            ),
            quiet: quiet,
          ),
        );
        await tester.tap(find.text('Save'));
        await tester.pump();
        expect(find.text('walk'), quiet ? findsNothing : findsOneWidget);
        await tester.tap(find.text('Save'));
        expect(taps, 2);
        await tester.pump(const Duration(milliseconds: 520));
        expect(
          find.byIcon(Icons.bookmark_added_rounded),
          quiet ? findsNothing : findsOneWidget,
        );
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.bookmark_added_rounded), findsNothing);
        expect(find.text('walk'), findsNothing);
      },
    );
  }
  testWidgets(
    'badge precedes ticket on a tie, failed presenter releases next item',
    (WidgetTester tester) async {
      final RewardPresentations queue = RewardPresentations();
      final List<String> log = <String>[];
      final Future<bool?> ticket = queue.present<bool>(() async {
        log.add('ticket');
        return true;
      });
      final Future<bool?> badge = queue.present<bool>(() async {
        log.add('badge');
        throw StateError('missing');
      }, badge: true);
      final Future<void> failed = expectLater(badge, throwsStateError);
      expect(queue.busy.value, isTrue);
      await tester.pump(const Duration(milliseconds: 60));
      await failed;
      expect(log, <String>['badge']);
      await tester.pump(const Duration(milliseconds: 320));
      expect(await ticket, isTrue);
      expect(log, <String>['badge', 'ticket']);
      await tester.pump(const Duration(milliseconds: 320));
      expect(queue.busy.value, isFalse);
    },
  );
  testWidgets(
    'lessons and currency wait for a dialog, then smaller reviews resume',
    (WidgetTester tester) async {
      final ProviderContainer c = ProviderContainer(
        overrides: <Override>[studyAccountProvider.overrideWithValue('test')],
      );
      addTearDown(c.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: const MaterialApp(
            home: Stack(children: <Widget>[RewardToastHost()]),
          ),
        ),
      );
      final Completer<bool> dialog = Completer<bool>();
      final Future<bool?> shown = c
          .read(rewardPresentationsProvider)
          .present<bool>(() => dialog.future);
      final RewardBus bus = c.read(rewardBusProvider);
      bus
        ..emit(
          const RewardEvent(
            kind: RewardKind.candy,
            amount: 7,
            source: 'review',
          ),
        )
        ..completeTask('课堂')
        ..completeTask('课堂');
      for (int i = 0; i < 2; i++) {
        bus.emit(
          const RewardEvent(
            kind: RewardKind.candy,
            amount: 1,
            source: 'lesson',
          ),
        );
      }
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 340));
      expect(find.text('课堂完成'), findsNothing);
      dialog.complete(true);
      await tester.pump();
      expect(await shown, isTrue);
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.text('课堂完成'), findsOneWidget);
      expect(find.text('糖果 +2'), findsOneWidget);
      expect(find.text('糖果 +7'), findsNothing);
      await tester.pump(const Duration(milliseconds: 2700));
      expect(find.text('糖果 +7'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1300));
      expect(find.text('糖果 +7'), findsNothing);
    },
  );
}
