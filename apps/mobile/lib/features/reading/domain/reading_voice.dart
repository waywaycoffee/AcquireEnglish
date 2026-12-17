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
    double speech = sorted[(sorted.length * .9).floor()];
    // A word at the end of several seconds of thinking can be shorter than
    // 10% of the take. Require two adjacent readings to ignore a button tap.
    for (int i = 1; i < _db.length && speech < -38; i++) {
      final double pair = _db[i] < _db[i - 1] ? _db[i] : _db[i - 1];
      if (pair > speech) speech = pair;
    }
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

String _normalized(String text) =>
    text.toLowerCase().replaceAll(_separators, ' ').trim();

final RegExp _questionStart = RegExp(
  '^(what|where|why|when|how|who|which|can|could|do|did|does|is|are|will|would) ',
);

bool _promptEcho(String line, String lastTeacher) {
  final String teacher = _normalized(lastTeacher);
  if (teacher.isEmpty) return false;
  if (line == teacher && line.length >= 18) return true;
  // A speaker tail can be transcribed together with the child's real reply.
  // Never strip guessed words. Review the intact transcript instead.
  final String prompt = lastTeacher.trim();
  if (!prompt.endsWith('?') && !prompt.endsWith('？')) return false;
  final String question = _normalized(
    prompt.substring(0, prompt.length - 1).split(RegExp('[.!?。！？]')).last,
  );
  if (_questionStart.hasMatch(question) &&
      question.split(' ').length >= 3 &&
      ' $line '.contains(' $question ')) {
    return true;
  }
  // A complete Chinese question may be picked up without a question mark.
  if (RegExp('[一-龥]{6,}').hasMatch(question) && line == question) return true;
  return line.split(' ').length >= 4 &&
      _questionStart.hasMatch(line) &&
      teacher.endsWith(' $line');
}

bool _mixedAside(String text) {
  if (!RegExp('[a-zA-Z]{2,}').hasMatch(text) ||
      !RegExp('[一-龥]{3,}').hasMatch(text)) {
    return false;
  }
  // Code switching is normal in class. Check only a second, separate clause
  // or recognisable broadcast chatter, never an embedded vocabulary question.
  if (RegExp('点赞关注|关注主播|感谢收看|欢迎来到直播间|记得订阅').hasMatch(text)) {
    return true;
  }
  if (asksForReadingHelp(text) ||
      readingIntent(text) == ReadingIntent.revision ||
      RegExp(
        '什么意思|意思是什么|怎么说|怎么读|中文|英文|英语|再说|再读|我觉得|我猜|答案是|我想说|我不确定|对不对|对吗',
      ).hasMatch(text)) {
    return false;
  }
  return RegExp(
    r'[a-zA-Z][.?!，,。！？、]+\s*[一-龥]{3,}|[一-龥]{3,}[.?!，,。！？、]+\s*[a-zA-Z]'
    r'|[a-zA-Z]\s*(?:妈妈|爸爸|奶奶|爷爷|哥哥|姐姐|快去)[一-龥]{3,}'
    r'|(?:妈妈|爸爸|奶奶|爷爷|哥哥|姐姐|快去)[一-龥]{3,}\s*[a-zA-Z]',
  ).hasMatch(text);
}

// An inner fragment followed by the same noun can indicate ASR clipping,
// e.g. “tripe pants” for “striped pants”. Require both edges to be missing.
bool _possibleClippedPhrase(String line, String source) {
  final List<String> said = line.split(' ');
  final List<String> page = source.split(' ');
  for (int i = 1; i < said.length; i++) {
    final String part = said[i - 1];
    if (part.length < 5 || said[i].length < 4 || page.contains(part)) continue;
    for (int j = 1; j < page.length; j++) {
      if (page[j] != said[i]) continue;
      final String whole = page[j - 1];
      if (whole.length == part.length + 2 &&
          whole.substring(1, whole.length - 1) == part)
        return true;
    }
  }
  return false;
}

