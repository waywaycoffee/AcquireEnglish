import 'package:common_learn_english/features/authentication/presentation/account_storage.dart';
import 'package:common_learn_english/features/word_guard/domain/forest_team.dart';
import 'package:common_learn_english/features/word_guard/domain/word_guard_collectibles.dart';
import 'package:common_learn_english/features/word_guard/domain/word_guard_stages.dart';
import 'package:common_learn_english/features/word_guard/presentation/fx/mochu_media.dart';
import 'package:common_learn_english/features/word_guard/presentation/word_guard_collectibles_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('special monster portraits are bundled and animated sheets stay remote', () async {
    expect(specialArt.keys, containsAll(['moth', 'split', 'heal']));
    for (final id in specialArt.values) {
      final data = await rootBundle.load('assets/word_guard/mob_$id.webp');
      expect(String.fromCharCodes(data.buffer.asUint8List(8, 4)), 'WEBP');
      expect(ForestMedia.uri('$id.webp').queryParameters['rel'],
          'misc/forest/special-v1/$id.webp');
    }
  });
  test('five slots enforce unlocks, exclude lead and deduplicate clones', () {
    const empty = WordGuardCollectiblesState();
    expect(forestWings(empty, [null, WordGuardPetId.ember]), isEmpty);
    final state = empty.copyWith(
      unlockedPets: {for (final p in WordGuardPetId.values) p.name},
      clearedStageIds: {
        'stage_15',
        for (final s in kWordGuardStages) '${s.key}@hard',
      },
    );
    expect(state.canSurvive, isFalse);
    expect(forestWings(state, null), hasLength(4));
    expect(forestWings(state, [null, null, state.equippedPet]), [null]);
    expect(
      state
          .copyWith(clearedStageIds: {for (final s in kWordGuardStages) s.key})
          .canSurvive,
      isTrue,
    );
  });
  test(
    'all six monsters rotate with existing fallback art and films',
    () async {
      final kinds = {
        for (int w = 1; w <= 20; w++) ...forestPool(stageOf(30)!, w),
      };
      expect(kinds, forestEnemies.keys.toSet());
      for (final id in kinds) {
        expect(ForestFilm.all.any((film) => film.id == id), isTrue);
        expect(
          (await rootBundle.load(forestEnemies[id]!.$2)).lengthInBytes,
          greaterThan(0),
        );
      }
    },
  );
  test('scaling retains upgrade benefit and keeps growing beyond wave 30', () {
    double hp(int atk, int wave, bool endless) => forestHp(
      attack: atk,
      wings: 4,
      wave: wave,
      stage: 11,
      endless: endless,
    );
    for (final endless in [true, false]) {
      expect(hp(150, 3, endless), greaterThan(hp(100, 3, endless)));
      expect(hp(150, 3, endless), lessThan(1.5 * hp(100, 3, endless)));
    }
    expect(hp(100, 31, true), greaterThan(hp(100, 30, true)));
  });
  test(
    'only daily improvements earn rewards and survive save reload',
    () async {
      final scope = ProviderContainer(
        overrides: [studyAccountProvider.overrideWithValue('test')],
      );
      addTearDown(scope.dispose);
      final notifier = scope.read(wordGuardCollectiblesProvider.notifier);
      await notifier.recordEndless(5);
      await notifier.recordEndless(4);
      await notifier.recordEndless(7);
      final bag = WordGuardCollectiblesState.fromJson(
        scope.read(wordGuardCollectiblesProvider).toJson(),
      );
      expect(bag.bestOn(DateTime.now()), 7);
      expect(bag.bestOn(DateTime.now().add(const Duration(days: 1))), 0);
      expect(bag.boxes, 1);
      expect(bag.candy, 14);
      expect(bag.clearedStageIds, isEmpty);
    },
  );
}
