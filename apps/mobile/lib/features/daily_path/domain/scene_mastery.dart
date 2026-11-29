import '../../daily_review/domain/daily_review.dart';
import '../../daily_review/domain/memory_item.dart';
import '../../player/domain/episode_clip_due.dart';
import 'course_plan.dart';

/// Rolling window for home「场景掌握」(PRD lock: 近14天).
const int kSceneMasteryWindowDays = 14;

class SceneMasterySnapshot {
  const SceneMasterySnapshot({
    required this.mastered,
    required this.total,
  });

  final int mastered;
  final int total;

  bool get isEmpty => total <= 0;

  double get ratio => total <= 0 ? 0 : mastered / total;

  int get percent => total <= 0 ? 0 : ((ratio * 100).round().clamp(0, 100));

  /// e.g. `近14天 3/7 达标 · 42%`
  String get label =>
      '近$kSceneMasteryWindowDays天 $mastered/$total 达标 · $percent%';
}

DateTime _dayOnly(DateTime d) => DateTime(d.year, d.month, d.day);

bool _withinWindow(DateTime? at, DateTime today, int days) {
  if (at == null) return false;
  final DateTime day = _dayOnly(at.toLocal());
  final DateTime start = today.subtract(Duration(days: days - 1));
  return !day.isBefore(start) && !day.isAfter(today);
}

/// v1: denominator = learned course units in the window ∪ clip episodes with
/// memory traces; numerator = those with no overdue unit and clip due = 0.
SceneMasterySnapshot computeSceneMastery({
  required List<CoursePlan> plans,
  required List<MemoryItem> memoryItems,
  required Map<String, ReviewRecord> records,
  required DateTime now,
  int windowDays = kSceneMasteryWindowDays,
}) {
  final DateTime today = _dayOnly(now);
  final Map<String, _SceneNode> scenes = _collectSceneNodes(
    plans: plans,
    memoryItems: memoryItems,
    records: records,
    today: today,
    windowDays: windowDays,
  );

  if (scenes.isEmpty) {
    return const SceneMasterySnapshot(mastered: 0, total: 0);
  }

  int mastered = 0;
  for (final _SceneNode node in scenes.values) {
    final int clipDue = node.episodeId == null
        ? 0
        : countDueClips(
            memoryItems: memoryItems,
            records: records,
            now: now,
            episodeId: node.episodeId,
          );
    if (!node.overdue && clipDue == 0) {
      mastered += 1;
    }
  }
  return SceneMasterySnapshot(mastered: mastered, total: scenes.length);
}

Map<String, _SceneNode> _collectSceneNodes({
  required List<CoursePlan> plans,
  required List<MemoryItem> memoryItems,
  required Map<String, ReviewRecord> records,
  required DateTime today,
  required int windowDays,
}) {
  final Map<String, _SceneNode> scenes = <String, _SceneNode>{};

  for (final CoursePlan plan in plans) {
    if (plan.type != CoursePlanType.video &&
        plan.type != CoursePlanType.videoSeries) {
      continue;
    }
    for (final CourseUnit unit in plan.units) {
      if (!unit.isLearned) continue;
      if (!_withinWindow(unit.firstLearnedAt, today, windowDays) &&
          !_withinWindow(unit.nextDue, today, windowDays)) {
        continue;
      }
      final String key = 'unit:${plan.courseId}:${unit.unitId}';
      final String episodeBvid = (unit.episodeBvid ?? '').trim();
      final String episodeHint =
          episodeBvid.isEmpty ? plan.sourceId.trim() : episodeBvid;
      final DateTime? due =
          unit.nextDue == null ? null : _dayOnly(unit.nextDue!);
      final bool overdue = due != null && due.isBefore(today);
      final String topic = unit.topic.trim();
      final String unitLabel = topic.isNotEmpty ? topic : unit.unitId;
      final String planTitle = plan.title.trim();
      scenes[key] = _SceneNode(
        episodeId: episodeHint.isEmpty ? null : episodeHint,
        overdue: overdue,
        title: planTitle.isEmpty ? unitLabel : '$planTitle · $unitLabel',
        courseId: plan.courseId,
        unitId: unit.unitId,
        reviewStage: unit.reviewStage,
        intervalCount: unit.reviewInterval.length,
      );
    }
  }

  for (final MemoryItem item in memoryItems) {
    if (item.kind != ReviewKind.clip) continue;
    final String episodeId = (item.episodeId ?? '').trim();
    if (episodeId.isEmpty) continue;
    DateTime? touch;
    if (item.createdAtMs != null) {
      touch = DateTime.fromMillisecondsSinceEpoch(item.createdAtMs!).toLocal();
    }
    final ReviewRecord? record = records[item.key];
    if (record != null) {
      final DateTime dueLocal = record.card.due.toLocal();
      final DateTime added = record.addedAt.toLocal();
      DateTime candidate = dueLocal.isBefore(added) ? added : dueLocal;
      final DateTime? learned = record.firstLearnedAt?.toLocal();
      if (learned != null && learned.isAfter(candidate)) {
        candidate = learned;
      }
      if (touch == null || candidate.isAfter(touch)) {
        touch = candidate;
      }
    }
    if (!_withinWindow(touch, today, windowDays)) continue;
    final String key = 'ep:$episodeId';
    scenes.putIfAbsent(
      key,
      () => _SceneNode(
        episodeId: episodeId,
        overdue: false,
        title: episodeId,
      ),
    );
  }

  return scenes;
}

