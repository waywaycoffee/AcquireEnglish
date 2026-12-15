import 'package:common_learn_english/features/digital_human/presentation/oral_teacher_selector.dart';
import 'package:common_learn_english/features/navigation/presentation/navigation_destination.dart';
import 'package:common_learn_english/features/settings/presentation/settings_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Settings extends LearningSettingsNotifier {
  @override
  LearningSettingsState build() =>
      LearningSettingsState.defaults().copyWith(digitalHumanId: 'mia');

  @override
  void setDigitalHumanId(String value) {
    state = state.copyWith(digitalHumanId: value);
  }
}

void main() {
  testWidgets('说说 lets learners select a teacher inline and in the full list', (
    tester,
  ) async {
    expect(AppNavDestination.oralCoach.shellLabel, '说说');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [learningSettingsProvider.overrideWith(_Settings.new)],
        child: const MaterialApp(
          home: Scaffold(
            body: SizedBox(width: 360, child: OralTeacherSelector()),
          ),
        ),
      ),
    );
    expect(find.text('我的外教 · Mia'), findsOneWidget);
    await tester.tap(find.text('Leo'));
    await tester.pumpAndSettle();
    expect(find.text('我的外教 · Leo'), findsOneWidget);
    await tester.tap(find.textContaining('选择数字人'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mia').last);
    await tester.pumpAndSettle();
    expect(find.text('我的外教 · Mia'), findsOneWidget);
  });
}
