import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce/hive.dart';

import '../domain/vocab_goal.dart';

const String kVocabGoalPrefsKey = 'vocab_knowledge_goal_id';

class VocabGoalNotifier extends Notifier<VocabGoal> {
  @override
  VocabGoal build() {
    if (!Hive.isBoxOpen('prefs')) return VocabGoal.gaokao;
    return VocabGoal.fromId(Hive.box<String>('prefs').get(kVocabGoalPrefsKey));
  }

  Future<void> setGoal(VocabGoal goal) async {
    state = goal;
    if (!Hive.isBoxOpen('prefs')) return;
    await Hive.box<String>('prefs').put(kVocabGoalPrefsKey, goal.id);
  }
}

final vocabGoalProvider =
    NotifierProvider<VocabGoalNotifier, VocabGoal>(VocabGoalNotifier.new);
