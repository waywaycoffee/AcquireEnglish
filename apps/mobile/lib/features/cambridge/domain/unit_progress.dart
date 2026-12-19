import 'dart:convert';
import '../../daily_path/domain/guided_plan.dart';

/// The first independent attempt stays visible after coaching and review.
class UnitProgress {
  static String key(String scope, String id) => '$scope.unit1.$id';
  int? first;
  List<int> missed = <int>[];
  bool corrected = false;
  String? due;
  int? lastReview;
  String output = '';
  bool get _hasMistakes =>
      first != null && (first! < 3 || (lastReview ?? 2) < 2);
  bool get needsCoach => _hasMistakes && !corrected;
  String get practiceResult {
    if (needsCoach) return '建议开小灶';
    if (!corrected) return '换题检验';
    return _hasMistakes ? '已补弱' : '加练通过';
  }

  bool get complete => first != null && !needsCoach && output.isNotEmpty;
  bool isDue(DateTime now) => due != null && due!.compareTo(planDay(now)) <= 0;
  static String tomorrow(DateTime now) =>
      planDay(DateTime(now.year, now.month, now.day + 1));

  void submit(PartScore score, List<int> errors, DateTime now) {
    if (first != null || score.tried != 3 || score.total != 3) return;
    first = score.right;
    missed = List<int>.of(errors);
    due = tomorrow(now);
  }

  /// A same-day preview does not consume tomorrow's spaced review.
  bool review(PartScore score, DateTime now) {
    if (!isDue(now) || score.tried != 2 || score.total != 2) return false;
    lastReview = score.right;
    due = score.right == 2 ? null : tomorrow(now);
    if (score.right < 2) corrected = false;
    return true;
  }

  String encode() => jsonEncode(<String, Object?>{
    'first': first,
    'errors': missed,
    'corrected': corrected,
    'due': due,
    'review': lastReview,
    'output': output,
  });
  static UnitProgress read(String? raw) {
    if (raw == null) return UnitProgress();
    try {
      final Map<String, dynamic> v = jsonDecode(raw) as Map<String, dynamic>;
      return UnitProgress()
        ..first = v['first'] as int?
        ..missed = (v['errors'] as List<dynamic>)
            .cast<int>()
            .where((int i) => i >= 0 && i < 3)
            .toList()
        ..corrected = v['corrected'] == true
        ..due = v['due'] as String?
        ..lastReview = v['review'] as int?
        ..output = v['output'] as String;
    } catch (_) {
      return UnitProgress();
    }
  }
}
