import 'dart:math' as math;
import 'dart:typed_data';

import 'shadow_word_overlap.dart';

class PronunciationAssessmentTarget {
  const PronunciationAssessmentTarget({
    required this.text,
    required this.videoSource,
    required this.startMs,
    required this.endMs,
    required this.videoDuration,
  });

  /// Word-card speak stage: SOE scores [text] without extracting video audio.
  factory PronunciationAssessmentTarget.wordOnly(String word) {
    return PronunciationAssessmentTarget(
      text: word.trim(),
      videoSource: '',
      startMs: 0,
      endMs: 0,
      videoDuration: Duration.zero,
    );
  }

  final String text;
  final String videoSource;
  final int startMs;
  final int endMs;
  final Duration videoDuration;

  bool get hasVideoClip => videoSource.trim().isNotEmpty;

  String? get validationError {
    if (text.trim().isEmpty || !_containsEnglish(text)) {
      return hasVideoClip ? '当前句没有可评测的英文字幕。' : '没有可评测的英文单词。';
    }
    if (wordCount > 120) return '这句超过 120 个英文单词，暂不支持评测。';
    if (!hasVideoClip) return null;
    if (startMs < 0 || endMs <= startMs) return '字幕时间无效，暂时无法评测。';
    if (videoDuration <= Duration.zero) return '视频时长暂不可用。';
    if (startMs >= videoDuration.inMilliseconds) return '字幕超出视频范围。';
    if (endMs - startMs > 60000) return '单句片段超过 60 秒，暂不支持评测。';
    return null;
  }

  int get wordCount =>
      RegExp("[A-Za-z]+(?:['’][A-Za-z]+)?").allMatches(text).length;

  int get evaluationMode => wordCount > 30 ? 2 : 1;

  static bool _containsEnglish(String value) =>
      RegExp('[A-Za-z]').hasMatch(value);
}

class PronunciationCredentials {
  const PronunciationCredentials({
    this.appId = '',
    this.secretId = '',
    this.secretKey = '',
  });

  final String appId;
  final String secretId;
  final String secretKey;

  bool get isComplete =>
      appId.trim().isNotEmpty &&
      secretId.trim().isNotEmpty &&
      secretKey.trim().isNotEmpty;

  PronunciationCredentials copyWith({
    String? appId,
    String? secretId,
    String? secretKey,
  }) {
    return PronunciationCredentials(
      appId: appId ?? this.appId,
      secretId: secretId ?? this.secretId,
      secretKey: secretKey ?? this.secretKey,
    );
  }
}

class PronunciationPhoneResult {
  const PronunciationPhoneResult({
    required this.phone,
    required this.referencePhone,
    this.accuracy,
  });

  final String phone;
  final String referencePhone;
  final double? accuracy;
}

class PronunciationWordResult {
  const PronunciationWordResult({
    required this.word,
    required this.referenceWord,
    required this.matchTag,
    this.accuracy,
    this.phones = const [],
  });

  final String word;
  final String referenceWord;
  final List<PronunciationPhoneResult> phones;
  final int matchTag;

  String get shadowingFeedback => switch (matchTag) {
    1 => '多读',
    2 => '漏读',
    3 => '错读',
    4 => '未录入',
    _ => accuracy != null && accuracy! < 60 ? '发音需练习' : '',
  };
  final double? accuracy;

  bool get isShadowingError =>
      matchTag == 2 ||
      matchTag == 3 ||
      (matchTag == 0 && accuracy != null && accuracy! < 60);
}

class PronunciationAssessmentResult {
  const PronunciationAssessmentResult({
    this.suggestedScore,
    this.accuracy,
    this.fluency,
    this.completion,
    this.words = const <PronunciationWordResult>[],
  });

  final double? suggestedScore;
  final double? accuracy;
  final double? fluency;
  final double? completion;
  final List<PronunciationWordResult> words;

  int? get shadowingScore => scoreForReference('');

  int? scoreForReference(String reference) {
    final double? score = suggestedScore ?? accuracy;
    if (score == null) return null;
    final count = ShadowWordOverlap.tokenize(
      reference.replaceAll('’', "'"),
    ).length;
    final coverage = count == 0
        ? 1.0
        : 1 - referenceErrors(reference).length / count;
    return score.clamp(0, math.min(completion ?? 1, coverage) * 100).round();
  }

