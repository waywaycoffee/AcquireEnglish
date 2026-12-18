import '../../daily_path/domain/guided_plan.dart';
import 'cambridge_paper.dart';

PartScore evaluatePart(PaperSection part, List<String> answers) {
  int tried = 0;
  int right = 0;
  if (part.objective) {
    for (int i = 0; i < part.keys.length; i++) {
      final String answer = answers[part.start + i].trim();
      if (answer.isEmpty) continue;
      tried++;
      if (part.accepts(i, answer)) right++;
    }
  }
  return PartScore(right, tried, part.keys.length);
}

class PlanPart implements LearningActivity {
  const PlanPart(this.paper, this.index, this.part, this.setName);
  final PracticePaper paper;
  final int index;
  final int part;
  final String setName;
  PaperSection get section => paper.sections[part];
  @override
  String get id => '${paper.id}:$part';
  @override
  String get topic => '$index:$part';
  String get label => '${paper.title} · Part ${part + 1}';
}

List<PlanPart> trainingParts(List<ExamSet> sets) => <PlanPart>[
  // Keep both final sets intact even when there are only a few sets.
  for (final ExamSet set in sets.take(sets.length > 2 ? sets.length - 2 : 0))
    for (final (int i, PracticePaper paper) in set.papers.indexed)
      for (final (int j, PaperSection section) in paper.sections.indexed)
        if (section.objective) PlanPart(paper, i, j, set.name),
];
