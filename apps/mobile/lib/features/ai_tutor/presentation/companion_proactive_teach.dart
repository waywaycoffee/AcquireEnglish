import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../player/presentation/player_mock_state.dart';
import '../domain/companion_teach_policy.dart';
import '../domain/companion_voice_intent.dart';
import '../domain/line_teachability.dart';
import 'companion_ball_controller.dart';
import 'immersive_tutor_launch.dart';

/// True when the learner wants to end the proactive teach turn.
///
/// Delegates to [parseCompanionVoiceIntent] (`stopTeach` / `understood`).
bool isCompanionStopPhrase(String raw) =>
    parseCompanionVoiceIntent(raw).endsTeachSession;

/// In-memory throttle for proactive teach opens.
class CompanionProactiveTeachGate {
  DateTime? _lastTeachAt;
  bool _sessionOpen = false;
  DateTime? _pauseBeganAt;

  bool get isSessionOpen => _sessionOpen;

  /// Call when playback pauses (video or TTS).
  void notePaused() {
    _pauseBeganAt ??= DateTime.now();
  }

  /// Call when playback resumes.
  void noteResumed() {
    _pauseBeganAt = null;
  }

  /// Whether an automatic (pause-driven) teach may start.
  bool canAutoStart({Duration cooldown = kBanxueTeachCooldown}) {
    if (_sessionOpen) return false;
    if (_lastTeachAt != null &&
        DateTime.now().difference(_lastTeachAt!) < cooldown) {
      return false;
    }
    final DateTime? began = _pauseBeganAt;
    if (began == null) return false;
    return DateTime.now().difference(began) >= kBanxueSignificantPause;
  }

  /// Ball / AI-explain / explicit「问我」— bypasses pause-duration check.
  bool canForceStart() {
    if (_sessionOpen) return false;
    // Explicit user intent: still respect a short cooldown to avoid double-tap.
    if (_lastTeachAt != null &&
        DateTime.now().difference(_lastTeachAt!) <
            const Duration(seconds: 8)) {
      return false;
    }
    return true;
  }

  void markStarted() {
    _sessionOpen = true;
    _lastTeachAt = DateTime.now();
  }

  void markEnded() {
    _sessionOpen = false;
  }

  @visibleForTesting
  void debugReset() {
    _lastTeachAt = null;
    _sessionOpen = false;
    _pauseBeganAt = null;
  }
}

final companionProactiveTeachGateProvider =
    Provider<CompanionProactiveTeachGate>((Ref ref) {
  return CompanionProactiveTeachGate();
});

/// Optional media hooks the global ball (or local orbs) can call into.
class CompanionMediaHostRegistry {
  Future<void> Function()? pauseVideo;
  Future<void> Function()? resumeVideo;
  Future<void> Function()? pauseReading;
  Future<void> Function()? resumeReading;

  ImmersiveTutorLaunchContext? Function()? currentVideoLaunch;
  ImmersiveTutorLaunchContext? Function()? currentReadingLaunch;

  void clearVideo() {
    pauseVideo = null;
    resumeVideo = null;
    currentVideoLaunch = null;
  }

  void clearReading() {
    pauseReading = null;
    resumeReading = null;
    currentReadingLaunch = null;
  }
}

final companionMediaHostRegistryProvider =
    Provider<CompanionMediaHostRegistry>((Ref ref) {
  return CompanionMediaHostRegistry();
});

CompanionTeachPolicy _policyOf(WidgetRef ref) =>
    ref.read(companionBallProvider).mode;

/// Pause video, open banxue teach sheet, optionally resume on 懂了/停止.
Future<CompanionTeachSessionResult?> openBanxueTeachForVideo(
  BuildContext context,
  WidgetRef ref, {
  required ImmersiveTutorLaunchContext launch,
  required Future<void> Function() pauseVideo,
  Future<void> Function()? resumeVideo,
  bool force = true,
  bool requireBanxuePolicy = true,
}) async {
  if (requireBanxuePolicy && !_policyOf(ref).shouldProactiveTeach) {
    return null;
  }

  final CompanionProactiveTeachGate gate =
      ref.read(companionProactiveTeachGateProvider);
  if (force ? !gate.canForceStart() : !gate.canAutoStart()) {
    return null;
  }

  final LineTeachability teach = assessLineTeachability(
    launch.contextExcerpt,
    chinese: launch.chinese,
  );
  // Auto pause interrupt: never open a sheet for filler cues.
  if (!force && !teach.shouldAutoExplain) {
    return null;
  }

  await pauseVideo();
  if (!context.mounted) return null;

  gate.markStarted();
  CompanionTeachSessionResult? result;
  try {
    result = await showImmersiveTutorSheet(
      context,
      launch: launch,
      proactiveTeach: true,
      autoExplain: teach.shouldAutoExplain,
      explainPrompt: teach.preferLightPrompt
          ? kBanxueLightExplainPrompt
          : kBanxueExplainPrompt,
    );
  } finally {
    gate.markEnded();
  }

  if (result == CompanionTeachSessionResult.stopped && resumeVideo != null) {
    await resumeVideo();
  }
  return result ?? CompanionTeachSessionResult.dismissed;
}

