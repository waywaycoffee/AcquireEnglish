import 'package:flutter_test/flutter_test.dart';
import '../../../lib/features/settings/presentation/settings_provider.dart';

void main() {
  test('local atlas is preferred', () {
    final LearningSettingsState settings = LearningSettingsState.defaults();
    expect(settings.cartoonDigitalHuman, isTrue);
    expect(settings.selectedDigitalHuman.hasLiveAtlas, isTrue);
    expect(settings.selectedDigitalHuman.hasMotionAtlas, isTrue);
    expect(
      settings.selectedDigitalHuman.motionAtlasPath,
      'assets/img/digital_human/mia-live.webp',
    );
    expect(
      settings.selectedDigitalHuman.cartoonAssetPath,
      'assets/img/digital_human/mia-cartoon.webp',
    );
  });
}
