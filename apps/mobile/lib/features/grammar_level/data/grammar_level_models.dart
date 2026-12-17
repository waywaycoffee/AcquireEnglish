import 'dart:math' as math;

/// 语法闯关前端读模型，字段与后端 /api/grammar/* 一一对应。
/// 不做代码生成，手写 fromJson，避免 freezed 改造牵动整个仓库构建。

class GrammarPath {
  const GrammarPath({
    required this.packTitle,
    required this.nextLevelId,
    required this.units,
  });

  factory GrammarPath.fromJson(Map<String, dynamic> json) {
    final Map<String, dynamic> pack =
        (json['pack'] as Map<String, dynamic>?) ?? const <String, dynamic>{};
    return GrammarPath(
      packTitle: (pack['title'] as String?) ?? '语法闯关',
      nextLevelId: json['next_level_id'] as String?,
      units: ((json['units'] as List<dynamic>?) ?? const <dynamic>[])
          .map((dynamic e) => GrammarUnit.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  final String packTitle;
  final String? nextLevelId;
  final List<GrammarUnit> units;

  List<GrammarPointNode> get allPoints =>
      units.expand((GrammarUnit u) => u.points).toList();

  bool get isComplete => allPoints.isNotEmpty && allPoints.every(
    (GrammarPointNode point) => point.levels.isNotEmpty && point.levels.every(
      (GrammarLevelNode level) => level.state == 'passed' || level.state == 'mastered'));

  GrammarPointNode? get nextPoint {
    if (nextLevelId != null) {
      for (final GrammarPointNode point in allPoints) {
        if (point.levels.any((GrammarLevelNode level) =>
            level.id == nextLevelId && !level.locked)) {
          return point;
        }
      }
    }
    for (final GrammarPointNode p in allPoints) {
      if (p.levels.any((GrammarLevelNode l) =>
          l.state == 'available' || l.state == 'in_progress')) {
        return p;
      }
    }
    return null;
  }
}

class GrammarUnit {
  const GrammarUnit({required this.id, required this.title, required this.points});

  factory GrammarUnit.fromJson(Map<String, dynamic> json) => GrammarUnit(
        id: json['id'] as String,
        title: explainPattern(json['title'] as String),
        points: ((json['points'] as List<dynamic>?) ?? const <dynamic>[])
            .map((dynamic e) =>
                GrammarPointNode.fromJson(e as Map<String, dynamic>))
            .toList(),
      );

  final String id;
  final String title;
  final List<GrammarPointNode> points;
}

class GrammarPointNode {
  const GrammarPointNode({
    required this.id,
    required this.title,
    required this.summary,
    required this.state,
    required this.stars,
    required this.maxStars,
    required this.isExamKey,
    required this.levels,
  });

  factory GrammarPointNode.fromJson(Map<String, dynamic> json) =>
      GrammarPointNode(
        id: json['id'] as String,
        title: explainPattern(json['title'] as String),
        summary: explainPattern((json['summary'] as String?) ?? ''),
        state: (json['state'] as String?) ?? 'locked',
        stars: (json['stars'] as num?)?.toInt() ?? 0,
        maxStars: (json['max_stars'] as num?)?.toInt() ?? 0,
        isExamKey: json['is_exam_key'] == true,
        levels: ((json['levels'] as List<dynamic>?) ?? const <dynamic>[])
            .map((dynamic e) =>
                GrammarLevelNode.fromJson(e as Map<String, dynamic>))
            .toList(),
      );

  final String id;
  final String title;
  final String summary;
  final String state;
  final int stars;
  final int maxStars;
  final bool isExamKey;
  final List<GrammarLevelNode> levels;

  bool get locked => state == 'locked';
  bool get mastered => state == 'mastered';

  /// 路径进度 0–1，用来画节点旁的环形进度
  double get progress => maxStars == 0 ? 0 : stars / maxStars;

  GrammarLevelNode? get nextLevel {
    for (final GrammarLevelNode l in levels) {
      if (l.state == 'available' || l.state == 'in_progress') return l;
    }
    return levels.isEmpty ? null : levels.first;
  }
}

class GrammarLevelNode {
  const GrammarLevelNode({
    required this.id,
    required this.kind,
    required this.title,
    required this.state,
    required this.bestStars,
  });

  factory GrammarLevelNode.fromJson(Map<String, dynamic> json) =>
      GrammarLevelNode(
        id: json['id'] as String,
        kind: (json['kind'] as String?) ?? 'drill',
        title: explainPattern((json['title'] as String?) ?? ''),
        state: (json['state'] as String?) ?? 'locked',
        bestStars: (json['best_stars'] as num?)?.toInt() ?? 0,
      );

  final String id;
  final String kind; // teach | drill | apply | boss
  final String title;
  final String state; // locked | available | in_progress | passed | mastered
  final int bestStars;

  bool get locked => state == 'locked';
  bool get isBoss => kind == 'boss';
  bool get isTeach => kind == 'teach';
}

class GrammarLevelDetail {
  const GrammarLevelDetail({
    required this.levelId,
    required this.kind,
    required this.title,
    required this.pointId,
    required this.pointTitle,
    required this.summary,
    required this.teachCards,
    required this.items,
    required this.bestStars,
    required this.state,
    required this.nextLevelId,
  });

  factory GrammarLevelDetail.fromJson(Map<String, dynamic> json) {
    final Map<String, dynamic> level = json['level'] as Map<String, dynamic>;
    final Map<String, dynamic> point = json['point'] as Map<String, dynamic>;
    final Map<String, dynamic> progress =
        (json['progress'] as Map<String, dynamic>?) ?? const <String, dynamic>{};
    return GrammarLevelDetail(
      levelId: level['id'] as String,
      kind: (level['kind'] as String?) ?? 'drill',
      title: explainPattern((level['title'] as String?) ?? ''),
      pointId: point['id'] as String,
      pointTitle: (point['title'] as String?) ?? '',
      summary: explainPattern((point['summary'] as String?) ?? ''),
      teachCards: ((point['teach_cards'] as List<dynamic>?) ?? const <dynamic>[])
          .map((dynamic e) => TeachCard.fromJson(e as Map<String, dynamic>))
          .toList(),
      items: ((json['items'] as List<dynamic>?) ?? const <dynamic>[])
          .map((dynamic e) => GrammarItem.fromJson(e as Map<String, dynamic>))
          .toList(),
      bestStars: (progress['best_stars'] as num?)?.toInt() ?? 0,
      state: (json['state'] as String?) ?? 'available',
      nextLevelId: json['next_level_id'] as String?,
    );
  }

  final String levelId;
  final String kind;
  final String title;
  final String pointId;
  final String pointTitle;
  final String summary;
  final List<TeachCard> teachCards;
  final List<GrammarItem> items;
  final int bestStars;
  final String state;
  final String? nextLevelId;

  bool get isTeach => kind == 'teach';
}

class TeachCard {
  const TeachCard({
    required this.title,
    required this.bodyMd,
    required this.examples,
    required this.pitfall,
  });

  factory TeachCard.fromJson(Map<String, dynamic> json) => TeachCard(
        title: explainPattern((json['title'] as String?) ?? ''),
        bodyMd: explainPattern((json['body_md'] as String?) ?? ''),
        examples: ((json['examples'] as List<dynamic>?) ?? const <dynamic>[])
            .whereType<Map<String, dynamic>>()
            .map((Map<String, dynamic> e) => (
                  en: (e['en'] as String?) ?? '',
                  zh: explainPattern((e['zh'] as String?) ?? '')
                ))
            .toList(),
        pitfall: json['pitfall'] as String?,
      );

  final String title;
  final String bodyMd;
  final List<({String en, String zh})> examples;
  final String? pitfall;
}

class GrammarItem {
  const GrammarItem({
    required this.id,
    required this.type,
    required this.difficulty,
    required this.stem,
    required this.explanation,
    required this.payload,
  });

  factory GrammarItem.fromJson(Map<String, dynamic> json) => GrammarItem(
        id: json['id'] as String,
        type: json['type'] as String,
        difficulty: (json['difficulty'] as num?)?.toInt() ?? 1,
        stem: explainPattern((json['stem'] as String?) ?? ''),
        explanation: explainPattern((json['explanation'] as String?) ?? ''),
        payload: (json['payload'] as Map<String, dynamic>?) ??
            const <String, dynamic>{},
      );

  final String id;
  final String type;
  final int difficulty;
  final String stem;
  final String explanation;
  final Map<String, dynamic> payload;

  List<Map<String, dynamic>> get options =>
      ((payload['options'] as List<dynamic>?) ?? const <dynamic>[])
          .cast<Map<String, dynamic>>();

  List<Map<String, dynamic>> get tokens =>
      ((payload['tokens'] as List<dynamic>?) ?? const <dynamic>[])
          .cast<Map<String, dynamic>>();

  List<Map<String, dynamic>> get blanks =>
      ((payload['blanks'] as List<dynamic>?) ?? const <dynamic>[])
          .cast<Map<String, dynamic>>();
}

class SubmitFeedback {
  const SubmitFeedback({
    required this.itemId,
    required this.correct,
    required this.answer,
    required this.explanation,
    required this.reason,
  });

  factory SubmitFeedback.fromJson(Map<String, dynamic> json) => SubmitFeedback(
        itemId: json['item_id'] as String,
        correct: json['correct'] == true,
        answer: (json['answer'] as String?) ?? '',
        explanation: explainPattern((json['explanation'] as String?) ?? ''),
        reason: explainPattern((json['reason'] as String?) ?? ''),
      );

  final String itemId;
  final bool correct;
  final String answer;
  final String explanation;
  final String reason;
}

class SubmitResult {
  const SubmitResult({
    required this.stars,
    required this.bestStars,
    required this.passed,
    required this.accuracy,
    required this.nextLevelId,
    required this.pointState,
    required this.feedback,
  });

  factory SubmitResult.fromJson(Map<String, dynamic> json) => SubmitResult(
        stars: (json['stars'] as num?)?.toInt() ?? 0,
        bestStars: (json['best_stars'] as num?)?.toInt() ?? 0,
        passed: json['passed'] == true,
        accuracy: (json['accuracy'] as num?)?.toDouble() ?? 0,
        nextLevelId: json['next_level_id'] as String?,
        pointState: (json['point_state'] as String?) ?? '',
        feedback: ((json['feedback'] as List<dynamic>?) ?? const <dynamic>[])
            .map((dynamic e) =>
                SubmitFeedback.fromJson(e as Map<String, dynamic>))
            .toList(),
      );

  final int stars;
  final int bestStars;
  final bool passed;
  final double accuracy;
  final String? nextLevelId;
  final String pointState;
  final List<SubmitFeedback> feedback;

  int get wrong => feedback.where((SubmitFeedback f) => !f.correct).length;
  int get total => feedback.length;
}

/// 星级展示统一入口，避免各页面各写一套取整逻辑。
int clampStars(int value) => math.max(0, math.min(3, value));

final _sentencePattern = RegExp(r'\bS\s*\+\s*V(?:\s*\+\s*[OC]){0,2}\b');
String explainPattern(String text) => text
    .replaceAll(RegExp(r'(?<=」)（S\s*\+\s*V(?:\s*\+\s*[OC]){0,2}）'), '')
    .replaceAllMapped(_sentencePattern, (m) {
  return switch(m[0]!.replaceAll(RegExp(r'\s'), '')) {
    'S+V' => '主语＋谓语',
    'S+V+O' => '主语＋谓语＋宾语',
    'S+V+C' => '主语＋系动词＋表语',
    'S+V+O+O' => '主语＋谓语＋间接宾语＋直接宾语',
    'S+V+O+C' => '主语＋谓语＋宾语＋宾语补足语',
    _ => m[0]!,
  };
}).replaceAll('C 说明主语', '表语说明主语').replaceAll('C 说明宾语', '宾语补足语说明宾语');
