import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce/hive.dart';

import '../domain/oral_plan.dart';

const String kOralPlanKey = 'oral_plan_v1';

/// This device's one-week speaking plan.
///
/// Stored in the same `prefs` box as the rest of the local settings, so it
/// survives restarts and never leaves the phone.
class OralPlanNotifier extends Notifier<OralPlan?> {
  @override
  OralPlan? build() {
    if (!Hive.isBoxOpen('prefs')) return null;
    return OralPlan.tryDecode(Hive.box<String>('prefs').get(kOralPlanKey));
  }

  Future<OralPlan> create({required String goalId, required String level}) async {
    final OralPlan plan = buildOralPlan(goalId: goalId, level: level);
    await _persist(plan);
    return plan;
  }

  Future<void> markStep(int dayIndex, int step) async {
    final OralPlan? plan = state;
    if (plan == null) return;
    OralPlanDay? day;
    for (final OralPlanDay candidate in plan.days) {
      if (candidate.index == dayIndex) {
        day = candidate;
        break;
      }
    }
    if (day == null || day.doneSteps.contains(step)) return;
    await _persist(plan.withDay(day.markDone(step)));
  }

  Future<void> clear() async {
    state = null;
    if (Hive.isBoxOpen('prefs')) {
      await Hive.box<String>('prefs').delete(kOralPlanKey);
    }
  }

  Future<void> _persist(OralPlan plan) async {
    state = plan;
    if (!Hive.isBoxOpen('prefs')) return;
    await Hive.box<String>('prefs').put(kOralPlanKey, plan.encode());
  }
}

final NotifierProvider<OralPlanNotifier, OralPlan?> oralPlanProvider =
    NotifierProvider<OralPlanNotifier, OralPlan?>(OralPlanNotifier.new);