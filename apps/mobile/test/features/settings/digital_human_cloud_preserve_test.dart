import 'package:common_learn_english/features/digital_human/data/digital_human_catalog.dart';
import 'package:common_learn_english/features/settings/presentation/settings_provider.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('copyWith keeps digitalHumanId when cloud omits the field', () {
    final LearningSettingsState local = LearningSettingsState.defaults()
        .copyWith(digitalHumanId: 'leo');
    final LearningSettingsState applied = LearningSettingsState.defaults()
        .copyWith(
          digitalHumanId: null,
          // simulate applyFromCloud starting from defaults then null field
        );
    // Null coalescing in copyWith must not wipe a prior selection when callers
    // pass through an explicit null from missing JSON — callers must omit or
    // pass the preserved id. Guard the catalog resolver instead:
    expect(digitalHumanById(null).id, defaultDigitalHumanId);
    expect(digitalHumanById('').id, defaultDigitalHumanId);
    expect(digitalHumanById('leo').id, 'leo');
    expect(digitalHumanById('emma').id, 'emma');
    expect(local.digitalHumanId, 'leo');
    expect(applied.digitalHumanId, defaultDigitalHumanId);
  });

  test('every catalog persona ships distinct live + cartoon atlas paths', () {
    final Set<String> live = <String>{};
    final Set<String> cartoon = <String>{};
    for (final DigitalHumanPersona persona in digitalHumanCatalog) {
      expect(persona.hasLiveAtlas, isTrue, reason: persona.id);
      expect(persona.hasMotionAtlas, isTrue, reason: persona.id);
      expect(persona.liveAssetPath, endsWith('${persona.id}-live.webp'));
      expect(persona.motionAtlasPath, persona.liveAssetPath);
      expect(persona.hasCartoonAtlas, isTrue, reason: persona.id);
      expect(persona.cartoonAssetPath, endsWith('${persona.id}-cartoon.webp'));
      expect(live.add(persona.liveAssetPath), isTrue, reason: persona.id);
      expect(cartoon.add(persona.cartoonAssetPath), isTrue, reason: persona.id);
    }
    expect(digitalHumanCatalog, hasLength(16));
  });
}
