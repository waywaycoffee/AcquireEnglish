import 'dart:convert';

String planDay(DateTime now) => now.toIso8601String().substring(0, 10);

enum CoachingMode {
  diagnose('短测定位'),
  reteach('开小灶'),
  consolidate('阶段巩固'),
  extend('拔高挑战');

  const CoachingMode(this.title);
  final String title;
}

/// Only answered objective items count. An empty submission is not evidence.
class PartScore {
  const PartScore(this.right, this.tried, this.total);
  final int right;
  final int tried;
  final int total;
  double get accuracy => tried == 0 ? 0 : right / tried;
  CoachingMode get mode {
    if (tried == 0) return CoachingMode.diagnose;
    if (accuracy < .8) return CoachingMode.reteach;
    if (accuracy <= .9 || tried < total || tried < 3) {
      return CoachingMode.consolidate;
    }
    return CoachingMode.extend;
  }
}

abstract interface class LearningActivity {
  String get id;
  String get topic;
}

/// One durable plan per account and level. Never contains raw exam answers.
class GuidedPlan {
  GuidedPlan(this.day);
  String day;
  int minutes = 20;
  String? targetDate;
  String goal = '';
  String? focus;
  String? review;
  String advice = '';
  final Map<String, PartScore> taskResults = <String, PartScore>{};
  final Set<String> completed = <String>{};
  final Set<String> words = <String>{};
  final Map<String, PartScore> results = <String, PartScore>{};
  final Map<String, String> lastDay = <String, String>{};
  final Map<String, PartScore> firstScores = <String, PartScore>{};
  int get wordGoal => minutes == 10
      ? 3
      : minutes == 20
      ? 5
      : 8;
  int get doneCount => completed
      .where(const <String>{'learn', 'review', 'words'}.contains)
      .length;
  void finishTask(String task, String id, PartScore score) {
    if (score.tried <= 0 ||
        score.right < 0 ||
        score.right > score.tried ||
        score.tried > score.total ||
        completed.contains(task)) {
      return;
    }
    if (task == 'review') review = id;
    if (task == 'learn') focus = id;
    record(id, score);
    taskResults[task] = score;
    if (score.tried == score.total) completed.add(task);
  }

  String phase(DateTime now) {
    final int? left = daysLeft(now);
    if (left != null && left >= 0 && left <= 14) return '考前巩固';
    if (results.isEmpty) return '起点诊断';
    if (review != null && results[review]?.mode == CoachingMode.reteach) {
      return '重点补弱';
    }
    return '专项提升';
  }

