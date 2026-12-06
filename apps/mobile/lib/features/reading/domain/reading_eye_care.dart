/// Reading-page eye-care preference. Stored in the Hive `prefs` box.
/// System dark mode is never applied; day is the default until the learner opts in.
const String kReadingEyeCareKey = 'reading_eye_care_v1';

const String kReadingEyeCareOnHint = '已切到暖色阅读，下次打开仍会保持';
const String kReadingEyeCareOffHint = '已恢复日间阅读';

bool readingEyeCareEnabled(String? raw) => raw == '1';

String readingEyeCareStorageValue(bool enabled) => enabled ? '1' : '0';

/// Mount token for the reading surface. `eye-care` is warm and dimmer than day.
String readingSurfaceTheme(bool eyeCare) => eyeCare ? 'eye-care' : 'day';

String readingEyeCareButtonLabel(bool enabled) => enabled ? '护眼模式：开' : '护眼模式：关';
