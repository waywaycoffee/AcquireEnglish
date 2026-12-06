import 'companion_mode.dart';

/// How a proactive teach sheet ended.
enum CompanionTeachSessionResult {
  /// User said 懂了/知道了/停止 or tapped 停止讲解 — resume media if desired.
  stopped,

  /// Sheet dismissed without an explicit stop (drag/back) — leave media paused.
  dismissed,
}

/// Default auto-explain prompt for 伴学 proactive teach.
const String kBanxueExplainPrompt =
    '请用中文讲解当前素材的知识要点：重点词汇、语法结构与用法，并给一个简短生活例句。'
    '讲完后问我是否懂了；若我说「懂了 / 知道了 / 停止」，就结束讲解。';

/// Subtitle window for banxue (± lines around the active cue).
const int kBanxueNearbyRadius = 4;

/// Cooldown between automatic (non-forced) banxue interrupts.
const Duration kBanxueTeachCooldown = Duration(seconds: 75);

/// Significant user pause before auto-offer (avoids spam on brief taps).
const Duration kBanxueSignificantPause = Duration(milliseconds: 1200);

/// Prefs / Hive key for teach policy (non-secret; OK to sync).
const String kCompanionTeachPolicyPrefsKey = 'companion_teach_policy_v1';

/// System companion floating-ball teach policy（伴读表情球）.
///
/// Distinct from [CompanionMode] (ask_anytime / daily_lesson API wire):
/// this is how the ball decides whether to interrupt study or defer.
enum CompanionTeachPolicy {
  /// 伴学 — pause media and teach immediately.
  banxue,

  /// 精讲 — silently queue knowledge points; batch after video+reading done.
  jingjiang,

  /// Ball present but teach-on-pause disabled (随时问 still available),
  /// or companion fully off depending on ball `enabled` wiring.
  off,
}

extension CompanionTeachPolicyX on CompanionTeachPolicy {
  String get storageValue => name;

  /// Alias used by ball controller prefs.
  String get prefsValue => name;

  /// Alias for analytics / API-ish wire.
  String get apiValue => name;

  String get shortLabel => switch (this) {
        CompanionTeachPolicy.banxue => '伴学模式',
        CompanionTeachPolicy.jingjiang => '精讲模式',
        CompanionTeachPolicy.off => '关闭讲解',
      };

  String get menuHint => switch (this) {
        CompanionTeachPolicy.banxue =>
          '你停住后，只对有教学点的句子讲解；寒暄句不打断',
        CompanionTeachPolicy.jingjiang => '先默默记下，学完今日视频与阅读再一起讲',
        CompanionTeachPolicy.off => '不主动讲解，仍可点球随时问',
      };

  bool get isBanxue => this == CompanionTeachPolicy.banxue;

  bool get isJingjiang => this == CompanionTeachPolicy.jingjiang;

  bool get isOff => this == CompanionTeachPolicy.off;

  bool get isEnabled => this != CompanionTeachPolicy.off;

  /// Proactive pause→teach only in 伴学.
  bool get teachesProactively => isBanxue;

  bool get shouldProactiveTeach => teachesProactively;

  /// Silent enqueue for deferred batch only in 精讲.
  bool get recordsSilently => isJingjiang;

  bool get shouldSilentEnqueue => recordsSilently;

  /// ECS companion_mode when opening an immersive teach sheet from this policy.
  CompanionMode get companionSessionMode => switch (this) {
        CompanionTeachPolicy.banxue => CompanionMode.askAnytime,
        CompanionTeachPolicy.jingjiang => CompanionMode.dailyLesson,
        CompanionTeachPolicy.off => CompanionMode.askAnytime,
      };

  static CompanionTeachPolicy parse(String? raw) {
    final String v = (raw ?? '').trim().toLowerCase();
    if (v == 'banxue' ||
        v == '伴学' ||
        v == 'proactive' ||
        v == 'companion_study') {
      return CompanionTeachPolicy.banxue;
    }
    if (v == 'jingjiang' ||
        v == '精讲' ||
        v == 'batch' ||
        v == 'deferred') {
      return CompanionTeachPolicy.jingjiang;
    }
    if (v == 'off' ||
        v == 'none' ||
        v == '关闭' ||
        v == 'closed' ||
        v == 'disabled') {
      return CompanionTeachPolicy.off;
    }
    return CompanionTeachPolicy.off;
  }
}
