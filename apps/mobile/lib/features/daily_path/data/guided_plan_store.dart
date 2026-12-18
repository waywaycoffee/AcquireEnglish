import 'package:shared_preferences/shared_preferences.dart';

import '../domain/guided_plan.dart';

/// Keep independent tracks (for example reading and school exams) on one device.
class GuidedPlanStore {
  GuidedPlanStore(this.prefs, {required String account, required String track})
    : key =
          'guided.v1.${Uri.encodeComponent(track)}:${Uri.encodeComponent(account)}';
  final SharedPreferences prefs;
  final String key;

  GuidedPlan read() => GuidedPlan.read(prefs.getString(key), DateTime.now());
  Future<bool> save(GuidedPlan plan) async {
    try {
      return await prefs.setString(key, plan.encode());
    } catch (_) {
      return false;
    }
  }
}
