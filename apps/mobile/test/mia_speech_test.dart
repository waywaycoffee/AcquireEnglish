import 'package:flutter_test/flutter_test.dart';
import 'package:common_learn_english/features/digital_human/domain/mia_speech.dart';
import 'dart:ui' as ui;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('real dictionary and representative consonants', () async {
    await MiaDictionary.warm();
    final dict = MiaDictionary.shared!;
    expect(dict.phones('thirsty').toList(), ['TH', 'ER1', 'S', 'T', 'IY0']);
    expect(dict.phones('the').first, 'DH');
    expect(dict.phones('phone').first, 'F');
    expect(dict.phones('write').first, 'R');
    expect(dict.phones('moon').map(miaShape), ['closed', 'u', 'half']);
    expect(dict.phones('shazzle').map(miaShape).first, 'sh');
  });
  test('sync to speech, word boundaries and stop', () {
    final speech = MiaSpeech()..prepare('Thirsty water?');
    expect(speech.active, isFalse);
    expect(speech.question, isTrue);
    expect(speech.sample(0).b, 'th');
    speech.duration(const Duration(seconds: 5));
    speech.word(8);
    expect(speech.current.b, 'w');
    speech.position(const Duration(seconds: 6));
    expect(speech.current, MiaSpeech.rest);
    speech.stop();
    expect(speech.current, MiaSpeech.rest);
  });
  test('runtime shader has all controls and samplers', () async {
    final program = await ui.FragmentProgram.fromAsset('shaders/mia.frag');
    final shader = program.fragmentShader();
    for (int i = 0; i < 10; i++) {
      shader.setFloat(i, 0);
    }
    shader.dispose();
  });
}
