/// One speaking round's outcome, handed to the caller so the report can live
/// outside the chat page (stage 3 of the improvement plan).
class OralRoundSummary {
  const OralRoundSummary({
    required this.topicLabel,
    required this.turns,
    required this.questDone,
    required this.questTarget,
    required this.dueReview,
    required this.wrongItems,
    this.pronAvg,
    this.expressions = const <String>[],
    this.lessonTitle = '',
  });

  final String topicLabel;

  /// How many learner turns this round contained.
  final int turns;
  final int questDone;
  final int questTarget;
  final int dueReview;
  final int wrongItems;

  /// 0..1 average pronunciation score, when the round produced any.
  final double? pronAvg;
  final List<String> expressions;

  /// Non-empty for guided lessons, which use a different heading.
  final String lessonTitle;

  bool get isGuidedLesson => lessonTitle.trim().isNotEmpty;
  bool get questComplete => questDone >= questTarget;
  int? get pronPercent => pronAvg == null ? null : (pronAvg! * 100).round();
}