import 'package:hive_ce/hive.dart';

abstract final class RewardPreferences {
  static const _sound = 'ae.rewardSound.v1';
  static const _motion = 'ae.reduceGameMotion.v1';
  static bool _read(String key) =>
      Hive.isBoxOpen('prefs') && Hive.box<String>('prefs').get(key) == '1';
  static bool get enabled => !_read(_sound);
  static bool get reduced => _read(_motion);
  static Future<void> sound(bool enabled) =>
      Hive.box<String>('prefs').put(_sound, enabled ? '0' : '1');
  static Future<void> motion(bool reduced) =>
      Hive.box<String>('prefs').put(_motion, reduced ? '1' : '0');
}
