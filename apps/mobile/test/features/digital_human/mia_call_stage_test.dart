import 'package:common_learn_english/features/digital_human/domain/mia_speech.dart';
import 'package:common_learn_english/features/digital_human/presentation/widgets/coach_avatar_stage.dart';
import 'package:common_learn_english/features/digital_human/presentation/widgets/mia_call_stage.dart';
import 'package:common_learn_english/features/digital_human/presentation/widgets/mia_face.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const Key _teacher = ValueKey<String>('teacher');
const Key _camera = ValueKey<String>('camera');

Widget _feed(Key key) => StatefulBuilder(
  key: key,
  builder: (BuildContext context, StateSetter update) =>
      const SizedBox.expand(),
);

Widget _app({
  Size size = const Size(360, 260),
  double scale = 1,
  bool still = false,
  VoidCallback? onFlip,
  VoidCallback? onClose,
}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(
      disableAnimations: still,
      textScaler: TextScaler.linear(scale),
    ),
    child: Scaffold(
      body: Center(
        child: SizedBox.fromSize(
          size: size,
          child: MiaCallStage(
            teacher: _feed(_teacher),
            camera: _feed(_camera),
            teacherName: 'Mia',
            onFlipCamera: onFlip ?? () {},
            onClose: onClose ?? () {},
          ),
        ),
      ),
    ),
  ),
);

void main() {
  final Finder camera = find.byKey(_camera);
  final Finder teacher = find.byKey(_teacher);
  final Finder stage = find.byType(MiaCallStage);
  final Finder flip = find.byTooltip('翻转摄像头');
  final Finder close = find.byTooltip('关闭摄像头');

  testWidgets('tap and accessibility swap the two live feeds in place', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(_app());
    final State<StatefulBuilder> teacherState = tester.state(teacher);
    final State<StatefulBuilder> cameraState = tester.state(camera);
    final Rect full = tester.getRect(stage);
    final Rect small = tester.getRect(camera);
    expect(tester.getRect(teacher), full);
    expect(small.width, lessThan(full.width / 2));
    expect(small.center.dx, greaterThan(full.center.dx));
    expect(small.center.dy, lessThan(full.center.dy));

    await tester.tapAt(small.center);
    await tester.pumpAndSettle();
    expect(tester.getRect(teacher), small);
    expect(tester.getRect(camera), full);
    expect(tester.state(teacher), same(teacherState));
    expect(tester.state(camera), same(cameraState));

    tester.semantics.tap(find.semantics.byLabel('放大Mia的画面'));
    await tester.pumpAndSettle();
    expect(tester.getRect(teacher), full);
    expect(tester.getRect(camera), small);
    expect(tester.state(teacher), same(teacherState));
    expect(tester.state(camera), same(cameraState));
    expect(find.bySemanticsLabel('放大摄像头画面'), findsOneWidget);
  });

  testWidgets('drag docks clear of captions and controls across rotation', (
    WidgetTester tester,
  ) async {
    int flips = 0;
    int closes = 0;
    await tester.pumpWidget(_app());
    final State<StatefulBuilder> cameraState = tester.state(camera);
    final Rect full = tester.getRect(stage);
    final TestGesture drag = await tester.startGesture(
      tester.getCenter(camera),
    );
    await drag.moveBy(const Offset(-550, 620));
    await tester.pump();
    expect(tester.getRect(camera).left, greaterThanOrEqualTo(full.left));
    expect(tester.getRect(camera).bottom, lessThanOrEqualTo(full.bottom - 44));
    await drag.moveBy(const Offset(31, -22));
    await tester.pump();
    await drag.up();
    await tester.pumpAndSettle();
    final Rect dock = tester.getRect(camera);
    expect(dock.left, closeTo(full.left + 12, .1));
    expect(dock.bottom, closeTo(full.bottom - 44, .1));
    expect(tester.getRect(teacher), full);

    await tester.pumpWidget(
      _app(
        size: const Size(174, 102),
        scale: 3.2,
        onFlip: () => flips++,
        onClose: () => closes++,
      ),
    );
    final Rect compact = tester.getRect(stage);
    final Rect tile = tester.getRect(camera);
    expect(tile.center.dx, lessThan(compact.center.dx));
    expect(tile.bottom, lessThanOrEqualTo(compact.bottom - 32));
    expect(tile.overlaps(tester.getRect(flip)), isFalse);
    expect(tile.overlaps(tester.getRect(close)), isFalse);
    expect(tester.state(camera), same(cameraState));

    await tester.tap(flip);
    await tester.pump();
    await tester.tap(close);
    await tester.pumpAndSettle();
    expect(flips, 1);
    expect(closes, 1);
    expect(tester.getRect(camera), tile);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'large text and reduced motion allow immediate docking on short screens',
    (WidgetTester tester) async {
      const Size size = Size(550, 132);
      await tester.pumpWidget(_app(size: size, scale: 3, still: true));
      final Rect full = tester.getRect(stage);
      final Rect start = tester.getRect(camera);
      await tester.dragFrom(start.center, const Offset(-307, 0));
      await tester.pump();
      final Rect end = tester.getRect(camera);
      expect(end.left - full.left, closeTo(full.right - start.right, .1));
      expect(end.overlaps(tester.getRect(flip)), isFalse);
      expect(end.overlaps(tester.getRect(close)), isFalse);
      await tester.tapAt(end.center);
      await tester.pump();
      expect(tester.getRect(teacher), end);
      expect(tester.getRect(camera), full);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'compact oral pane keeps the same animated Mia with a single caption',
    (WidgetTester tester) async {
      final MiaSpeech speech = MiaSpeech();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 332,
                height: 162,
                child: MiaCallStage(
                  teacher: CoachAvatarStage(
                    speech: speech,
                    pulse: const AlwaysStoppedAnimation<double>(0),
                    speaking: true,
                    listening: false,
                    label: 'Mia · 正在讲',
                    faceGridChar: 'mia',
                  ),
                  camera: const ColoredBox(key: _camera, color: Colors.black),
                  teacherName: 'Mia',
                  onFlipCamera: () {},
                  onClose: () {},
                ),
              ),
            ),
          ),
        ),
      );
      final Finder mia = find.byType(MiaFace);
      final Element face = tester.element(mia);
      expect(find.textContaining('Mia'), findsOneWidget);
      await tester.tapAt(tester.getCenter(camera));
      await tester.pump();
      expect(tester.element(mia), same(face));
      expect(tester.getRect(camera), tester.getRect(stage));
      expect(find.textContaining('Mia'), findsNothing);
      expect(tester.getSize(mia).shortestSide, greaterThan(40));
      await tester.tapAt(tester.getCenter(mia));
      await tester.pump();
      expect(tester.element(mia), same(face));
      expect(find.textContaining('Mia'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
