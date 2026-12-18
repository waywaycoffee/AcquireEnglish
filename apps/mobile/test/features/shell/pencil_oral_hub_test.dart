import 'package:common_learn_english/features/digital_human/presentation/oral_hub_screen.dart';
import 'package:common_learn_english/features/shared/presentation/pad/pencil_hub.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final Brightness brightness in Brightness.values) {
    testWidgets('private tutor opens from the first viewport in $brightness', (
      WidgetTester tester,
    ) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final GoRouter router = GoRouter(
        routes: <RouteBase>[
          GoRoute(path: '/', builder: (_, _) => const OralHubScreen()),
          GoRoute(
            path: '/private-tutor',
            builder: (_, _) => const Scaffold(body: Text('私教 · 口语课')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp.router(
            routerConfig: router,
            theme: ThemeData(brightness: brightness),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 350));
      final Finder grid = find.byType(PencilGrid).first;
      final Finder tutor = find.descendant(
        of: grid,
        matching: find.text('私教课'),
      );
      expect(tutor.hitTestable(), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('口语练习')).dy,
        lessThan(tester.getTopLeft(tutor).dy),
      );
      expect(tester.getBottomLeft(tutor).dy, lessThan(750));
      await tester.tap(tutor);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.text('私教 · 口语课'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      final Finder daily = find.text('每日精品私教课');
      await tester.scrollUntilVisible(
        daily,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(daily);
      await tester.pumpAndSettle();
      expect(find.text('开始上课'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
