import 'package:common_learn_english/features/word_guard/presentation/fx/mochu_media.dart';
import 'package:common_learn_english/features/word_guard/presentation/pet_companion.dart';
import 'package:common_learn_english/features/word_guard/presentation/wg_hall_screen.dart';
import 'package:common_learn_english/features/word_guard/presentation/word_guard_collectibles_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'forest_learning_test.dart' show scope;

void main() {
  testWidgets(
    'five learning and profile doors cycle the equipped pet and respect reduced motion',
    (tester) async {
      final container = scope();
      addTearDown(container.dispose);
      final pet = container
          .read(wordGuardCollectiblesProvider)
          .equippedPet
          .name;
      Widget page({bool quiet = false}) => UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: quiet),
            child: Scaffold(
              body: Column(
                children: [
                  for (final motion in DoorPetMotion.values) DoorPet(motion),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpWidget(page());
      expect(find.byType(ForestPortrait), findsNWidgets(5));
      for (final motion in DoorPetMotion.values) {
        final button = find.byKey(ValueKey('door-pet-${motion.name}'));
        final portrait = find.descendant(
          of: button,
          matching: find.byType(ForestPortrait),
        );
        for (final action in motion.clips) {
          final expected = action.isEmpty ? pet : '${pet}_$action';
          expect(tester.widget<ForestPortrait>(portrait).id, expected);
          expect(ForestFilm.catalog, contains(expected));
          await tester.tap(button);
          await tester.pump();
        }
      }
      await tester.pumpWidget(page(quiet: true));
      expect(find.byType(ForestPortrait), findsNothing);
      expect(find.byType(Image), findsNWidgets(5));
      container.read(petCompanionEnabledProvider.notifier).set(false);
      await tester.pump();
      expect(find.byType(Image), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('compact play door exposes all four pet actions', (tester) async {
    final container = scope();
    addTearDown(container.dispose);
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: WgHallScreen()),
      ),
    );
    final portrait = find.descendant(
      of: find.byKey(const ValueKey('door-pet-play')),
      matching: find.byType(ForestPortrait),
    );
    for (final action in {
      '逗它玩': 'love',
      '进食': 'eat',
      '让它休息': 'sleep',
      '攻击': 'attack',
    }.entries) {
      final chip = find.text(action.key);
      await tester.ensureVisible(chip);
      await tester.tap(chip);
      await tester.pump();
      expect(
        tester.widget<ForestPortrait>(portrait).id,
        endsWith('_${action.value}'),
      );
    }
    await tester.pumpWidget(const SizedBox());
  });
}
