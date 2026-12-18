import 'package:common_learn_english/features/ai_tutor/presentation/ai_tutor_photo_chat_screen.dart';
import 'package:common_learn_english/features/digital_human/presentation/oral_hub_screen.dart';
import 'package:common_learn_english/features/shared/presentation/pad/pencil_hub.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final Brightness brightness in Brightness.values) {
    testWidgets('photo chat and tutor on first screen $brightness', (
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
            path: '/ai-tutor/photo',
            builder: (_, _) => const AiTutorPhotoChatScreen(),
          ),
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
      final Finder hero = find.byType(PencilHero);
      expect(find.text('见物能聊'), findsOneWidget);
      expect(tester.getTopLeft(hero).dy, lessThan(160));
      expect(
        tester.getBottomLeft(hero).dy,
        lessThan(tester.getTopLeft(find.text('每日精品私教课')).dy),
      );
      for (final String label in <String>['见物能聊', '拍照开聊']) {
        final Finder entry = find.descendant(
          of: hero,
          matching: find.text(label),
        );
        expect(entry.hitTestable(), findsOneWidget);
        await tester.tap(entry);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        await tester.pump();
        final Finder photo = find.byType(AiTutorPhotoChatScreen);
        expect(photo, findsOneWidget);
        expect(
          find.descendant(of: photo, matching: find.text('见物能聊')),
          findsOneWidget,
        );
        expect(find.text('打开相机拍照').hitTestable(), findsOneWidget);
        expect(find.text('从相册导入').hitTestable(), findsOneWidget);
        await tester.tap(
          find.descendant(of: photo, matching: find.byType(BackButton)),
        );
        await tester.pumpAndSettle();
      }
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
      final Finder daily = find.text('查看今日课程');
      expect(daily.hitTestable(), findsOneWidget);
      await tester.tap(daily);
      await tester.pumpAndSettle();
      expect(find.text('开始上课'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
