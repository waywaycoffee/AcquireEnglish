import 'package:common_learn_english/features/word_guard/domain/word_guard_collectibles.dart';
import 'package:common_learn_english/features/word_guard/presentation/word_guard_collectibles_provider.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('宠物进化档位', () {
    test('默认档位是 1，战斗形态为 hatchling', () {
      const WordGuardCollectiblesState state = WordGuardCollectiblesState();
      expect(state.tierOf(WordGuardPetId.hamster), 1);
      expect(state.combatProfile.stage, WordGuardPetStage.hatchling);
    });

    test('档位 2 与 3 分别映射到 evolved / ultimate', () {
      const WordGuardCollectiblesState base = WordGuardCollectiblesState();
      final WordGuardCollectiblesState t2 = base.copyWith(
        petTiers: <String, int>{'hamster': 2},
      );
      expect(t2.combatProfile.stage, WordGuardPetStage.evolved);
      final WordGuardCollectiblesState t3 = base.copyWith(
        petTiers: <String, int>{'hamster': 3},
      );
      expect(t3.combatProfile.stage, WordGuardPetStage.ultimate);
      expect(t3.combatProfile.atk, greaterThan(t2.combatProfile.atk));
    });

    test('档位越界会被夹到 1–3', () {
      const WordGuardCollectiblesState state = WordGuardCollectiblesState();
      final WordGuardCollectiblesState high = state.copyWith(
        petTiers: <String, int>{'hamster': 9},
      );
      expect(high.tierOf(WordGuardPetId.hamster), 3);
    });

    test('序列化保留 petTiers', () {
      const WordGuardCollectiblesState state = WordGuardCollectiblesState();
      final WordGuardCollectiblesState evolved = state.copyWith(
        petTiers: <String, int>{'hamster': 2, 'catSnow': 3},
      );
      final WordGuardCollectiblesState restored =
          WordGuardCollectiblesState.fromJson(
            evolved.toJson().map(
              (String key, Object? value) =>
                  MapEntry<String, dynamic>(key, value),
            ),
          );
      expect(restored.tierOf(WordGuardPetId.hamster), 2);
      expect(restored.tierOf(WordGuardPetId.catSnow), 3);
    });

    test('进化花费随档位递增，满档为 0', () {
      expect(
        <int>[1, 2, 3].map(WordGuardCollectiblesNotifier.evolutionBoxCost),
        <int>[1, 3, 0],
      );
      expect(
        <int>[1, 2, 3].map(WordGuardCollectiblesNotifier.evolutionShardCost),
        <int>[20, 60, 0],
      );
    });
  });
}
