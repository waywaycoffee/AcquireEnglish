import 'package:common_learn_english/features/navigation/presentation/app_nav_rail.dart';
import 'package:common_learn_english/features/navigation/presentation/navigation_destination.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('sidebar rail order matches product IA', () {
    expect(
      AppNavDestination.sidebarRailDestinations.map(
        (AppNavDestination d) => d.label,
      ),
      <String>[
        '学习',
        '视频',
        '口语',
        '阅读',
        '背词',
        '语法',
        '私教',
        '漫剧',
        '绘本',
        '教材',
        '应试',
        '游戏',
        '社区',
        '成长',
      ],
    );
    expect(
      AppNavDestination.sidebarRailDestinations
          .contains(AppNavDestination.phrases),
      isFalse,
    );
    expect(AppNavDestination.phrases.showInNav, isFalse);
    expect(
      AppNavDestination.sidebarRailDestinations
          .contains(AppNavDestination.growth),
      isTrue,
    );
    expect(
      AppNavDestination.sidebarRailDestinations
          .contains(AppNavDestination.grammar),
      isTrue,
    );
    expect(AppNavDestination.grammar.showInNav, isTrue);
    expect(AppNavDestination.settings.label, '我的');
    expect(AppNavDestination.reading.title, '阅读');
    expect(AppNavDestination.library.label, '视频');
    expect(AppNavDestination.oralCoach.showInNav, isTrue);
    expect(
      AppNavDestination.sidebarRailDestinations
          .contains(AppNavDestination.oralCoach),
      isTrue,
    );
    expect(AppNavDestination.oralCoach.route, '/oral');
    expect(AppNavDestination.discover.showInNav, isTrue);
    expect(AppNavDestination.discover.showInBottomNav, isFalse);
    expect(AppNavDestination.battle.showInNav, isTrue);
    expect(
      AppNavDestination.sidebarRailDestinations
          .contains(AppNavDestination.battle),
      isTrue,
    );
    expect(AppNavDestination.exam.showInNav, isTrue);
    expect(
      AppNavDestination.sidebarRailDestinations
          .contains(AppNavDestination.exam),
      isTrue,
    );
    expect(AppNavDestination.homeRecommend.showInNav, isFalse);
    expect(AppNavDestination.homeConfig.showInNav, isFalse);
    expect(AppNavDestination.aiTutor.showInNav, isFalse);
    expect(
      AppNavDestination.sidebarRailDestinations
          .contains(AppNavDestination.aiTutor),
      isFalse,
    );
    expect(AppNavDestination.aiTutor.route, '/ai-tutor');
    expect(AppNavDestination.privateTutor.showInNav, isTrue);
    expect(
      AppNavDestination.sidebarRailDestinations
          .contains(AppNavDestination.privateTutor),
      isTrue,
    );
  });

  testWidgets('phone icon rail shows primary entries without bottom bar', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppNavRail(current: AppNavDestination.home),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(AppNavRail), findsOneWidget);
    expect(find.byType(BottomNavigationBar), findsNothing);
    expect(find.text('学习'), findsOneWidget);
    expect(find.text('视频'), findsOneWidget);
    expect(find.text('口语'), findsOneWidget);
    expect(find.text('阅读'), findsOneWidget);
    expect(find.text('语法'), findsOneWidget);
    expect(find.text('绘本'), findsOneWidget);
    expect(find.text('应试'), findsOneWidget);
    expect(find.text('社区'), findsOneWidget);
    expect(find.text('我的'), findsOneWidget);
  });
}
