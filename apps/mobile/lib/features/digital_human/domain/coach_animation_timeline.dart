/// Fixed character states; speech timing comes from the audio playback clock.
enum CoachMotion {
  idle,
  listening,
  thinking,
  speaking,
  encouraging,
  /// Surprise / celebration (atlas playful cell) after a strong follow-read.
  celebrating,
}

enum CoachViseme { closed, open, wide, rounded, teeth }

/// Follow-read score → one-shot atlas pose (intent-driven, not a GIF loop).
///
/// Success / pass → [CoachMotion.celebrating] (surprise).
/// Fail / low score → [CoachMotion.encouraging] (supportive).
CoachMotion coachFollowReadReactionMotion({required bool passed}) {
  return passed ? CoachMotion.celebrating : CoachMotion.encouraging;
}

/// Prefer celebrate on pass or 2–3 stars; otherwise supportive encourage.
CoachMotion coachFollowReadReactionForScore({
  required double score,
  required bool passed,
}) {
  if (passed || score >= 70) return CoachMotion.celebrating;
  return CoachMotion.encouraging;
}

class CoachMouthCue {
  const CoachMouthCue({
    required this.startMs,
    required this.endMs,
    required this.shape,
  });
  final int startMs;
  final int endMs;
  final CoachViseme shape;
}

/// Intent → single atlas cell (or mouth cell while speaking).
///
/// Cells (row-major): 0 closed · 1 open · 2 wide · 3 rounded · 4 playful ·
/// 5 blink · 6 listen · 7 think · 8 encourage.
///
/// Coach / dialog FSM owns which [motion] is active (listen while the learner
/// speaks, think while processing, encourage on praise, celebrate on pass,
/// speaking while TTS plays). Non-speech intents hold their pose — no
/// pulse-driven GIF loop. [phase] is kept for API compatibility (stage
/// scale/glow) and ignored here.
int coachAtlasFrame({
  required CoachMotion motion,
  required CoachViseme mouth,
  required double phase,
}) {
  // [phase] reserved for callers that still drive stage pulse/glow.
  assert(phase.isFinite || phase.isNaN);
  switch (motion) {
    case CoachMotion.speaking:
      switch (mouth) {
        case CoachViseme.closed:
          return 0;
        case CoachViseme.open:
          return 1;
        case CoachViseme.wide:
          return 2;
        case CoachViseme.rounded:
          return 3;
        case CoachViseme.teeth:
          return 4;
      }
    case CoachMotion.thinking:
      return 7;
    case CoachMotion.encouraging:
      return 8;
    case CoachMotion.celebrating:
      // Playful / surprise cell — distinct from supportive encourage (8).
      return 4;
    case CoachMotion.listening:
      return 6;
    case CoachMotion.idle:
      return 0;
  }
}

/// Accepts timestamped mouth shapes from TTS/phoneme alignment. It deliberately
/// does not infer synchronization from an idle animation or wall-clock timer.
class CoachAnimationTimeline {
  CoachAnimationTimeline(Iterable<CoachMouthCue> cues)
    : cues = List<CoachMouthCue>.unmodifiable(cues) {
    int previousEnd = 0;
    for (final CoachMouthCue cue in this.cues) {
      if (cue.startMs < previousEnd || cue.endMs <= cue.startMs) {
        throw ArgumentError(
          'Mouth cues must be ordered, non-overlapping and positive.',
        );
      }
      previousEnd = cue.endMs;
    }
  }

  /// While TTS plays, walk open → wide → rounded like a short GIF.
  ///
  /// Never schedules [CoachViseme.closed] mid-utterance — a closed hold while
  /// audio is audible looks like a mute still. Closed returns only via
  /// [mouthAt] when [playing] is false.
  factory CoachAnimationTimeline.estimate(String text, Duration duration) {
    final int totalMs = duration.inMilliseconds.clamp(400, 20000);
    final int beatMs = text.trim().length > 80 ? 160 : 200;
    const List<CoachViseme> openShapes = <CoachViseme>[
      CoachViseme.open,
      CoachViseme.wide,
      CoachViseme.rounded,
    ];
    final List<CoachMouthCue> cues = <CoachMouthCue>[];
    int startMs = 0;
    int openIdx = 0;
    while (startMs < totalMs) {
      final int endMs = (startMs + beatMs).clamp(0, totalMs);
      if (endMs > startMs) {
        cues.add(
          CoachMouthCue(
            startMs: startMs,
            endMs: endMs,
            shape: openShapes[openIdx % openShapes.length],
          ),
        );
      }
      startMs = endMs;
      openIdx++;
    }
    if (cues.isEmpty) {
      cues.add(
        CoachMouthCue(startMs: 0, endMs: totalMs, shape: CoachViseme.open),
      );
    }
    return CoachAnimationTimeline(cues);
  }

  final List<CoachMouthCue> cues;
  CoachViseme mouthAt(Duration audioPosition, {required bool playing}) {
    if (!playing || audioPosition.isNegative) return CoachViseme.closed;
    final int ms = audioPosition.inMilliseconds;
    for (final CoachMouthCue cue in cues) {
      if (ms < cue.startMs) break;
      if (ms < cue.endMs) return cue.shape;
    }
    return CoachViseme.closed;
  }
}

/// Pulse/phase fallback when no text timeline is wired (e.g. reply audio).
///
/// Maps stage pulse 0..1 across open → wide → rounded — never closed.
CoachViseme coachApproxSpeakingMouth(double phase) {
  const List<CoachViseme> shapes = <CoachViseme>[
    CoachViseme.open,
    CoachViseme.wide,
    CoachViseme.rounded,
  ];
  final double t = phase.isNaN ? 0.0 : phase.clamp(0.0, 1.0);
  final int idx = (t * shapes.length).floor().clamp(0, shapes.length - 1);
  return shapes[idx];
}
