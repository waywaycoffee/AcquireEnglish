import 'package:common_learn_english/features/digital_human/presentation/oral_session_flow.dart';
import 'package:common_learn_english/features/shared/presentation/secondary_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  testWidgets('open and pop an oral lesson inside the tab navigator twice', (
    tester,
  ) async {
    final router = GoRouter(
      initialLocation: '/oral',
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (context, state, shell) => Scaffold(body: shell),
          branches: [
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/oral',
                  builder: (context, state) => TextButton(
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
      ProviderScope(child: MaterialApp.router(routerConfig: router)),
    );
    await tester.pumpAndSettle();
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.text('/oral'));
      await tester.pumpAndSettle();
      expect(find.byType(OralSessionPrepPage), findsOneWidget);
      expect(
        currentRoutePath(tester.element(find.byType(OralSessionPrepPage))),
        isNull,
      );
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('/oral'), findsOneWidget);
    }
  });
}