/// Pause reading TTS, open banxue teach sheet, optionally resume on 懂了/停止.
Future<CompanionTeachSessionResult?> openBanxueTeachForReading(
  BuildContext context,
  WidgetRef ref, {
  required ImmersiveTutorLaunchContext launch,
  required Future<void> Function() pauseReading,
  Future<void> Function()? resumeReading,
  bool force = true,
  bool requireBanxuePolicy = true,
}) async {
  if (requireBanxuePolicy && !_policyOf(ref).shouldProactiveTeach) {
    return null;
  }

  final CompanionProactiveTeachGate gate =
      ref.read(companionProactiveTeachGateProvider);
  if (force ? !gate.canForceStart() : !gate.canAutoStart()) {
    return null;
  }

  final LineTeachability teach = assessLineTeachability(
    launch.contextExcerpt,
    chinese: launch.chinese,
  );
  if (!force && !teach.shouldAutoExplain) {
    return null;
  }

  await pauseReading();
  if (!context.mounted) return null;

  gate.markStarted();
  CompanionTeachSessionResult? result;
  try {
    result = await showImmersiveTutorSheet(
      context,
      launch: launch,
      proactiveTeach: true,
      autoExplain: teach.shouldAutoExplain,
      explainPrompt: teach.preferLightPrompt
          ? kBanxueLightExplainPrompt
          : kBanxueExplainPrompt,
    );
  } finally {
    gate.markEnded();
  }

  if (result == CompanionTeachSessionResult.stopped && resumeReading != null) {
    await resumeReading();
  }
  return result ?? CompanionTeachSessionResult.dismissed;
}

/// Convenience: build video launch with banxue nearby radius (±3–5).
ImmersiveTutorLaunchContext banxueLaunchFromSubtitle({
  required PlayerSubtitleLine line,
  required String episodeId,
  List<PlayerSubtitleLine> allLines = const <PlayerSubtitleLine>[],
  int nearbyRadius = kBanxueNearbyRadius,
}) {
  return ImmersiveTutorLaunchContext.fromSubtitleLine(
    line: line,
    episodeId: episodeId,
    allLines: allLines,
    nearbyRadius: nearbyRadius.clamp(3, 5),
  );
}

/// Entry used by the system ball: teach current registered media host.
Future<CompanionTeachSessionResult?> openBanxueTeachFromRegisteredHost(
  BuildContext context,
  WidgetRef ref, {
  bool preferVideo = true,
}) async {
  if (!_policyOf(ref).shouldProactiveTeach) return null;
  final CompanionMediaHostRegistry host =
      ref.read(companionMediaHostRegistryProvider);

  if (preferVideo && host.currentVideoLaunch != null && host.pauseVideo != null) {
    final ImmersiveTutorLaunchContext? launch = host.currentVideoLaunch!();
    if (launch != null && launch.contextExcerpt.trim().isNotEmpty) {
      return openBanxueTeachForVideo(
        context,
        ref,
        launch: launch,
        pauseVideo: host.pauseVideo!,
        resumeVideo: host.resumeVideo,
        force: true,
      );
    }
  }

  if (host.currentReadingLaunch != null && host.pauseReading != null) {
    final ImmersiveTutorLaunchContext? launch = host.currentReadingLaunch!();
    if (launch != null && launch.contextExcerpt.trim().isNotEmpty) {
      return openBanxueTeachForReading(
        context,
        ref,
        launch: launch,
        pauseReading: host.pauseReading!,
        resumeReading: host.resumeReading,
        force: true,
      );
    }
  }

  return null;
}
