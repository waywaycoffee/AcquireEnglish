import 'dart:ui';

import 'package:common_learn_english/features/digital_human/domain/mia_body.dart';
import 'package:common_learn_english/features/digital_human/domain/mia_hair.dart';
import 'package:common_learn_english/features/digital_human/domain/semantic_motion.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

MiaBodyFrame _body({double leftLift = 0}) => MiaBodyRig().sample(0, (
  action: leftLift == 0 ? null : StageAction.welcome,
  weight: leftLift,
  phase: .5,
  serial: 1,
  side: -1,
));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final MiaBodyFrame still = _body();
  MiaHairPose pose(
    MiaHairRig rig,
    double time,
    double turn, {
    double tilt = 0,
    MiaBodyFrame? body,
  }) => rig.sample(
    time,
    head: (turn: turn, tilt: tilt, lean: 0, nod: 0),
    nod: 0,
    body: body ?? still,
  );

  test('a turn travels gradually from the nape to the long tips', () {
    final MiaHairRig rig = MiaHairRig();
    pose(rig, 0, 0);
    late MiaHairPose onset;
    late MiaHairPose steady;
    late MiaHairPose reverse;
    for (int i = 1; i <= 136; i++) {
      final MiaHairPose p = pose(rig, i / 60, i <= 60 ? 1 : -1);
      if (i == 5) onset = p;
      if (i == 60) steady = p;
      if (i == 65) reverse = p;
    }
    expect(onset.left.dx, greaterThan(onset.middle.dx));
    expect(onset.middle.dx, greaterThan(onset.tip.dx));
    expect(steady.tip.dx, greaterThan(5));
    expect(reverse.left.dx, lessThan(0));
    expect(reverse.tip.dx, greaterThan(0));
    final MiaHairPose settled = pose(rig, 137 / 60, -1);
    expect(settled.tip.dx, closeTo(-steady.tip.dx, .15));
    expect(pose(rig, 138 / 60, -1).tip.dx, closeTo(settled.tip.dx, .05));
    expect(pose(rig, 5, 0), pose(MiaHairRig(), 5, 0));
    expect(pose(rig, .1, 1), pose(MiaHairRig(), .1, 1));
  });

  test(
    'head roll raises opposite sides, and a shoulder lift supports the lock',
    () {
      final MiaHairPose tilt = pose(MiaHairRig(), 0, 0, tilt: .08);
      expect(tilt.left.dy, lessThan(-5));
      expect(tilt.right.dy, greaterThan(5));
      final MiaHairRig rig = MiaHairRig();
      pose(rig, 0, 0);
      final MiaBodyFrame raised = _body(leftLift: 1);
      final MiaHairPose launch = pose(rig, 1 / 60, 0, body: raised);
      expect(launch.middle.dy, greaterThan(4));
      final MiaHairPose held = pose(rig, 1, 0, body: raised);
      expect(held.middle.dy, lessThan(launch.middle.dy));
      expect(held.tip.dy, lessThan(-2));
      expect(pose(rig, 1, 0, body: raised), held);
    },
  );

  test('guide integration matches across phone refresh rates', () {
    MiaHairPose sample(int fps) {
      final MiaHairRig rig = MiaHairRig();
      late MiaHairPose p;
      for (int i = 0; i <= fps; i++) {
        final double t = i / fps;
        final double turn = t < .5 ? 2 * t : 3 - 4 * t;
        p = pose(rig, t, turn, tilt: .075 * turn);
      }
      return p;
    }

    final MiaHairPose slow = sample(30);
    for (final int fps in <int>[60, 120]) {
      final MiaHairPose fast = sample(fps);
      expect((slow.tip - fast.tip).distance, lessThan(.8));
      expect((slow.middle - fast.middle).distance, lessThan(.8));
      expect((slow.left - fast.left).distance, lessThan(.8));
    }
  });

  test(
    'Mia studio material bends within the silhouette and protects facial landmarks and collar',
    () async {
      const int size = 512;
      final FragmentProgram program = await FragmentProgram.fromAsset(
        'shaders/mia.frag',
      );
      final FragmentShader shader = program.fragmentShader();
      final ByteData data = await rootBundle.load(
        'assets/img/digital_human/mia/teacher_studio.webp',
      );
      final Codec codec = await instantiateImageCodec(
        Uint8List.sublistView(data),
        targetWidth: 768,
      );
      final Image image = (await codec.getNextFrame()).image;
      codec.dispose();
      final ByteData lipData = await rootBundle.load(
        'assets/img/digital_human/mia/face_demo_mouth0.webp',
      );
      final Codec lipCodec = await instantiateImageCodec(
        Uint8List.sublistView(lipData),
        targetWidth: 320,
      );
      final Image mouth = (await lipCodec.getNextFrame()).image;
      lipCodec.dispose();
      for (int i = 0; i < 5; i++) {
        shader.setImageSampler(i, i == 0 ? image : mouth);
      }
      Future<ByteData> render(double swing, {bool raised = false}) async {
        const Offset restingElbow = Offset(-383, 1194);
        const Offset restingShoulder = Offset(-341, 680);
        final Offset elbow = raised ? const Offset(-488, 1011) : restingElbow;
        final Offset shoulder = raised
            ? const Offset(-329, 642)
            : restingShoulder;
        final List<double> values = <double>[
          size.toDouble(),
          size.toDouble(),
          ...List<double>.filled(14, 0), // camera and face
          291, 278, 412, 270, 356, 422, 1, // eyes and mouth, studio profile
          elbow.dx, elbow.dy, 383, 1194, 0, 0, // elbows and sternum
          shoulder.dx, shoulder.dy, 341, 680, 0, 0, // clavicles and load
          -174, 1164, -106, 1170, 180, 1164, 90, 1170, // wrists and palms
          17 * swing, 13 * swing, 15 * swing, -12 * swing, // roots
          22 * swing, 16 * swing, 26 * swing, 18 * swing, // middle and tips
        ];
        for (int i = 0; i < values.length; i++) {
          shader.setFloat(i, values[i]);
        }
        final PictureRecorder recorder = PictureRecorder();
        Canvas(recorder).drawRect(
          const Rect.fromLTWH(0, 0, 512, 512),
          Paint()..shader = shader,
        );
        final Picture picture = recorder.endRecording();
        final Image frame = await picture.toImage(size, size);
        try {
          return (await frame.toByteData())!;
        } finally {
          frame.dispose();
          picture.dispose();
        }
      }

      try {
        final ByteData raised = await render(.75, raised: true);
        // The exposed inner sleeve should stay blue as the elbow comes up.
        int sleeve = 0;
        for (int y = 310; y < 320; y++) {
          for (int x = 116; x < 126; x++) {
            final int offset = (size * y + x) * 4;
            if (raised.getUint8(offset + 2) - raised.getUint8(offset) > 12) {
              sleeve++;
            }
          }
        }
        expect(
          sleeve,
          greaterThan(90),
          reason: 'no duplicate lock on raised sleeve',
        );
        final ByteData forward = await render(1);
        final ByteData back = await render(-1);
        int changed(int left, int top, int right, int bottom) {
          int count = 0;
          for (int y = top; y < bottom; y++) {
            for (int x = left; x < right; x++) {
              final int offset = (size * y + x) * 4;
              if ((forward.getUint8(offset + 1) - back.getUint8(offset + 1))
                      .abs() >
                  3) {
                count++;
              }
            }
          }
          return count;
        }

        expect(changed(212, 75, 300, 164), 0, reason: 'eyes and mouth');
        expect(changed(229, 224, 286, 331), 0, reason: 'placket');
        expect(changed(120, 212, 147, 248), 0, reason: 'exposed shoulder cap');
        expect(changed(100, 424, 416, 500), 0, reason: 'waist');
        expect(
          changed(142, 130, 196, 210),
          greaterThan(90),
          reason: 'front root',
        );
        expect(
          changed(322, 146, 368, 207),
          greaterThan(90),
          reason: 'back root',
        );
        expect(
          changed(143, 246, 216, 321),
          greaterThan(120),
          reason: 'over shoulder',
        );
        expect(changed(149, 330, 195, 406), greaterThan(70), reason: 'tips');
      } finally {
        mouth.dispose();
        image.dispose();
        shader.dispose();
      }
    },
  );
}
