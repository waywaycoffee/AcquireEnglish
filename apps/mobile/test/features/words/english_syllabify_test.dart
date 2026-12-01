import 'package:common_learn_english/features/words/domain/english_syllabify.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('syllabifyEnglish golden set', () {
    const Map<String, String> golden = <String, String>{
      'rabbit': 'rab-bit',
      'happy': 'hap-py',
      'bottle': 'bot-tle',
      'table': 'ta-ble',
      'apple': 'ap-ple',
      'uncle': 'un-cle',
      'nation': 'na-tion',
      'action': 'ac-tion',
      'picture': 'pic-ture',
      'window': 'win-dow',
      'teacher': 'teach-er',
      'pocket': 'pock-et',
      'monster': 'mon-ster',
      'napkin': 'nap-kin',
      'garden': 'gar-den',
      'morning': 'morn-ing',
      'banana': 'ba-na-na',
      'potato': 'po-ta-to',
      'information': 'in-for-ma-tion',
      'motivate': 'mo-ti-vate',
      'chocolate': 'choc-o-late',
      'quiet': 'qui-et',
      'create': 'cre-ate',
      'camel': 'cam-el',
      'sandwich': 'sand-wich',
      'elephant': 'el-e-phant',
    };

    test('matches expected displays', () {
      final List<String> misses = <String>[];
      for (final MapEntry<String, String> e in golden.entries) {
        final String got = syllabifyEnglish(e.key).display;
        if (got != e.value) {
          misses.add('${e.key}: expect ${e.value} got $got');
        }
      }
      expect(misses, isEmpty, reason: misses.join('\n'));
    });
  });

  test('TTS respelling for teaching chunks', () {
    expect(phonicsSpeakText('tion'), 'shun');
    expect(phonicsSpeakText('ture'), 'cher');
    expect(phonicsSpeakText('ble', type: 'consonant_le'), 'bull');
    expect(phonicsSpeakText('vate', type: 'vce'), 'vayt');
    expect(phonicsSpeakText('mo', type: 'open'), 'moh');
    expect(phonicsSpeakText('ti', type: 'open'), 'tee');
  });

  test('motivate units expose speak forms', () {
    final SyllabifyResult r = syllabifyEnglish('motivate');
    expect(r.syllables, <String>['mo', 'ti', 'vate']);
    expect(r.speakTexts[0], 'moh');
    expect(r.speakTexts[1], 'tee');
    expect(r.speakTexts[2], 'vayt');
  });
}
