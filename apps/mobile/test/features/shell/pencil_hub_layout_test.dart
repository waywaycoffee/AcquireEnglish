import 'package:common_learn_english/features/digital_human/presentation/oral_hub_screen.dart';
import 'package:common_learn_english/features/shared/presentation/pad/pencil_hub.dart';
import 'package:common_learn_english/features/shell/presentation/door_screens.dart';
import 'package:common_learn_english/features/shell/presentation/study_hub_screen.dart';
import 'package:common_learn_english/features/shell/presentation/watch_feed_screen.dart';
import 'package:common_learn_english/features/word_guard/presentation/pet_companion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final Widget page in const <Widget>[
    WatchFeedScreen(),
    ReadDoorScreen(),
    OralHubScreen(),
    StudyHubScreen(),
    PlayDoorScreen(),
    MineDoorScreen(),
  ]) {
    for (final Brightness brightness in Brightness.values) {
      testWidgets(
        '${page.runtimeType} ${brightness.name} Pencil hero renders',
        (WidgetTester tester) async {
          SharedPreferences.setMockInitialValues(<String, Object>{});
          tester.view.physicalSize = const Size(390, 844);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          await tester.pumpWidget(
            ProviderScope(
              child: MaterialApp(
                theme: ThemeData(brightness: brightness),
                home: page,
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 350));
          final Finder hero = find.byType(PencilHero).hitTestable();
          expect(hero, findsOneWidget);
          final Finder pet = find.descendant(
            of: hero,
            matching: find.byType(DoorPet),
          );
          final Finder action = find.descendant(
            of: hero,
            matching: find.byType(FilledButton),
          );
          expect(pet, findsOneWidget);
          expect(tester.getSize(pet).width, greaterThanOrEqualTo(104));
          expect(tester.getRect(pet).overlaps(tester.getRect(action)), isFalse);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(seconds: 1));
        },
      );
    }
  }
}
