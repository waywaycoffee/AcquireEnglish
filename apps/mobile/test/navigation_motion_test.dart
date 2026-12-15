import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:common_learn_english/features/shared/presentation/global_back_bubble.dart';
import 'package:common_learn_english/features/shared/presentation/card_motion.dart';
import 'package:common_learn_english/features/shared/presentation/pad/app_design_tokens.dart';
import 'package:common_learn_english/features/grammar/presentation/grammar_theme.dart';
import 'package:common_learn_english/features/review_hub/presentation/review_recall_theme.dart';
import 'package:common_learn_english/features/ear_grind/presentation/ear_polish_theme.dart';

void main() {
  testWidgets(
    'top back across four pages, preserve stack and respect modal sheets',
    (tester) async {
      final probe = RouteStackProbe();
      final router = GoRouter(
        initialLocation: '/home',
        observers: [probe],
        routes: [
          for (final path in ['/home', '/two', '/three', '/four'])
            GoRoute(
              path: path,
              builder: (_, state) => Scaffold(
                appBar: path == '/three' ? AppBar() : null,
                body: Text(path),
              ),
            ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MaterialApp.router(
          routerConfig: router,
          builder: (_, child) =>
              GlobalBackBubble(router: router, probe: probe, child: child!),
        ),
      );
      await tester.pumpAndSettle();
      final back = find.byKey(const Key('global-top-back'));
      expect(back, findsNothing);
      router.push('/two');
      await tester.pumpAndSettle();
      expect(back, findsOneWidget);
      router.push('/three');
      await tester.pumpAndSettle();
      expect(find.byType(BackButton), findsOneWidget);
      expect(back, findsNothing);
      router.push('/four');
      await tester.pumpAndSettle();
      expect(back, findsOneWidget);
      expect(tester.getTopLeft(back).dy, lessThan(60));
      showDialog<void>(
        context: tester.element(find.text('/four')),
        builder: (_) => const AlertDialog(title: Text('Dialog')),
      );
      await tester.pumpAndSettle();
      expect(back, findsNothing);
      router.pop();
      await tester.pumpAndSettle();
      await tester.tap(back);
      await tester.pumpAndSettle();
      expect(find.text('/three'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('/two'), findsOneWidget);
      await tester.tap(back);
      await tester.pumpAndSettle();
      expect(find.text('/home'), findsOneWidget);
    },
  );
  testWidgets(
    'card replaces old content immediately and respects reduced motion',
    (tester) async {
      Widget card(int index, bool reduced) => MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: CardMotion(identity: index, child: Text('card $index')),
        ),
      );
      await tester.pumpWidget(card(1, false));
      await tester.pumpWidget(card(2, false));
      expect(find.text('card 1'), findsNothing);
      await tester.pumpWidget(card(3, true));
      expect(tester.widget<Opacity>(find.byType(Opacity)).opacity, 1);
    },
  );
  test('learning pages use readable light and dark foregrounds', () {
    final old = AppDesignTokens.brightness;
    addTearDown(() => AppDesignTokens.brightness = old);
    for (final mode in Brightness.values) {
      AppDesignTokens.brightness = mode;
      for (final (bg, text) in [
        (GrammarTheme.bg, GrammarTheme.textPrimary),
        (EarPolishTheme.card, EarPolishTheme.textSecondary),
        (ReviewRecallTheme.card, ReviewRecallTheme.textPrimary),
      ]) {
        final a = bg.computeLuminance() + .05,
            b = text.computeLuminance() + .05;
        expect(mode == Brightness.light ? a / b : b / a, greaterThan(4.5));
      }
    }
  });
}