  int? daysLeft(DateTime now) {
    final DateTime? date = DateTime.tryParse(targetDate ?? '');
    return date == null
        ? null
        : DateTime.utc(
            date.year,
            date.month,
            date.day,
          ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
  }

  bool roll(DateTime now) {
    final String today = planDay(now);
    if (day == today) return false;
    day = today;
    completed.clear();
    words.clear();
    focus = review = null;
    taskResults.clear();
    advice = '';
    return true;
  }

  void record(String id, PartScore score) {
    if (score.tried <= 0 ||
        score.right < 0 ||
        score.right > score.tried ||
        score.tried > score.total) {
      return;
    }
    firstScores.putIfAbsent(id, () => score);
    results[id] = score;
    lastDay[id] = day;
  }

  List<T> candidates<T extends LearningActivity>(List<T> parts) {
    final List<T> pool = parts.where((p) => p.id != review).toList();
    final T? weak = parts.where((p) => p.id == review).firstOrNull;
    final Set<String> seenTopics = <String>{
      for (final T p in parts)
        if (results.containsKey(p.id)) p.topic,
    };
    int priority(T p) {
      if (results.containsKey(p.id)) return 3;
      if (p.topic == weak?.topic) return 0;
      if (!seenTopics.contains(p.topic)) return 1;
      return 2;
    }

    pool.sort((a, b) {
      final int cmp = priority(a).compareTo(priority(b));
      if (cmp != 0) return cmp;
      final int oldest = (lastDay[a.id] ?? '').compareTo(lastDay[b.id] ?? '');
      return oldest != 0 ? oldest : a.id.compareTo(b.id);
    });
    return pool;
  }

  void schedule<T extends LearningActivity>(List<T> parts, {T? elective}) {
    if (parts.isEmpty) return;
    final List<T> known = <T>[
      ...parts,
      if (elective != null) elective,
    ].where((p) => results.containsKey(p.id)).toList();
    known.sort((a, b) {
      final PartScore lhs = results[a.id]!;
      final PartScore rhs = results[b.id]!;
      final int byRate = lhs.accuracy.compareTo(rhs.accuracy);
      if (byRate != 0) return byRate;
      return (lastDay[a.id] ?? '').compareTo(lastDay[b.id] ?? '');
    });
    if (completed.contains('learn') &&
        !completed.contains('review') &&
        review == null &&
        known.any(
          (p) => p.id == focus && results[p.id]!.mode != CoachingMode.extend,
        )) {
      review = focus;
    }
    if (!completed.contains('review') && !known.any((p) => p.id == review)) {
      review = known
          .where(
            (p) => p.id != focus && results[p.id]!.mode != CoachingMode.extend,
          )
          .firstOrNull
          ?.id;
    }
    if (!completed.contains('learn') && !parts.any((p) => p.id == focus)) {
      focus = candidates(parts).firstOrNull?.id;
    }
  }

  String encode() => jsonEncode(<String, Object?>{
    'day': day,
    'minutes': minutes,
    'date': targetDate,
    'goal': goal,
    'focus': focus,
    'review': review,
    'advice': advice,
    'taskResults': <String, List<int>>{
      for (final MapEntry<String, PartScore> e in taskResults.entries)
        e.key: <int>[e.value.right, e.value.tried, e.value.total],
    },
    'done': completed.toList(),
    'words': words.toList(),
    'results': <String, List<Object?>>{
      for (final MapEntry<String, PartScore> e in results.entries)
        e.key: <Object?>[
          e.value.right,
          e.value.tried,
          e.value.total,
          lastDay[e.key],
          firstScores[e.key]!.right,
          firstScores[e.key]!.tried,
        ],
    },
  });

  static GuidedPlan read(String? raw, DateTime now) {
    final GuidedPlan plan = GuidedPlan(planDay(now));
    if (raw == null) return plan;
    try {
      final Map<String, dynamic> m = jsonDecode(raw) as Map<String, dynamic>;
      plan.day = m['day'] as String;
      if (const <int>[10, 20, 30].contains(m['minutes'])) {
        plan.minutes = m['minutes'] as int;
      }
      plan.targetDate = m['date'] as String?;
      plan.goal = m['goal'] as String;
      plan.focus = m['focus'] as String?;
      plan.review = m['review'] as String?;
      plan.advice = m['advice'] as String;
      for (final MapEntry<String, dynamic> e
          in (m['taskResults'] as Map<String, dynamic>).entries) {
        final List<dynamic> v = e.value as List<dynamic>;
        plan.taskResults[e.key] = PartScore(
          v[0] as int,
          v[1] as int,
          v[2] as int,
        );
      }
      plan.completed.addAll((m['done'] as List<dynamic>).cast<String>());
      plan.words.addAll((m['words'] as List<dynamic>).cast<String>());
      for (final MapEntry<String, dynamic> e
          in (m['results'] as Map<String, dynamic>).entries) {
        final List<dynamic> v = e.value as List<dynamic>;
        final PartScore score = PartScore(
          v[0] as int,
          v[1] as int,
          v[2] as int,
        );
        if (score.right < 0 ||
            score.right > score.tried ||
            score.tried > score.total ||
            score.tried == 0) {
          continue;
        }
        plan.results[e.key] = score;
        plan.lastDay[e.key] = v[3] as String;
        plan.firstScores[e.key] = PartScore(
          v[4] as int,
          v[5] as int,
          score.total,
        );
      }
      plan.roll(now);
      return plan;
    } catch (_) {
      return GuidedPlan(planDay(now));
    }
  }
}

/// The server can select from vetted exercises. It cannot award credit,
/// supply answer keys, change deadlines or open reserved exam sets.
({int choice, String advice})? parseTutorPlan(String reply, int count) {
  try {
    final Map<String, dynamic> m =
        jsonDecode(
              reply.substring(reply.indexOf('{'), reply.lastIndexOf('}') + 1),
            )
            as Map<String, dynamic>;
    final int choice = m['choice'] as int;
    final String advice = (m['advice'] as String).trim();
    if (choice < 1 || choice > count || advice.isEmpty || advice.length > 240) {
      return null;
    }
    return (choice: choice - 1, advice: advice);
  } catch (_) {
    return null;
  }
}