/// One「场景掌握」row on the full 今日复习 page.
class SceneMasteryRow {
  const SceneMasteryRow({
    required this.title,
    required this.ratio,
    required this.needsReview,
    this.courseId,
    this.unitId,
  });

  final String title;
  final double ratio;
  final bool needsReview;
  final String? courseId;
  final String? unitId;
}

/// Up to [limit] scenes in the same 14-day window as [computeSceneMastery].
List<SceneMasteryRow> listSceneMasteryRows({
  required List<CoursePlan> plans,
  required List<MemoryItem> memoryItems,
  required Map<String, ReviewRecord> records,
  required DateTime now,
  int windowDays = kSceneMasteryWindowDays,
  int limit = 3,
}) {
  final DateTime today = _dayOnly(now);
  final Map<String, _SceneNode> scenes = _collectSceneNodes(
    plans: plans,
    memoryItems: memoryItems,
    records: records,
    today: today,
    windowDays: windowDays,
  );
  final List<SceneMasteryRow> rows = <SceneMasteryRow>[];
  for (final _SceneNode node in scenes.values) {
    final int clipDue = node.episodeId == null
        ? 0
        : countDueClips(
            memoryItems: memoryItems,
            records: records,
            now: now,
            episodeId: node.episodeId,
          );
    final bool needsReview = node.overdue || clipDue > 0;
    final double stageRatio = node.intervalCount <= 0
        ? 0
        : (node.reviewStage / node.intervalCount).clamp(0.0, 1.0);
    final double ratio = needsReview
        ? (stageRatio <= 0 ? 0.42 : stageRatio)
        : (stageRatio <= 0 ? 0.82 : stageRatio);
    rows.add(
      SceneMasteryRow(
        title: node.title,
        ratio: ratio,
        needsReview: needsReview,
        courseId: node.courseId,
        unitId: node.unitId,
      ),
    );
  }
  rows.sort((SceneMasteryRow a, SceneMasteryRow b) {
    if (a.needsReview == b.needsReview) return 0;
    return a.needsReview ? -1 : 1;
  });
  if (rows.length <= limit) return rows;
  return rows.take(limit).toList(growable: false);
}

class _SceneNode {
  const _SceneNode({
    required this.episodeId,
    required this.overdue,
    required this.title,
    this.courseId,
    this.unitId,
    this.reviewStage = 0,
    this.intervalCount = 0,
  });

  final String? episodeId;
  final bool overdue;
  final String title;
  final String? courseId;
  final String? unitId;
  final int reviewStage;
  final int intervalCount;
}
