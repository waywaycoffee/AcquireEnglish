import 'package:common_learn_english/features/digital_human/domain/mia_speech.dart';
import 'package:common_learn_english/features/digital_human/presentation/widgets/coach_avatar_stage.dart';
import 'package:common_learn_english/features/digital_human/presentation/widgets/coach_portrait_frame.dart';
import 'package:common_learn_english/features/digital_human/presentation/widgets/mia_face.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _stage(
  Size size, {
  MiaSpeech? speech,
  bool immersive = true,
  bool speaking = false,
  bool still = false,
}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: still),
    child: Scaffold(
      body: Center(
        child: SizedBox.fromSize(
          size: size,
          child: CoachAvatarStage(
            immersive: immersive,
            imageAsset: 'assets/img/digital_human/mia.webp',
            speech: speech,
            pulse: const AlwaysStoppedAnimation<double>(.3),
            speaking: speaking,
            listening: !speaking,
            label: 'Mia · 正在讲',
          ),
        ),
      ),
    ),
  ),
);

void main() {
  final Finder mia = find.byType(MiaFace);
  final Finder stage = find.byType(CoachAvatarStage);
  final Finder frame = find.byType(CoachPortraitFrame);
  final Finder caption = find.text('Mia · 正在讲');

  testWidgets(
    'Mia uses the available height and keeps a square gesture canvas',
    (WidgetTester tester) async {
      final MiaSpeech speech = MiaSpeech();
      Element? portrait;
      for (final Size size in const <Size>[
        Size(360, 460),
        Size(390, 515),
        Size(360, 560),
        Size(680, 224),
        Size(332, 162),
        Size(83, 106),
      ]) {
        await tester.pumpWidget(_stage(size, speech: speech));
        portrait ??= tester.element(mia);
        expect(tester.element(mia), same(portrait));
        expect(frame, findsNothing);
        expect(caption, findsNothing);
        final Rect pane = tester.getRect(stage);
        final Rect avatar = tester.getRect(mia);
        expect(avatar.width, closeTo(avatar.height, .01));
        expect(avatar.center.dx, closeTo(pane.center.dx, .01));
        expect(avatar.bottom, closeTo(pane.bottom, .01));
        expect(avatar.top, greaterThan(pane.top));
        final bool tall = pane.height > pane.width * 1.38;
        expect(avatar.height / pane.height, greaterThan(tall ? .85 : .91));
        // Both arms at rest fit even on a tall phone. Allow extra reach
        // on ordinary screens so Mia can raise her hand beside her face.
        final int visible = tall ? 1040 : 1122;
        expect(avatar.width * visible / 1402, lessThanOrEqualTo(pane.width));
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets('duplex keeps its portrait and clock between utterances', (
    WidgetTester tester,
  ) async {
    const Size pane = Size(360, 440);
    await tester.pumpWidget(_stage(pane));
    final Element face = tester.element(mia);
    final MiaSpeech clock = tester.widget<MiaFace>(mia).speech;
    await tester.pumpWidget(_stage(pane, speaking: true));
    expect(tester.element(mia), same(face));
    expect(tester.widget<MiaFace>(mia).speech, same(clock));
    final MiaSpeech timeline = MiaSpeech();
    await tester.pumpWidget(_stage(pane, speech: timeline));
    expect(tester.element(mia), same(face));
    expect(tester.widget<MiaFace>(mia).speech, same(timeline));
  });

  testWidgets(
    'reduced motion retains the waist portrait without the live ticker',
    (WidgetTester tester) async {
      await tester.pumpWidget(_stage(const Size(360, 450), still: true));
      expect(mia, findsNothing);
      expect(frame, findsNothing);
      expect(caption, findsNothing);
      final Image image = tester.widget<Image>(find.byType(Image));
      expect(
        (image.image as AssetImage).assetName,
        endsWith('/teacher_waist.webp'),
      );
      expect(image.fit, BoxFit.contain);
      expect(image.alignment, Alignment.bottomCenter);
    },
  );

  testWidgets('ordinary coach still owns the frame and caption', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      _stage(const Size(360, 220), immersive: false, speech: MiaSpeech()),
    );
    expect(frame, findsOneWidget);
    expect(caption, findsOneWidget);
    expect(tester.getSize(frame).height, lessThan(180));
  });
}
