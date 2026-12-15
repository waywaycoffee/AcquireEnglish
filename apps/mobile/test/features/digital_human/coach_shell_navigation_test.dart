import 'package:common_learn_english/features/digital_human/presentation/oral_session_flow.dart';
import 'package:common_learn_english/features/shared/presentation/coach_overlay_gate.dart';
import 'package:common_learn_english/features/shared/presentation/secondary_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  testWidgets('open and pop an oral lesson inside the tab navigator twice', (
    WidgetTester tester,
  ) async {
    final GoRouter router = GoRouter(
      initialLocation: '/oral',
      routes: <RouteBase>[
        StatefulShellRoute.indexedStack(
          builder:
              (
                BuildContext context,
                GoRouterState state,
                StatefulNavigationShell shell,
              ) => Scaffold(body: shell),
          branches: <StatefulShellBranch>[
            StatefulShellBranch(
              routes: <RouteBase>[
                GoRoute(
                  path: '/oral',
                  builder: (BuildContext context, GoRouterState state) =>
                      TextButton(
                        onPressed: () => openOralSession(
                          context,
                          const OralSessionRequest(title: '跟她说'),
                        ),
                        child: Text(currentRoutePath(context) ?? 'no path'),
                      ),
                ),
              ],
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp.router(
          routerConfig: router,
          builder: (BuildContext context, Widget? child) => Stack(
            fit: StackFit.expand,
            children: <Widget>[
              child!,
              const CoachOverlayGate(
                child: IgnorePointer(child: Text('floating')),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (int i = 0; i < 2; i++) {
      expect(find.text('floating'), findsOneWidget);
      await tester.tap(find.text('/oral'));
      await tester.pumpAndSettle();
      expect(find.byType(OralSessionPrepPage), findsOneWidget);
      expect(find.text('floating'), findsNothing);
      expect(
        currentRoutePath(tester.element(find.byType(OralSessionPrepPage))),
        isNull,
      );
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('/oral'), findsOneWidget);
      expect(find.text('floating'), findsOneWidget);
    }
  });

  testWidgets(
    'hidden tabs do not block shortcuts and overlapping lessons keep them hidden',
    (WidgetTester tester) async {
      Future<void> show({required bool tabActive, bool sheet = false}) async {
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Stack(
              children: <Widget>[
                TickerMode(
                  enabled: tabActive,
                  child: const CoachSurface(child: SizedBox()),
                ),
                const CoachOverlayGate(child: Text('floating')),
                if (sheet) const CoachSurface(child: SizedBox()),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await show(tabActive: false);
      expect(find.text('floating'), findsOneWidget);
      await show(tabActive: true, sheet: true);
      expect(find.text('floating'), findsNothing);
      await show(tabActive: false, sheet: true);
      expect(find.text('floating'), findsNothing);
      await show(tabActive: false);
      expect(find.text('floating'), findsOneWidget);
    },
  );
}
