import 'companion_dialogue.dart';

enum VoiceQuality { unknown, quiet, weak, crowded, clear }

/// Peak levels from record, sampled about every 80 ms. A quality warning is
/// only a reason to ask for confirmation, never an identification of a voice.
class ReadingVoiceLevels {
  final _db = <double>[];

  void add(double level) {
    if (level.isNaN) return;
    _db.add(level.clamp(-100.0, 0.0));
  }

  VoiceQuality get quality {
    if (_db.length < 4) return VoiceQuality.unknown;
    final sorted = [..._db]..sort();
    if (sorted.length >= 12 && sorted.last < -70) return VoiceQuality.quiet;
    final speech = sorted[(sorted.length * .9).floor()];
    if (speech < -38) return VoiceQuality.weak;
    final floor = sorted[(sorted.length * .15).floor()];
    if (sorted.length >= 14 && (speech - floor < 11 || floor > -24)) {
      return VoiceQuality.crowded;
    }
    return VoiceQuality.clear;
  }
}

String? readingVoiceReview({
  required String transcript,
  required VoiceQuality quality,
  required String lastTeacher,
  bool alwaysConfirm = false,
}) {
  if (alwaysConfirm) return '请确认后发送';
  if (quality == VoiceQuality.crowded) return '背景声较强，请确认内容';
  if (quality == VoiceQuality.weak || quality == VoiceQuality.quiet) {
    return '声音有点轻，请确认内容';
  }
  if (reviewReadingTranscript(transcript)) return '我听对了吗？';
  final line = transcript
      .toLowerCase()
      .replaceAll(RegExp(r"[^a-z0-9一-龥]+"), ' ')
      .trim();
  final teacher = lastTeacher
      .toLowerCase()
      .replaceAll(RegExp(r"[^a-z0-9一-龥]+"), ' ')
      .trim();
  // Echo of a full prompt, not a child repeating a word or practicing a line.
  if (line.length >= 18 && line == teacher) return '像是老师的回声，请确认';
  if (RegExp(
    r'\b(?:um|uh|erm|hmm|you know|and then|because|or the|i mean)$',
  ).hasMatch(line)) {
    return '可能没听完整，请确认';
  }
  return null;
}
