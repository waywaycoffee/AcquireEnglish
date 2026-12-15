import 'dart:typed_data';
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
  test('PCM keeps the lips still in actual silent sections', () {
    final bytes = Uint8List(44 + 32000);
    final wav = ByteData.sublistView(bytes);
    for (final entry in {
      0: 'RIFF',
      8: 'WAVE',
      12: 'fmt ',
      36: 'data',
    }.entries) {
      bytes.setAll(entry.key, entry.value.codeUnits);
    }
    wav.setUint32(16, 16, Endian.little);
    wav.setUint16(20, 1, Endian.little);
    wav.setUint32(28, 32000, Endian.little);
    wav.setUint16(34, 16, Endian.little);
    wav.setUint32(40, 32000, Endian.little);
    for (int i = 4044; i < 24044; i += 2) {
      wav.setInt16(i, 8000, Endian.little);
    }
    final speech = MiaSpeech()
      ..prepare('Thirsty water!')
      ..waveform(bytes);
    expect(speech.sample(.04), MiaSpeech.rest);
    expect(speech.sample(.19), isNot(MiaSpeech.rest));
    expect(speech.sample(.93), MiaSpeech.rest);

    // Same estimated word lengths, but first word takes only 35% of speech.
    for (int i = 44; i < 32044; i += 2) {
      final voiced = i < 9004 || i >= 16684;
      wav.setInt16(i, voiced ? 8000 : 0, Endian.little);
    }
    final split = MiaSpeech()
      ..prepare('aaaa. oooo oooo!')
      ..waveform(bytes);
    expect(split.sample(.4), MiaSpeech.rest);
    expect(split.sample(.55).b, miaShape('OW'));
    expect(split.sample(.95).b, miaShape('OW'));
    split.prepare('aaaa. oooo oooo!');
    expect(split.sample(.95).b, 'closed');
  });
  test('runtime shader has all controls and samplers', () async {
    final program = await ui.FragmentProgram.fromAsset('shaders/mia.frag');
    final shader = program.fragmentShader();
    for (int i = 0; i < 10; i++) {
      shader.setFloat(i, 0);
    }
    shader.setFloat(0, 48);
    shader.setFloat(1, 48);
    final src = ui.PictureRecorder();
    ui.Canvas(src).drawColor(const ui.Color(0xFF336699), ui.BlendMode.src);
    final picture = src.endRecording();
    final image = await picture.toImage(8, 8);
    for (int i = 0; i < 5; i++) {
      shader.setImageSampler(i, image);
    }
    final rec = ui.PictureRecorder();
    ui.Canvas(rec).drawRect(
      const ui.Rect.fromLTWH(0, 0, 48, 48),
      ui.Paint()..shader = shader,
    );
    final output = rec.endRecording();
    final rendered = await output.toImage(48, 48);
    final bytes = await rendered.toByteData();
    expect(bytes!.getUint8((24 * 48 + 24) * 4 + 3), 255);
    rendered.dispose();
    output.dispose();
    image.dispose();
    picture.dispose();
    shader.dispose();
  });
}
