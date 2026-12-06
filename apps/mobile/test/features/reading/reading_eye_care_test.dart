import 'package:common_learn_english/features/reading/domain/reading_eye_care.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('eye care stays off until the learner turns it on', () {
    expect(readingEyeCareEnabled(null), isFalse);
    expect(readingEyeCareEnabled(''), isFalse);
    expect(readingEyeCareEnabled('0'), isFalse);
    expect(readingSurfaceTheme(false), 'day');
    expect(readingEyeCareButtonLabel(false), '护眼模式：关');
  });

  test('turning eye care on survives a reload and turns back off', () {
    const bool opened = true;
    final String stored = readingEyeCareStorageValue(opened);
    expect(stored, '1');
    expect(readingEyeCareEnabled(stored), isTrue);
    expect(readingSurfaceTheme(true), 'eye-care');
    expect(readingEyeCareButtonLabel(true), '护眼模式：开');

    final String cleared = readingEyeCareStorageValue(false);
    expect(readingEyeCareEnabled(cleared), isFalse);
    expect(readingSurfaceTheme(false), 'day');
  });

  test('switch hints stay a single line', () {
    expect(kReadingEyeCareOnHint, '已切到暖色阅读，下次打开仍会保持');
    expect(kReadingEyeCareOffHint, '已恢复日间阅读');
    expect(kReadingEyeCareOnHint.contains('\n'), isFalse);
    expect(kReadingEyeCareOffHint.contains('\n'), isFalse);
  });
}
