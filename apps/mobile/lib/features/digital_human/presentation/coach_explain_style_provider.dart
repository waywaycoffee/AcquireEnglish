import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce/hive.dart';

import '../../learner_model/domain/learner_skill_profile.dart';
import '../../learner_model/presentation/learner_skill_profile_provider.dart';
import '../domain/coach_explain_style.dart';

class CoachExplainStyleNotifier extends Notifier<CoachExplainStyle> {
  @override
  CoachExplainStyle build() {
    if (Hive.isBoxOpen('prefs')) {
      final String? raw =
          Hive.box<String>('prefs').get(CoachExplainStyle.storageKey);
      if (raw != null && raw.trim().isNotEmpty) {
        return CoachExplainStyle.fromStorage(raw);
      }
    }
    final String band = ref
        .watch(learnerSkillProfileProvider)
        .recommendationEstimate(LearnerSkill.speaking)
        .band;
    return CoachExplainStyle.defaultForBand(band);
  }

  Future<void> setStyle(CoachExplainStyle style) async {
    state = style;
    if (!Hive.isBoxOpen('prefs')) return;
    await Hive.box<String>('prefs').put(
      CoachExplainStyle.storageKey,
      style.storageValue,
    );
  }
}

final NotifierProvider<CoachExplainStyleNotifier, CoachExplainStyle>
    coachExplainStyleProvider =
    NotifierProvider<CoachExplainStyleNotifier, CoachExplainStyle>(
  CoachExplainStyleNotifier.new,
);