  Map<int, int> referenceErrors(String reference) {
    final tokens = ShadowWordOverlap.tokenize(reference.replaceAll('’', "'"));
    final errors = <int, int>{};
    final aligned = words.where((word) => word.matchTag != 1).toList();
    if (aligned.length == tokens.length) {
      return {
        for (var i = 0; i < aligned.length; i++)
          if (aligned[i].isShadowingError) i: aligned[i].matchTag == 2 ? 2 : 3,
      };
    }
    var next = 0;
    for (final word in aligned) {
      if (next >= tokens.length) break;
      final expected = ShadowWordOverlap.tokenize(
        word.referenceWord.replaceAll('’', "'"),
      );
      if (expected.length != 1) continue;
      final index = tokens.indexOf(expected.single, next);
      if (index < 0) continue;
      if (word.isShadowingError) errors[index] = word.matchTag == 2 ? 2 : 3;
      next = index + 1;
    }
    return errors;
  }

  Set<String> get weakWords => {
    for (final word in words)
      if (word.isShadowingError || word.phones.any((p) => (p.accuracy ?? 100) < 60))
        if (word.referenceWord.trim().isNotEmpty)
          word.referenceWord.trim().toLowerCase(),
  };

  /// Phrase one practice suggestion using only the assessment evidence.
  /// Spoken text inferred from SOE word alignment (for learner-facing recap).
  String learnerTranscript() {
    if (words.isEmpty) return '';
    final List<String> parts = <String>[];
    for (final PronunciationWordResult word in words) {
      if (word.matchTag == 2) continue;
      final String spoken = word.word.trim();
      if (spoken.isNotEmpty) {
        parts.add(spoken);
      } else if (word.matchTag != 3) {
        final String reference = word.referenceWord.trim();
        if (reference.isNotEmpty) parts.add(reference);
      }
    }
    return parts.join(' ');
  }

  /// Short coaching line matching the shadowing score sheet reference UX.
  String? shadowingMatchSummary() {
    if (words.any((PronunciationWordResult w) => w.matchTag == 2)) {
      return '有漏读的词，建议放慢语速读全';
    }
    if (words.any((PronunciationWordResult w) => w.matchTag == 3)) {
      return '部分单词读错，请对照参考文本再练一遍';
    }
    if (words.any((PronunciationWordResult w) => w.matchTag == 1)) {
      return '有多读的词，注意只读参考句';
    }
    return shadowingTip();
  }

  String? shadowingTip() {
    final PronunciationWordResult? issue = words
        .where((word) => word.isShadowingError && word.referenceWord.trim().isNotEmpty)
        .firstOrNull;
    if (issue != null) {
      final String word = issue.referenceWord.trim();
      return switch (issue.matchTag) {
        2 => '这次漏读了「$word」。先听一遍原声，再把这个词连进整句。',
        3 => '「$word」读得和原句不一致。重听这一小段，再跟读一遍。',
        _ => '「$word」的发音还可以练一练。先跟原声读这个词，再读整句。',
      };
    }
    if (fluency != null && fluency! < 0.7) {
      return '再听一遍原声，留意哪里停顿。先分成短段跟读，再连起来。';
    }
    if (words.isNotEmpty && fluency != null && fluency! >= 0.85) {
      return '这句读得比较流畅。可以再跟原声读一遍，听听重音是否一致。';
    }
    return null;
  }

  static PronunciationAssessmentResult? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final Map<String, Object?> value = <String, Object?>{
      for (final MapEntry<Object?, Object?> entry in raw.entries)
        if (entry.key is String) entry.key! as String: entry.value,
    };
    double? number(Object? field, {double? max}) {
      if (field is! num) return null;
      final double parsed = field.toDouble();
      if (!parsed.isFinite || parsed < 0 || (max != null && parsed > max)) {
        return null;
      }
      return parsed;
    }

