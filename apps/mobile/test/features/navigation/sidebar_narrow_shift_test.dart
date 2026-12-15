import 'package:common_learn_english/features/navigation/presentation/collapsible_sidebar_layout.dart';
import 'package:common_learn_english/features/navigation/presentation/sidebar_collapsed_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 记录内容列拿到的可用宽度：窄屏走绘制期位移时它不该变，
/// 宽屏走让位排版时它应该减去侧栏宽度。
class _ContentProbe extends StatelessWidget {
  const _ContentProbe({required this.onLayout});

  final ValueChanged<double> onLayout;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        onLayout(constraints.maxWidth);
        return const Align(
          alignment: Alignment.topLeft,
          child: SizedBox(key: Key('probe'), width: 10, height: 10),
        );
      },
    );
  }
}

Future<({List<double> widths, ProviderContainer container})> _pump(
  WidgetTester tester, {
  required double extent,
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(400, 800);
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues(<String, Object>{});

  final ProviderContainer container = ProviderContainer();
  addTearDown(container.dispose);
  final List<double> widths = <double>[];
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MediaQuery(
        data: const MediaQueryData(
          size: Size(400, 800),
          disableAnimations: true,
        ),
        child: MaterialApp(
          home: Scaffold(
            body: CollapsibleSidebarLayout(
              sidebarExtent: extent,
              sidebar: SizedBox(width: extent, child: const Text('sidebar')),
              content: _ContentProbe(onLayout: widths.add),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (widths: widths, container: container);
}

Future<void> _toggle(WidgetTester tester, ProviderContainer container) async {
  await container.read(sidebarCollapsedProvider.notifier).toggle();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('窄屏（72dp 导航条）展开只做绘制位移，内容宽度不变', (
    WidgetTester tester,
  ) async {
    final ({List<double> widths, ProviderContainer container}) pumped =
        await _pump(tester, extent: 72);
    final List<double> widths = pumped.widths;

    // 初始是展开态：内容仍按整屏宽度排版，只是被整体右移。
    expect(widths.last, 400);
    expect(tester.getTopLeft(find.byKey(const Key('probe'))).dx, 72);

    await tester.longPress(find.text('sidebar'));
    await tester.pumpAndSettle();
    expect(find.text('sidebar'), findsNothing);
    expect(widths.last, 400);
    expect(tester.getTopLeft(find.byKey(const Key('probe'))).dx, 0);

    await _toggle(tester, pumped.container);
    expect(find.text('sidebar'), findsOneWidget);
    // 展开过程中没有出现"宽度变小"的排版，最大宽度始终是一屏。
    expect(widths.every((double w) => w == 400), isTrue);
    expect(tester.getTopLeft(find.byKey(const Key('probe'))).dx, 72);
  });

  testWidgets('宽屏（220dp 侧栏）仍让位排版，内容宽度随侧栏收放变化', (
    WidgetTester tester,
  ) async {
    final ({List<double> widths, ProviderContainer container}) pumped =
        await _pump(tester, extent: 220);
    final List<double> widths = pumped.widths;

    // 让位排版的左上角落点也是 220（Padding 把内容挤到侧栏右侧），
    // 和窄屏的位移在视觉上位置一致，区别只在内容宽度有没有被压小。
    expect(widths.last, 180);
    expect(tester.getTopLeft(find.byKey(const Key('probe'))).dx, 220);

    await tester.longPress(find.text('sidebar'));
    await tester.pumpAndSettle();
    expect(widths.last, 400);
    expect(tester.getTopLeft(find.byKey(const Key('probe'))).dx, 0);
  });

  testWidgets('72dp 与 220dp 的展开态视觉位置都等于侧栏宽度', (
    WidgetTester tester,
  ) async {
    // 窄屏：位移不等于排版，但内容左上角仍应落在侧栏右边缘。
    final ({List<double> widths, ProviderContainer container}) pumped =
        await _pump(tester, extent: 72);
    await tester.longPress(find.text('sidebar'));
    await tester.pumpAndSettle();
    await _toggle(tester, pumped.container);
    expect(tester.getTopLeft(find.byKey(const Key('probe'))).dx, 72);
    expect(tester.getTopRight(find.text('sidebar')).dx, 72);
  });
}