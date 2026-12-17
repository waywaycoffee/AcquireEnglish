import 'dart:typed_data';
import 'package:common_learn_english/features/player/domain/pronunciation_assessment.dart'
    show Pcm16MonoAudio;
import 'package:common_learn_english/features/reading/domain/reading_voice.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'confirm clipped speech without changing answers or blocking valid negatives',
    () {
      String? review(String said, String prompt) => readingVoiceReview(
        transcript: said,
        quality: VoiceQuality.clear,
        lastTeacher: prompt,
        pageText: 'She puts on striped pants.',
      );
      expect(
        review("I don't.", 'Look here. Which word comes first?'),
        isNotNull,
      );
      expect(review("I don't.", 'Do you like it?'), isNull);
      expect(review("I don't know.", 'Which word comes first?'), isNull);
      expect(review('He he fell down.', 'What happened?'), isNotNull);
      expect(
        review('She put on tripe pants.', 'What did she wear?'),
        isNotNull,
      );
      expect(review('She put on striped pants.', 'What did she wear?'), isNull);
      expect(review('She wore green pants.', 'What did she wear?'), isNull);
    },
  );
  test(
    'reading upload keeps speech, interior pauses and weak audio while reducing silent margins',
    () {
      final Int16List pcm = Int16List(16000 * 4);
      for (int i = 8000; i < 48000; i++) {
        if (i < 20000 || i > 30000) pcm[i] = i.isEven ? 5700 : -5700;
      }
      final Uint8List wav = Pcm16MonoAudio(
        bytes: pcm.buffer.asUint8List(),
        sampleRate: 16000,
      ).toWav();
      final ({String filename, Uint8List bytes}) clear = readingUpload(
        wav,
        VoiceQuality.clear,
      );
      expect(clear.filename, 'answer.wav');
      final Pcm16MonoAudio clipped = Pcm16MonoAudio.parseWav(clear.bytes);
      expect(clipped.durationMs, inInclusiveRange(2500, 3000));
      expect(readingUpload(wav, VoiceQuality.weak).bytes, orderedEquals(wav));
      expect(
        readingUpload(wav, VoiceQuality.crowded).bytes,
        orderedEquals(wav),
      );
      final Uint8List m4a = Uint8List.fromList(<int>[
        0,
        0,
        0,
        24,
        102,
        116,
        121,
        112,
      ]);
      expect(readingUpload(m4a, VoiceQuality.clear).bytes, same(m4a));
      expect(readingUpload(m4a, VoiceQuality.clear).filename, 'answer.m4a');
      expect(
        () => readingUpload(
          Uint8List.sublistView(wav, 0, 200),
          VoiceQuality.clear,
        ),
        throwsFormatException,
      );
    },
  );

  Uint8List wavFrames(
    int frames,
    int Function(int frame) amplitude, {
    bool dc = false,
  }) {
    final Int16List pcm = Int16List(frames * 320);
    for (int i = 0; i < pcm.length; i++) {
      final int level = amplitude(i ~/ 320);
      pcm[i] = dc || (i % 80) < 40 ? level : -level;
    }
    return Pcm16MonoAudio(
      bytes: pcm.buffer.asUint8List(),
      sampleRate: 16000,
    ).toWav();
  }

  test(
    'skip silent PCM, isolated clicks, stuck samples and steady weak hiss',
    () {
      for (final Uint8List recording in <Uint8List>[
        wavFrames(10, (_) => 0),
        wavFrames(25, (_) => 90),
        wavFrames(50, (int n) => n == 10 || n == 40 ? 32000 : 15),
        wavFrames(80, (_) => 600, dc: true),
        wavFrames(100, (int n) => 124 + n % 25),
      ]) {
        for (final VoiceQuality quality in VoiceQuality.values) {
          expect(
            () => readingUpload(recording, quality),
            throwsA(isA<ReadingNoSpeech>()),
          );
        }
      }
    },
  );

  test(
    'preserve soft one-word replies and small changes above a low background',
    () {
      for (final Uint8List recording in <Uint8List>[
        wavFrames(10, (int n) => n >= 7 ? 95 : 0),
        wavFrames(200, (int n) => n >= 195 ? 210 : 105),
        wavFrames(200, (int n) => n % 3 == 0 ? 100 : 230),
      ]) {
        final ({String filename, Uint8List bytes}) upload = readingUpload(
          recording,
          VoiceQuality.weak,
        );
        expect(upload.bytes, orderedEquals(recording));
      }
    },
  );

  test(
    'catch punctuation, repeated fillers and the teacher’s final question, but allow short replies',
    () {
      String? review(String line) => readingVoiceReview(
        transcript: line,
        quality: VoiceQuality.clear,
        lastTeacher: 'Look at the boat. What color is the boat?',
      );
      for (final String line in <String>[
        '嗯。',
        '嗯，嗯？',
        'Uh, um?',
        'Mmm...',
        '...',
        'What color is the boat?',
      ]) {
        expect(review(line), isNotNull, reason: line);
      }
      for (final String line in <String>[
        'Yellow.',
        'A boat!',
        'The boat is yellow.',
        'Yes.',
        'No!',
        '7',
        'What is yellow?',
      ]) {
        expect(review(line), isNull, reason: line);
      }
    },
  );

  VoiceQuality signal(List<double> samples) {
    final ReadingVoiceLevels levels = ReadingVoiceLevels();
    samples.forEach(levels.add);
    return levels.quality;
  }

  test('absent data is not silence; reject only sustained silence', () {
    expect(signal(<double>[]), VoiceQuality.unknown);
    expect(signal(<double>[double.nan, -100]), VoiceQuality.unknown);
    expect(signal(List<double>.filled(18, -88)), VoiceQuality.quiet);
    expect(
      signal(<double>[-88, -56, -41, -32, -26, -57, -85]),
      VoiceQuality.clear,
    );
    expect(signal(List<double>.filled(19, -43)), VoiceQuality.weak);
  });
  test('sustained room sound requests review even for English', () {
    final VoiceQuality q = signal(<double>[
      for (int i = 0; i < 22; i++)
        if (i.isEven) -23 else -30,
    ]);
    expect(q, VoiceQuality.crowded);
    expect(
      readingVoiceReview(
        transcript: 'The door is open.',
        quality: q,
        lastTeacher: '',
      ),
      isNotNull,
    );
    expect(
      signal(<double>[
        -70,
        -68,
        -62,
        -16,
        -22,
        -12,
        -23,
        -48,
        -39,
        -19,
        -28,
        -35,
        -48,
        -62,
        -71,
      ]),
      VoiceQuality.clear,
    );
  });
  test(
    'keep clear practice turns fast and intercept filler and full echoes',
    () {
      String? review(String s, {bool confirm = false}) => readingVoiceReview(
        transcript: s,
        quality: VoiceQuality.clear,
        lastTeacher: 'What can you lift today?',
        alwaysConfirm: confirm,
      );
      for (final String s in <String>[
        'Yes!',
        'No',
        'I can lift my bag.',
        'What does heavy mean?',
        '我不知道 heavy 是什么意思。',
      ]) {
        expect(review(s), isNull, reason: s);
      }
      for (final String s in <String>[
        'what can you lift today',
        'Um...',
        'I think because...',
        '一台iPhone。',
        '他们刚才在说这个。',
      ]) {
        expect(review(s), isNotNull, reason: s);
      }
      expect(review('No', confirm: true), isNotNull);
    },
  );

  test('a two-sample word after a long pause is not a weak reply', () {
    final List<double> thinking = List<double>.filled(50, -82);
    expect(signal(<double>[...thinking, -23, -18]), VoiceQuality.clear);
    expect(signal(<double>[...thinking, -23, -82]), VoiceQuality.weak);
  });

  test('reject separated taps, clicks in hiss and steady hum', () {
    for (final Uint8List wav in <Uint8List>[
      wavFrames(100, (int n) => n % 14 == 0 ? 30000 : 12),
      wavFrames(100, (int n) => n == 51 || n == 52 ? 22000 : 125),
      wavFrames(100, (int n) => 520 + n % 18),
    ]) {
      expect(
        () => readingUpload(wav, VoiceQuality.crowded),
        throwsA(isA<ReadingNoSpeech>()),
      );
    }
  });

  test('trim fan noise around two words, keep initial consonant and pause', () {
    final Uint8List wav = wavFrames(210, (int n) {
      if (n == 46) return 540;
      if (n >= 50 && n < 58 || n >= 115 && n < 125) return 2100;
      return 480 + n % 17;
    });
    final Pcm16MonoAudio result = Pcm16MonoAudio.parseWav(
      readingUpload(wav, VoiceQuality.crowded).bytes,
    );
    final Uint8List pcm = Pcm16MonoAudio.parseWav(wav).bytes;
    expect(result.durationMs, 1860);
    // 160 ms of pre-roll, 200 ms at the end. No edits inside the utterance.
    expect(
      result.bytes,
      orderedEquals(Uint8List.sublistView(pcm, 42 * 640, 135 * 640)),
    );
  });

  test('retain the quieter first word and a soft final short answer', () {
    final Uint8List wav = wavFrames(170, (int n) {
      if (n >= 16 && n < 25) return 150;
      if (n >= 75 && n < 110) return 2700;
      return 0;
    });
    final Pcm16MonoAudio result = Pcm16MonoAudio.parseWav(
      readingUpload(wav, VoiceQuality.clear).bytes,
    );
    expect(
      result.bytes,
      orderedEquals(
        Uint8List.sublistView(
          Pcm16MonoAudio.parseWav(wav).bytes,
          8 * 640,
          120 * 640,
        ),
      ),
    );
    final Uint8List weak = wavFrames(120, (int n) => n >= 117 ? 310 : 240);
    expect(readingUpload(weak, VoiceQuality.weak).bytes, orderedEquals(weak));
  });

  test(
    'confirm prompt bleed, unrelated background clauses and broadcast audio',
    () {
      String? review(
        String transcript, [
        String teacher = 'Look. What color is it?',
      ]) => readingVoiceReview(
        transcript: transcript,
        quality: VoiceQuality.clear,
        lastTeacher: teacher,
      );
      for (final String text in <String>[
        'What color is it?',
        'What color is it yellow.',
        'Yellow, what color is it?',
        'Yellow. 妈妈去开门。',
        'Yellow 妈妈快去开门',
        '隔壁刚才说过了。',
        '快去吃饭，yellow!',
        '感谢收看 Yellow TV',
        'Blue! 你在干嘛？',
      ]) {
        expect(review(text), isNotNull, reason: text);
      }
      expect(review('谁在开这条船', '看看这页。谁在开这条船？'), isNotNull);
      for (final String text in <String>[
        'Yellow!',
        'It is yellow.',
        'What color is the boat?',
        'Yellow. 这个词怎么读？',
        '我觉得，yellow。',
        '我喜欢黄色 yellow。',
        'Yellow 的意思是什么？',
        '我不知道 yellow 是什么意思。',
        '等一下。',
        '换一个。',
        'I mean yellow.',
        'Let me finish!',
      ]) {
        expect(review(text), isNull, reason: text);
      }
      expect(
        review('The boat is yellow.', 'Say it with me. The boat is yellow.'),
        isNull,
      );
    },
  );
}
