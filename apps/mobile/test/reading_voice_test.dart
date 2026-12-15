import 'package:common_learn_english/features/reading/domain/reading_voice.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  VoiceQuality signal(List<double> samples) {
    final levels = ReadingVoiceLevels();
    samples.forEach(levels.add);
    return levels.quality;
  }

  test('absent data is not silence; reject only sustained silence', () {
    expect(signal([]), VoiceQuality.unknown);
    expect(signal([double.nan, -100]), VoiceQuality.unknown);
    expect(signal(List.filled(18, -88)), VoiceQuality.quiet);
    expect(signal([-88, -56, -41, -32, -26, -57, -85]), VoiceQuality.clear);
    expect(signal(List.filled(19, -43)), VoiceQuality.weak);
  });
  test('sustained room sound requests review even for English', () {
    final q = signal([for (var i = 0; i < 22; i++) i.isEven ? -23 : -30]);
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
      signal([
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
      for (final s in [
        'Yes!',
        'No',
        'I can lift my bag.',
        'What does heavy mean?',
        '我不知道 heavy 是什么意思。',
      ]) {
        expect(review(s), isNull, reason: s);
      }
      for (final s in [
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
}