String? readingVoiceReview({
  required String transcript,
  required VoiceQuality quality,
  required String lastTeacher,
  bool alwaysConfirm = false,
  bool expectChinese = false,
  String pageText = '',
}) {
  if (alwaysConfirm) return '请确认后发送';
  if (quality == VoiceQuality.crowded) return '背景声较强，请确认内容';
  if (quality == VoiceQuality.weak || quality == VoiceQuality.quiet) {
    return '声音有点轻，请确认内容';
  }
  final String line = _normalized(transcript);
  if (line.isEmpty || line.split(' ').every(_filler.hasMatch)) {
    return '没听清，确认后发送';
  }
  // Never silently substitute a book answer for what the learner said.
  // A clipped negative is a valid answer to "Do you ...?", but very
  // unlikely to complete a wh-question.
  final String question = _normalized(lastTeacher.split(RegExp(r'[.!]')).last);
  if (RegExp(r'^(?:i|we) (?:don t|didn t|can t)$').hasMatch(line) &&
      RegExp(r'^(?:what|which|where|when|why|who|how) ').hasMatch(question)) {
    return '可能没听完整，请确认';
  }
  if (RegExp(r'^(i|we|he|she|they|it|you) \1 ').hasMatch(line)) {
    return '开头听到了重复的词，请确认';
  }
  if (pageText.isNotEmpty &&
      !expectChinese &&
      _possibleClippedPhrase(line, _normalized(pageText))) {
    return '这个词组可能没听清，请确认';
  }
  if (_promptEcho(line, lastTeacher)) return '像是老师的回声，请确认';
  if (_mixedAside(transcript)) return '可能录到了旁边的声音，请确认';
  // A bilingual response or a request to switch language is expected in
  // oral practice. Keep the actual words for signal, filler and echo checks.
  if (!expectChinese && reviewReadingTranscript(transcript)) {
    final ReadingIntent intent = readingIntent(transcript);
    final bool shortCommand =
        intent == ReadingIntent.change &&
        RegExp(r'^(换一个|换个问题|换一个问题|下一题|跳过)$').hasMatch(line);
    if (intent != ReadingIntent.pause && !shortCommand) {
      return '我听对了吗？';
    }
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

/// Measure 20 ms windows of mono 16 kHz PCM, ignoring DC offset. Keep all
/// the audio between the first and last possible phonemes, including pauses.
Pcm16MonoAudio _prepareSignal(Pcm16MonoAudio audio, VoiceQuality quality) {
  const int frame = Pcm16MonoAudio.expectedSampleRate ~/ 50;
  const int quiet = frame * 90 * 90;
  const int weak = frame * 260 * 260;
  final ByteData data = ByteData.sublistView(audio.bytes);
  final List<int> power = <int>[];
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
    power.add(squares - sum * sum ~/ frame);
  }
  // Three audible frames in 100 ms tolerate a brief unvoiced consonant.
  // Three stray clicks across a long recording cannot satisfy this test.
  bool burst(int threshold) {
    int count = 0;
    for (int i = 0; i < power.length; i++) {
      if (power[i] > threshold) count++;
      if (i >= 5 && power[i - 5] > threshold) count--;
      if (count >= 3) return true;
    }
    return false;
  }

  if (!burst(quiet)) throw const ReadingNoSpeech();
  final List<int> sorted = <int>[...power]..sort();
  final int floor = sorted[power.length ~/ 5];
  final int median = sorted[power.length ~/ 2];
  final bool stable = floor > quiet && median * 2 <= floor * 3;
  final bool sustained = audio.durationMs >= 1200;
  // Require an unusually flat envelope to suppress stronger steady hum.
  // A soft answer over a weak bed still merits review if it crosses either
  // the relative or the absolute threshold.
  final bool hum = sorted.last * 4 <= sorted.first * 5;
  if (sustained &&
      stable &&
      (hum || (floor <= weak && !burst(2 * floor) && !burst(weak)))) {
    throw const ReadingNoSpeech();
  }

  // A constant fan can be louder than an absolute silence threshold.
  // Only trim that bed if a distinct foreground burst rises at least 6 dB
  // above it. Do not gate within the utterance or boost background voices.
  final bool aboveBed = sustained && stable && burst(4 * floor);
  if (!aboveBed && (quality != VoiceQuality.clear || stable)) return audio;
  final int margin = aboveBed ? floor * 2 : quiet;
  final int first = power.indexWhere((int value) => value > margin);
  final int last = power.lastIndexWhere((int value) => value > margin);
  final int start = (first - 8).clamp(0, power.length) * frame * 2;
  final int end = last + 11 >= power.length
      ? audio.bytes.length
      : (last + 11) * frame * 2;
  if (end - start < 15 * frame * 2) return audio;
  return Pcm16MonoAudio(
    bytes: Uint8List.sublistView(audio.bytes, start, end),
    sampleRate: audio.sampleRate,
  );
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
  final Pcm16MonoAudio selected = _prepareSignal(audio, quality);
  return (filename: 'answer.wav', bytes: selected.toWav());
}
