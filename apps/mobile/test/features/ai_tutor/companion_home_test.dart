import 'package:common_learn_english/features/ai_tutor/presentation/ai_tutor_screen.dart';
import 'package:common_learn_english/router/fade_extension.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('fade preserves a route with a custom page builder', () {
    final route = GoRoute(
      path: '/ai-tutor',
      pageBuilder: (context, state) =>
          const MaterialPage<void>(child: AiTutorScreen()),
    );
    expect(route.fade(), same(route));
  });
  testWidgets('Companion opens on phone without selected material', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: AiTutorScreen())),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('伴读'), findsWidgets);
  });
}
