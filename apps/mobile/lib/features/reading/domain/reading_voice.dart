import 'dart:typed_data';

import '../../player/domain/pronunciation_assessment.dart' show Pcm16MonoAudio;
import 'companion_dialogue.dart';

enum VoiceQuality { unknown, quiet, weak, crowded, clear }

/// Peak levels from record, sampled about every 80 ms. A quality warning is
/// only a reason to ask for confirmation, never an identification of a voice.
class ReadingVoiceLevels {
  final List<double> _db = <double>[];

  void add(double level) {
    if (level.isNaN) return;
    _db.add(level.clamp(-100.0, 0.0));
  }

  VoiceQuality get quality {
    if (_db.length < 4) return VoiceQuality.unknown;
    final List<double> sorted = <double>[..._db]..sort();
    if (sorted.length >= 12 && sorted.last < -70) return VoiceQuality.quiet;
    final double speech = sorted[(sorted.length * .9).floor()];
    if (speech < -38) return VoiceQuality.weak;
    final double floor = sorted[(sorted.length * .15).floor()];
    if (sorted.length >= 14 && (speech - floor < 11 || floor > -24)) {
      return VoiceQuality.crowded;
    }
    return VoiceQuality.clear;
  }
}

final RegExp _separators = RegExp('[^a-z0-9一-龥]+');
final RegExp _filler = RegExp(r'^(?:[嗯呃啊唔]+|u+h+|u+m+|h*m{2,}|erm+)$');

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
  final String line = transcript
      .toLowerCase()
      .replaceAll(_separators, ' ')
      .trim();
  if (line.isEmpty || line.split(' ').every(_filler.hasMatch)) {
    return '没听清，确认后发送';
  }
  if (reviewReadingTranscript(transcript)) return '我听对了吗？';
  final String teacher = lastTeacher
      .toLowerCase()
      .replaceAll(_separators, ' ')
      .trim();
  // Echo of a full prompt, not a child repeating a word or practicing a line.
  if (line.length >= 18 &&
      (line == teacher ||
          (lastTeacher.trim().endsWith('?') &&
              line.split(' ').length >= 4 &&
              RegExp(
                '^(what|where|why|when|how|who|which|can|do|does|is|are) ',
              ).hasMatch(line) &&
              teacher.endsWith(' $line')))) {
    return '像是老师的回声，请确认';
  }
  if (RegExp(
    r'\b(?:um|uh|erm|hmm|you know|and then|because|or the|i mean)$',
  ).hasMatch(line)) {
    return '可能没听完整，请确认';
  }
  return null;
}

/// No usable signal. The reader handles this before starting a network request.
class ReadingNoSpeech extends FormatException {
  const ReadingNoSpeech() : super('No speech detected');
}

/// Match the server's three audible 20 ms frames at 16 kHz. The 80 ms meter
/// can miss a short answer or mistake a tap for a word. Remove any DC bias
/// and keep very short answers, even near the end of a long recording.
bool _hasReadingSignal(Pcm16MonoAudio audio) {
  const int frame = Pcm16MonoAudio.expectedSampleRate ~/ 50;
  const int quiet = frame * 90 * 90;
  const int weak = frame * 260 * 260;
  final ByteData data = ByteData.sublistView(audio.bytes);
  int active = 0;
  int peak = 0;
  int floor = weak;
  for (
    int offset = 0;
    offset + frame * 2 <= data.lengthInBytes;
    offset += frame * 2
  ) {
    int sum = 0;
    int squares = 0;
    for (int i = offset; i < offset + frame * 2; i += 2) {
      final int sample = data.getInt16(i, Endian.little);
      sum += sample;
      squares += sample * sample;
    }
    final int energy = squares - sum * sum ~/ frame;
    if (energy > quiet) active++;
    if (energy > peak) peak = energy;
    if (energy < floor) floor = energy;
    // Only treat a sustained, weak noise bed as silence when the entire
    // recording stays within 3 dB. Any meaningful change warrants review.
    if (active >= 3 &&
        (audio.durationMs < 1200 || peak > weak || peak >= 2 * floor)) {
      return true;
    }
  }
  return false;
}

/// Use a standard PCM header. Leave ambiguous speech intact for review.
({String filename, Uint8List bytes}) readingUpload(
  Uint8List recording,
  VoiceQuality quality,
) {
  if (recording.length < 4 ||
      String.fromCharCodes(recording.take(4)) != 'RIFF') {
    return (filename: 'answer.m4a', bytes: recording);
  }
  final Pcm16MonoAudio audio = Pcm16MonoAudio.parseWav(recording);
  if (audio.durationMs < 200 || audio.durationMs > 60000) {
    throw const FormatException('Invalid recording duration');
  }
  if (!_hasReadingSignal(audio)) throw const ReadingNoSpeech();
  final Pcm16MonoAudio clipped = quality == VoiceQuality.clear
      ? audio.trimSilence()
      : audio;
  final Pcm16MonoAudio selected =
      clipped.durationMs >= 300 && clipped.hasSpeechEnergy ? clipped : audio;
  return (filename: 'answer.wav', bytes: selected.toWav());
}