    // Client SOE payload uses SuggestedScore; ECS /api/pronunciation/evaluate
    // returns lowercase score / accuracy / fluency / completion.
    final double? score = number(
      value['SuggestedScore'] ?? value['score'],
      max: 100,
    );
    final double? accuracy = number(
      value['PronAccuracy'] ?? value['accuracy'],
      max: 100,
    );
    final double? fluency = number(
      value['PronFluency'] ?? value['fluency'],
      max: 1,
    );
    final double? completion = number(
      value['PronCompletion'] ?? value['completion'],
      max: 1,
    );
    final List<PronunciationWordResult> words = <PronunciationWordResult>[];
    final Object? rawWords = value['Words'] ?? value['words'];
    if (rawWords is List) {
      for (final Object? item in rawWords) {
        if (item is! Map) continue;
        final Object? rawTag = item['MatchTag'] ?? item['match_tag'];
        final int tag = rawTag is num ? rawTag.toInt() : -1;
        final Object? rawWord = item['Word'] ?? item['word'];
        final Object? rawReference =
            item['ReferenceWord'] ?? item['reference_word'] ?? rawWord;
        final Object? rawPhones = item['PhoneInfos'] ?? item['phones'];
        final List<PronunciationPhoneResult> phones = [];
        if (rawPhones is List) {
          for (final Object? entry in rawPhones) {
            if (entry is! Map) continue;
            final phone = (entry['Phone'] ?? entry['phone'])?.toString().trim() ?? '';
            final reference =
                (entry['ReferencePhone'] ?? entry['reference_phone'])?.toString().trim() ?? '';
            if (phone.isEmpty && reference.isEmpty) continue;
            phones.add(PronunciationPhoneResult(
              phone: phone,
              referencePhone: reference,
              accuracy: number(entry['PronAccuracy'] ?? entry['accuracy'], max: 100),
            ));
          }
        }
        words.add(
          PronunciationWordResult(
            word: rawWord is String ? rawWord : (rawWord?.toString().trim() ?? ''),
            referenceWord: rawReference is String
                ? rawReference
                : (rawReference?.toString().trim() ?? ''),
            matchTag: tag,
            phones: List.unmodifiable(phones),
            accuracy: number(
              item['PronAccuracy'] ?? item['accuracy'],
              max: 100,
            ),
          ),
        );
      }
    }
    if (score == null &&
        accuracy == null &&
        fluency == null &&
        completion == null &&
        words.isEmpty) {
      return null;
    }
    return PronunciationAssessmentResult(
      suggestedScore: score,
      accuracy: accuracy,
      fluency: fluency,
      completion: completion,
      words: List<PronunciationWordResult>.unmodifiable(words),
    );
  }
}

class Pcm16MonoAudio {
  const Pcm16MonoAudio({required this.bytes, required this.sampleRate});

  factory Pcm16MonoAudio.parseWav(Uint8List wav) {
    if (wav.length < 12 ||
        String.fromCharCodes(wav.sublist(0, 4)) != 'RIFF' ||
        String.fromCharCodes(wav.sublist(8, 12)) != 'WAVE') {
      throw const FormatException('Unsupported WAV file');
    }
    final ByteData data = ByteData.sublistView(wav);
    int? sampleRate;
    int? channels;
    int? bitsPerSample;
    int? format;
    Uint8List? pcm;
    int offset = 12;
    while (offset + 8 <= wav.length) {
      final String id = String.fromCharCodes(wav.sublist(offset, offset + 4));
      final int size = data.getUint32(offset + 4, Endian.little);
      final int start = offset + 8;
      final int end = start + size;
      if (end > wav.length) throw const FormatException('Invalid WAV chunk');
      if (id == 'fmt ' && size >= 16) {
        format = data.getUint16(start, Endian.little);
        channels = data.getUint16(start + 2, Endian.little);
        sampleRate = data.getUint32(start + 4, Endian.little);
        bitsPerSample = data.getUint16(start + 14, Endian.little);
      } else if (id == 'data') {
        pcm = Uint8List.fromList(wav.sublist(start, end));
      }
      offset = end + (size.isOdd ? 1 : 0);
    }
    if (format != 1 ||
        channels != 1 ||
        bitsPerSample != 16 ||
        sampleRate == null ||
        pcm == null) {
      throw const FormatException('WAV must contain PCM16 mono audio');
    }
    if (sampleRate != expectedSampleRate) {
      throw const FormatException('WAV sample rate must be 16000 Hz');
    }
    return Pcm16MonoAudio(bytes: pcm, sampleRate: sampleRate);
  }

  static const int expectedSampleRate = 16000;

  final Uint8List bytes;
  final int sampleRate;

  int get durationMs =>
      sampleRate <= 0 ? 0 : (bytes.length * 1000) ~/ (sampleRate * 2);

  /// Discards only leading quiet audio. Internal pauses and real timing remain.
  /// Three active 10 ms frames reject isolated clicks; 20 ms of pre-roll
  /// protects the beginning of soft consonants. This is energy gating, not ASR.
  Pcm16MonoAudio trimLeadingSilence() {
    final int count = bytes.length ~/ 2;
    final int frame = math.max(1, sampleRate ~/ 100);
    final ByteData data = ByteData.sublistView(bytes);
    int activeFrames = 0;
    for (int start = 0; start + frame <= count; start += frame) {
      double squares = 0;
      for (int i = start; i < start + frame; i++) {
        final int sample = data.getInt16(i * 2, Endian.little);
        squares += sample * sample;
      }
      activeFrames = squares / frame > 90000 ? activeFrames + 1 : 0;
      if (activeFrames >= 3) {
        final int first = math.max(0, start - frame * 4);
        if (first == 0) return this;
        return Pcm16MonoAudio(
          bytes: Uint8List.sublistView(bytes, first * 2, count * 2),
          sampleRate: sampleRate,
        );
      }
    }
    return Pcm16MonoAudio(bytes: Uint8List(0), sampleRate: sampleRate);
  }

