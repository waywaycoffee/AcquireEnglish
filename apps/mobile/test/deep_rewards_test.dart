import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:common_learn_english/features/shared/presentation/prize_burst.dart';
import 'package:common_learn_english/features/shared/presentation/learning_palette.dart';
import 'package:common_learn_english/features/shared/presentation/pad/app_design_tokens.dart';
import 'package:common_learn_english/features/growth/presentation/medal_art.dart';
import 'package:common_learn_english/features/growth/domain/growth_badge_catalog.dart';

void main() {
  testWidgets(
    'six local medals decode and every existing achievement maps to an asset',
    (tester) async {
      for (int i = 0; i < 6; i++) {
        final data = await rootBundle.load('assets/img/ae_medal_$i.webp');
        expect(data.lengthInBytes, greaterThan(1000));
        await tester.pumpWidget(
          MaterialApp(home: Image.asset('assets/img/ae_medal_$i.webp')),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
      for (final d in kGrowthBadgeCatalog) {
        expect(medalIndex(d.id), inInclusiveRange(0, 5));
      }
    },
  );
  testWidgets('prize finishes and reduced motion keeps a static result', (
    tester,
  ) async {
    for (final quiet in [false, true]) {
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(disableAnimations: quiet),
          child: PrizeBurst(
            key: ValueKey(quiet),
            child: const SizedBox.square(dimension: 72),
          ),
        ),
      );
      expect(
        find.byType(TweenAnimationBuilder<double>),
        quiet ? findsNothing : findsOneWidget,
      );
      await tester.pumpAndSettle();
      expect(tester.hasRunningAnimations, isFalse);
    }
  });
  test('day and night text contrast', () {
    final initial = AppDesignTokens.brightness;
    addTearDown(() => AppDesignTokens.brightness = initial);
    for (final b in Brightness.values) {
      AppDesignTokens.brightness = b;
      for (final pair in [
        (LearningPalette.muted, LearningPalette.panel),
        (LearningPalette.ink, LearningPalette.canvas),
        (LearningPalette.accent, LearningPalette.soft),
        (LearningPalette.onAction, LearningPalette.accent),
      ]) {
        final v = [pair.$1.computeLuminance(), pair.$2.computeLuminance()]
          ..sort();
        expect((v.last + .05) / (v.first + .05), greaterThanOrEqualTo(4.5));
      }
    }
  });
}
