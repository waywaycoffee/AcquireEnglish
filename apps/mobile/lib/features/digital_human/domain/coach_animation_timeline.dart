/// Fixed character states; speech timing comes from the audio playback clock.
enum CoachMotion { idle, listening, thinking, speaking, encouraging }

enum CoachViseme { closed, open, wide, rounded, teeth }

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

/// GIF-like atlas playback from the existing 3×3 action sheet.
///
/// Cells (row-major): 0 closed · 1 open · 2 wide · 3 rounded · 4 playful ·
/// 5 blink · 6 listen · 7 think · 8 encourage. [phase] is 0..1 from the stage
/// pulse (often ping-pong); we walk each motion's frame sequence for continuity
/// instead of freezing on a single still.
int coachAtlasFrame({
  required CoachMotion motion,
  required CoachViseme mouth,
  required double phase,
}) {
  switch (motion) {
    case CoachMotion.speaking:
      // Mouth timeline owns lip beats; map each viseme to its atlas cell.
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
      return _phasePick(const <int>[7, 4, 7, 0], phase);
    case CoachMotion.encouraging:
      return _phasePick(const <int>[8, 2, 8], phase);
    case CoachMotion.listening:
      return _phasePick(const <int>[6, 0, 6, 4], phase);
    case CoachMotion.idle:
      // Soft blink + glance loop — keeps the coach alive between turns.
      return _phasePick(const <int>[0, 0, 5, 0, 6, 0], phase);
  }
}

int _phasePick(List<int> frames, double phase) {
  if (frames.isEmpty) {
    return 0;
  }
  if (frames.length == 1) {
    return frames.first;
  }
  final double t = phase.isNaN ? 0.0 : phase.clamp(0.0, 1.0);
  final int idx =
      (t * (frames.length - 1)).round().clamp(0, frames.length - 1);
  return frames[idx];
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
  /// Closed beats alternate with open/wide/rounded so lips walk the atlas
  /// like a short GIF instead of flipping a single still.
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
    bool open = true;
    int openIdx = 0;
    while (startMs < totalMs) {
      final int endMs = (startMs + beatMs).clamp(0, totalMs);
      if (endMs > startMs) {
        cues.add(
          CoachMouthCue(
            startMs: startMs,
            endMs: endMs,
            shape: open
                ? openShapes[openIdx % openShapes.length]
                : CoachViseme.closed,
          ),
        );
      }
      if (open) {
        openIdx++;
      }
      startMs = endMs;
      open = !open;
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