  /// Drops the release tail: every hold ends with a stretch of silence that
  /// only costs upload and evaluation time. 200 ms is kept as a safety margin.
  Pcm16MonoAudio trimTrailingSilence() {
    final int count = bytes.length ~/ 2;
    final int frame = math.max(1, sampleRate ~/ 100);
    final ByteData data = ByteData.sublistView(bytes);
    int lastActiveEnd = 0;
    for (int start = 0; start + frame <= count; start += frame) {
      double squares = 0;
      for (int i = start; i < start + frame; i++) {
        final int sample = data.getInt16(i * 2, Endian.little);
        squares += sample * sample;
      }
      if (squares / frame > 90000) lastActiveEnd = start + frame;
    }
    if (lastActiveEnd == 0) {
      return Pcm16MonoAudio(bytes: Uint8List(0), sampleRate: sampleRate);
    }
    final int keep = math.min(count, lastActiveEnd + frame * 20);
    if (keep >= count) return this;
    return Pcm16MonoAudio(
      bytes: Uint8List.sublistView(bytes, 0, keep * 2),
      sampleRate: sampleRate,
    );
  }

  /// Trims both ends; use before upload or evaluation.
  Pcm16MonoAudio trimSilence() => trimLeadingSilence().trimTrailingSilence();

  bool get hasSpeechEnergy {
    if (bytes.length < sampleRate * 2 ~/ 5) return false;
    final int sampleCount = bytes.length ~/ 2;
    final int windowSize = sampleRate ~/ 5;
    int activeWindows = 0;
    int windowCount = 0;
    int maximum = 0;
    final ByteData data = ByteData.sublistView(bytes);
    for (int start = 0; start < sampleCount; start += windowSize) {
      final int end = (start + windowSize).clamp(0, sampleCount);
      double squares = 0;
      for (int i = start; i < end; i++) {
        final int sample = data.getInt16(i * 2, Endian.little);
        final int magnitude = sample.abs();
        if (magnitude > maximum) maximum = magnitude;
        squares += sample * sample;
      }
      if (end > start && (squares / (end - start)) > 90000) activeWindows++;
      windowCount++;
    }
    return maximum >= 700 &&
        windowCount > 0 &&
        activeWindows / windowCount >= 0.03;
  }

  List<double> get waveform {
    if (bytes.length < 2) return const <double>[];
    const int buckets = 192;
    final int count = bytes.length ~/ 2;
    final int window = (count / buckets).ceil();
    final ByteData data = ByteData.sublistView(bytes);
    final List<double> values = <double>[];
    for (int start = 0; start < count; start += window) {
      final int end = (start + window).clamp(0, count);
      double squares = 0;
      for (int i = start; i < end; i++) {
        final int sample = data.getInt16(i * 2, Endian.little);
        squares += sample * sample;
      }
      values.add(end == start ? 0 : math.sqrt(squares / (end - start)) / 32768);
      if (values.length == buckets) break;
    }
    return List<double>.unmodifiable(values);
  }

  Uint8List toWav() {
    final int dataLength = bytes.length - (bytes.length % 2);
    final ByteData header = ByteData(44);
    void writeText(int offset, String text) {
      for (int i = 0; i < text.length; i++) {
        header.setUint8(offset + i, text.codeUnitAt(i));
      }
    }

    writeText(0, 'RIFF');
    writeText(8, 'WAVE');
    writeText(12, 'fmt ');
    writeText(36, 'data');
    header
      ..setUint32(4, 36 + dataLength, Endian.little)
      ..setUint32(16, 16, Endian.little)
      ..setUint16(20, 1, Endian.little)
      ..setUint16(22, 1, Endian.little)
      ..setUint32(24, sampleRate, Endian.little)
      ..setUint32(28, sampleRate * 2, Endian.little)
      ..setUint16(32, 2, Endian.little)
      ..setUint16(34, 16, Endian.little)
      ..setUint32(40, dataLength, Endian.little);
    return Uint8List.fromList(<int>[
      ...header.buffer.asUint8List(),
      ...bytes.take(dataLength),
    ]);
  }
}
