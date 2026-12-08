import 'dart:convert';

/// 赛季榜数据模型。字段与后端 `/api/season/*` 返回一一对应。
class SeasonMeta {
  const SeasonMeta({
    required this.seasonId,
    required this.weekNo,
    required this.seasonStart,
    required this.seasonEnd,
    required this.weekStart,
    required this.daysLeftInSeason,
    required this.daysLeftInWeek,
  });

  factory SeasonMeta.fromJson(Map<String, dynamic> json) {
    return SeasonMeta(
      seasonId: '${json['season_id'] ?? ''}',
      weekNo: (json['week_no'] as num?)?.toInt() ?? 1,
      seasonStart: '${json['season_start'] ?? ''}',
      seasonEnd: '${json['season_end'] ?? ''}',
      weekStart: '${json['week_start'] ?? ''}',
      daysLeftInSeason: (json['days_left_in_season'] as num?)?.toInt() ?? 0,
      daysLeftInWeek: (json['days_left_in_week'] as num?)?.toInt() ?? 0,
    );
  }

  final String seasonId;
  final int weekNo;
  final String seasonStart;
  final String seasonEnd;
  final String weekStart;
  final int daysLeftInSeason;
  final int daysLeftInWeek;

  /// 例：赛季 S2026-C13 · 第 2/4 周
  String get headline => '第 $weekNo/4 周 · 剩 $daysLeftInWeek 天';
}

class SeasonScore {
  const SeasonScore({
    required this.learnPoints,
    required this.gamePoints,
    required this.total,
    required this.rank,
    required this.suspect,
  });

  factory SeasonScore.fromJson(Map<String, dynamic> json) {
    return SeasonScore(
      learnPoints: (json['learn_points'] as num?)?.toInt() ?? 0,
      gamePoints: (json['game_points'] as num?)?.toInt() ?? 0,
      total: (json['total'] as num?)?.toInt() ?? 0,
      rank: (json['rank'] as num?)?.toInt(),
      suspect: json['suspect'] == true,
    );
  }

  final int learnPoints;
  final int gamePoints;
  final int total;
  final int? rank;
  final bool suspect;
}

class SeasonStatus {
  const SeasonStatus({required this.meta, required this.week, required this.seasonTotal});

  factory SeasonStatus.fromJson(Map<String, dynamic> json) {
    return SeasonStatus(
      meta: SeasonMeta.fromJson((json['season'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{}),
      week: SeasonScore.fromJson((json['week'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{}),
      seasonTotal: SeasonScore.fromJson(
        (json['season_total'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{},
      ),
    );
  }

  final SeasonMeta meta;
  final SeasonScore week;
  final SeasonScore seasonTotal;
}

class LeaderRow {
  const LeaderRow({
    required this.rank,
    required this.userId,
    required this.displayName,
    required this.total,
    required this.learnPoints,
    required this.gamePoints,
    required this.suspect,
    required this.isMe,
  });

  factory LeaderRow.fromJson(Map<String, dynamic> json) {
    return LeaderRow(
      rank: (json['rank'] as num?)?.toInt() ?? 0,
      userId: (json['user_id'] as num?)?.toInt() ?? 0,
      displayName: '${json['display_name'] ?? '学员'}',
      total: (json['total'] as num?)?.toInt() ?? 0,
      learnPoints: (json['learn_points'] as num?)?.toInt() ?? 0,
      gamePoints: (json['game_points'] as num?)?.toInt() ?? 0,
      suspect: json['suspect'] == true,
      isMe: json['is_me'] == true,
    );
  }

  final int rank;
  final int userId;
  final String displayName;
  final int total;
  final int learnPoints;
  final int gamePoints;
  final bool suspect;
  final bool isMe;
}

class SeasonBoard {
  const SeasonBoard({
    required this.items,
    required this.nearby,
    required this.totalPlayers,
    required this.meTotal,
  });

  factory SeasonBoard.fromJson(Map<String, dynamic> json) {
    final List<Map<String, dynamic>> items = ((json['items'] as List<dynamic>?) ?? const <dynamic>[])
        .map((dynamic e) => (e as Map).cast<String, dynamic>())
        .toList(growable: false);
    final List<Map<String, dynamic>> nearby = ((json['nearby'] as List<dynamic>?) ?? const <dynamic>[])
        .map((dynamic e) => (e as Map).cast<String, dynamic>())
        .toList(growable: false);
    return SeasonBoard(
      items: items.map(LeaderRow.fromJson).toList(growable: false),
      nearby: nearby.map(LeaderRow.fromJson).toList(growable: false),
      totalPlayers: (json['total_players'] as num?)?.toInt() ?? 0,
      meTotal: (json['me_total'] as num?)?.toInt() ?? 0,
    );
  }

  final List<LeaderRow> items;
  final List<LeaderRow> nearby;
  final int totalPlayers;
  final int meTotal;
}

/// 待上报事件（离线队列元素）。
class SeasonEvent {
  const SeasonEvent({
    required this.kind,
    required this.refId,
    this.eventTime,
    this.stars,
    this.minutes,
  });

  factory SeasonEvent.fromJson(Map<String, dynamic> json) => SeasonEvent(
        kind: '${json['kind']}',
        refId: '${json['ref_id']}',
        eventTime: json['event_time'] as String?,
        stars: (json['stars'] as num?)?.toInt(),
        minutes: (json['minutes'] as num?)?.toDouble(),
      );

  final String kind;
  final String refId;
  final String? eventTime;
  final int? stars;
  final double? minutes;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'kind': kind,
        'ref_id': refId,
        if (eventTime != null) 'event_time': eventTime,
        if (stars != null) 'stars': stars,
        if (minutes != null) 'minutes': minutes,
      };

  String get dedupeKey => '$kind|$refId|${eventTime ?? ''}';
}

String encodeSeasonEvents(List<SeasonEvent> events) =>
    jsonEncode(events.map((SeasonEvent e) => e.toJson()).toList(growable: false));
