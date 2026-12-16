import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:common_learn_english/features/digital_human/domain/mia_speech.dart';
import 'dart:ui' as ui;

Uint8List _wav(List<int> levels) {
  final bytes = Uint8List(44 + levels.length * 640);
  final wav = ByteData.sublistView(bytes);
  for (final entry in {0: 'RIFF', 8: 'WAVE', 12: 'fmt ', 36: 'data'}.entries) {
    bytes.setAll(entry.key, entry.value.codeUnits);
  }
  wav.setUint32(16, 16, Endian.little);
  wav.setUint16(20, 1, Endian.little);
  wav.setUint32(28, 32000, Endian.little);
  wav.setUint16(34, 16, Endian.little);
  wav.setUint32(40, levels.length * 640, Endian.little);
  for (int i = 44; i < bytes.length; i += 2) {
    wav.setInt16(i, levels[(i - 44) ~/ 640], Endian.little);
  }
  return bytes;
}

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
    final bytes = _wav(List.generate(50, (i) => i >= 6 && i < 38 ? 8000 : 0));
    final speech = MiaSpeech()
      ..prepare('Thirsty water!')
      ..waveform(bytes);
    expect(speech.sample(.04), MiaSpeech.rest);
    expect(speech.sample(.19), isNot(MiaSpeech.rest));
    expect(speech.sample(.93), MiaSpeech.rest);

    // Same estimated word lengths, but first word takes only 35% of speech.
    final splitBytes = _wav(
      List.generate(50, (i) => i < 14 || i >= 26 ? 8000 : 0),
    );
    final split = MiaSpeech()
      ..prepare('aaaa. oooo oooo!')
      ..waveform(splitBytes);
    expect(split.sample(.4), MiaSpeech.rest);
    expect(
      split.sample(.51).a,
      'closed',
      reason: 'do not re-open the previous syllable after a pause',
    );
    expect(split.sample(.55).b, miaShape('OW'));
    expect(split.sample(.95).b, miaShape('OW'));
    split.prepare('aaaa. oooo oooo!');
    expect(split.sample(.95).b, 'closed');
  });
  test('valid silent WAV overrides estimated mouth motion', () {
    final silent = MiaSpeech()
      ..prepare('My puppy')
      ..waveform(_wav(List.filled(50, 0)));
    expect(silent.sample(.5), MiaSpeech.rest);
  });
  test('soft speech attenuates opening without changing vowel identity', () {
    final speech = MiaSpeech()
      ..prepare('a', dictionary: MiaDictionary('a AA1\n'))
      ..waveform(_wav(List.generate(50, (i) => i < 25 ? 8000 : 900)));
    expect(speech.sample(.2).b, 'wide');
    expect(speech.sample(.7).b, 'wide');
    expect(speech.sample(.7).mix, lessThan(speech.sample(.2).mix));
    expect(speech.sample(.7).mix, greaterThan(.35));
  });
  test('small late position updates do not replay a completed phone', () {
    final speech = MiaSpeech()
      ..prepare('a b', dictionary: MiaDictionary('a AE1\nb B\n'))
      ..duration(const Duration(seconds: 1))
      ..position(const Duration(milliseconds: 530));
    expect(speech.current.b, 'closed');
    speech.position(const Duration(milliseconds: 450));
    expect(speech.current.b, 'closed');
    speech.position(const Duration(milliseconds: 100));
    expect(speech.current.b, 'ae', reason: 'explicit seeks should re-anchor');
  });
  test('rapid phones reach the target and release into the next pause', () {
    final speech = MiaSpeech()
      ..prepare('aaaa', dictionary: MiaDictionary('aaaa B AA1 B AA1\n'))
      ..waveform(_wav(List.filled(9, 8000)));
    final vowel = speech.sample(.43);
    expect(vowel.b, 'wide');
    expect(vowel.mix, greaterThan(.95));
    expect(speech.sample(.67).b, 'closed');
    expect(speech.sample(.99).mix, lessThan(.1));
  });
  test('a silent lead-in or breath cannot anticipate the next gesture', () {
    final speech = MiaSpeech()
      ..prepare(
        'Walk. Drink.',
        dictionary: MiaDictionary('walk W AO1 K\ndrink D R IH1 NG K\n'),
      )
      ..waveform(
        _wav(
          List.generate(
            100,
            (i) => (i >= 10 && i < 35) || (i >= 65 && i < 90) ? 8000 : 0,
          ),
        ),
      );
    expect(speech.actionAt(.03), isNull);
    expect(speech.actionAt(.2), isNotNull);
    expect(speech.actionAt(.5), isNull);
    expect(speech.actionAt(.73), isNotNull);
    expect(speech.actionAt(.98), isNull);
    speech.word(6);
    expect(speech.articulating, isTrue);
    expect(speech.current.b, 'half');
    expect(speech.currentAction, speech.actionAt(.73));
  });

  test('vowel glides preserve the onset of the next word', () {
    final speech = MiaSpeech()
      ..prepare(
        'boat now',
        dictionary: MiaDictionary('boat B OW1 T\nnow N AW1\n'),
      );
    expect(speech.sample(.21).b, 'half');
    expect(speech.sample(.33).b, 'u');
    expect(speech.sample(.51).b, 'half');
    expect(speech.sample(.68).b, 'wide');
    expect(speech.sample(.83).b, 'u');
  });

  test('RMS envelope tracks the same pauses, gestures and lips as PCM', () {
    final levels = List<int>.generate(
      90,
      (i) => i < 5 || i >= 80 || (i >= 27 && i < 54) ? 0 : 64,
    );
    final pcm = MiaSpeech()
      ..prepare('Walk. Drink.')
      ..waveform(_wav(levels.map((v) => v * 128).toList()));
    final cloud = MiaSpeech()
      ..prepare('Walk. Drink.')
      ..envelope(Uint8List(0))
      ..envelope(Uint8List(3001))
      ..envelope(Uint8List.fromList(levels))
      ..envelope(Uint8List(90))
      ..waveform(_wav(List.filled(90, 0)));
    for (int i = 0; i < 180; i++) {
      expect(cloud.sample(i / 180), pcm.sample(i / 180));
      expect(cloud.actionAt(i / 180), pcm.actionAt(i / 180));
    }
    expect(cloud.sample(.4), MiaSpeech.rest);
    expect(cloud.sample(.7), isNot(MiaSpeech.rest));
    cloud.prepare('Walk.');
    cloud.envelope(Uint8List(3000));
    expect(cloud.sample(.7), MiaSpeech.rest);
    expect(cloud.actionAt(.7), isNull);
    cloud.prepare('Drink.');
    cloud.waveform(_wav(List.filled(80, 0)));
    cloud.envelope(Uint8List.fromList(levels));
    expect(cloud.sample(.7), MiaSpeech.rest);
  });

  test('runtime shader has all controls and samplers', () async {
    final program = await ui.FragmentProgram.fromAsset('shaders/mia.frag');
    final shader = program.fragmentShader();
    for (int i = 0; i < 51; i++) {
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

  test(
    'one raised shoulder gathers its own sleeve without changing the face or opening the yoke',
    () async {
      final ui.FragmentProgram program = await ui.FragmentProgram.fromAsset(
        'shaders/mia.frag',
      );
      final ui.FragmentShader shader = program.fragmentShader();
      const int size = 320;
      final ui.PictureRecorder recorder = ui.PictureRecorder();
      ui.Canvas(
        recorder,
      ).drawColor(const ui.Color(0xff506688), ui.BlendMode.src);
      final ui.Picture solid = recorder.endRecording();
      final ui.Image image = await solid.toImage(16, 16);
      Future<ByteData> render(double rightDrape) async {
        final List<double> values = <double>[
          size.toDouble(), size.toDouble(),
          ...List<double>.filled(14, 0),
          291, 278, 412, 270, 356, 422, 1,
          -383, 1194, 486, 1011, 0, 0, // elbows and sternum
          -341, 680, 329, 642, 0, rightDrape, // clavicles and load
          -174, 1164, -106, 1170, 480, 672, 480, 567, // wrists and palms
          ...List<double>.filled(8, 0), // hair guides
        ];
        for (int i = 0; i < values.length; i++) {
          shader.setFloat(i, values[i]);
        }
        for (int i = 0; i < 5; i++) {
          shader.setImageSampler(i, image);
        }
        final ui.PictureRecorder rec = ui.PictureRecorder();
        ui.Canvas(rec).drawRect(
          const ui.Rect.fromLTWH(0, 0, 320, 320),
          ui.Paint()..shader = shader,
        );
        final ui.Picture pic = rec.endRecording();
        final ui.Image frame = await pic.toImage(size, size);
        try {
          return (await frame.toByteData())!;
        } finally {
          frame.dispose();
          pic.dispose();
        }
      }

      try {
        final ByteData slack = await render(0);
        final ByteData taut = await render(1);
        int changed = 0;
        int yokeHoles = 0;
        for (int y = 0; y < size; y++) {
          for (int x = 0; x < size; x++) {
            final int offset = (y * size + x) * 4;
            final int delta =
                (slack.getUint8(offset + 2) - taut.getUint8(offset + 2)).abs();
            if ((y < 125 || x < 160) && delta != 0) {
              fail(
                'Fabric effect leaked into the face or opposite side at ($x,$y)',
              );
            }
            if (y >= 186 && y <= 250 && x > 182 && x < 217 && delta > 3) {
              changed++;
            }
            if (y >= 164 &&
                y <= 187 &&
                x >= 204 &&
                x < 246 &&
                taut.getUint8(offset + 3) < 248) {
              yokeHoles++;
            }
          }
        }
        expect(changed, greaterThan(180));
        expect(yokeHoles, 0);
      } finally {
        image.dispose();
        solid.dispose();
        shader.dispose();
      }
    },
  );
}
