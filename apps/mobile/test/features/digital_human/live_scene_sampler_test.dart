import 'dart:async';
import 'dart:io';

import 'package:common_learn_english/features/digital_human/data/live_scene_sampler.dart';
// flutter_test supplies the fake clock while our JPEG I/O runs in real time.
// ignore: depend_on_referenced_packages
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  const Duration interval = Duration(seconds: 5);
  final List<int> red = _jpeg(230, 30, 30);
  final List<int> blue = _jpeg(30, 30, 230);
  late Directory temp;
  late FakeAsync clock;
  late LiveSceneSampler sampler;
  late List<int> frame;
  late List<String> sent;
  late int captures;
  late int recognitions;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('mia-sampler-');
    clock = FakeAsync();
    frame = red;
    sent = <String>[];
    captures = 0;
    recognitions = 0;
  });
  tearDown(() => temp.delete(recursive: true));

  void start({
    Future<void>? captureGate,
    Future<String> Function()? describe,
    Future<void> Function(String text)? publish,
  }) {
    sampler = LiveSceneSampler(
      capture: () async {
        final File shot = File('${temp.path}/${++captures}.jpg')
          ..writeAsBytesSync(frame);
        if (captureGate != null) await captureGate;
        return shot.path;
      },
      describe: (String path) async {
        expect(File(path).existsSync(), isTrue);
        recognitions++;
        return describe == null ? 'desk' : await describe();
      },
      publish: (String text) async {
        expect(
          temp.listSync(),
          isEmpty,
          reason: 'Delete the JPEG before publishing',
        );
        if (publish != null) await publish(text);
        sent.add(text);
      },
    );
    addTearDown(sampler.stop);
    // Only the periodic timer uses virtual time. Keep engine JPEG decoding,
    // file I/O and the callback's async continuations on the real event loop.
    runZoned(
      sampler.start,
      zoneSpecification: ZoneSpecification(
        createPeriodicTimer:
            (
              _,
              _,
              Zone zone,
              Duration period,
              void Function(Timer timer) tick,
            ) => clock.run(
              (_) => Timer.periodic(period, zone.bindUnaryCallback(tick)),
            ),
      ),
    );
  }

  Future<void> cleanedUp() async {
    await _until(() => temp.listSync().isEmpty);
    // Let the delete future finish and the sampler release its busy flag.
    await Future<void>.delayed(Duration.zero);
  }

  test('samples immediately, then every five seconds until stopped', () async {
    start();
    sampler.start();
    expect(captures, 1);
    expect(clock.periodicTimerCount, 1);
    await cleanedUp();
    expect(sent, <String>['desk']);
    clock.elapse(const Duration(milliseconds: 4999));
    expect(captures, 1);
    clock.elapse(const Duration(milliseconds: 1));
    expect(captures, 2);
    await cleanedUp();
    clock.elapse(interval);
    expect(captures, 3);
    await cleanedUp();
    sampler
      ..stop()
      ..start();
    expect(clock.periodicTimerCount, 0);
    clock.elapse(interval);
    expect(captures, 3);
  });

  test('skips unchanged frames and publishes only new descriptions', () async {
    start(describe: () async => recognitions < 3 ? 'desk' : 'book');
    await cleanedUp();
    clock.elapse(interval);
    await cleanedUp();
    expect(recognitions, 1);
    frame = blue;
    clock.elapse(interval);
    await cleanedUp();
    expect(recognitions, 2);
    expect(sent, <String>['desk']);
    // The changed frame becomes the baseline even if the labels matched.
    clock.elapse(interval);
    await cleanedUp();
    expect(recognitions, 2);
    frame = red;
    clock.elapse(interval);
    await cleanedUp();
    expect(captures, 5);
    expect(sent, <String>['desk', 'book']);
  });

  test('slow recognition drops ticks without queuing catch-up work', () async {
    final Completer<String> gate = Completer<String>();
    start(describe: () => gate.future);
    await _until(() => recognitions == 1);
    clock.elapse(const Duration(seconds: 16));
    expect(captures, 1);
    gate.complete('desk');
    await cleanedUp();
    expect(sent, <String>['desk']);
    clock.elapse(const Duration(seconds: 3));
    expect(captures, 1);
    clock.elapse(const Duration(seconds: 1));
    expect(captures, 2);
    await cleanedUp();
    expect(recognitions, 1);
  });

  test(
    'stop during capture deletes the late file without recognition',
    () async {
      final Completer<void> gate = Completer<void>();
      start(captureGate: gate.future);
      expect(temp.listSync(), hasLength(1));
      sampler.stop();
      gate.complete();
      await cleanedUp();
      expect(recognitions, 0);
      expect(sent, isEmpty);
    },
  );

  test(
    'stop during recognition discards late text and deletes the file',
    () async {
      final Completer<String> gate = Completer<String>();
      start(describe: () => gate.future);
      await _until(() => recognitions == 1);
      sampler.stop();
      gate.complete('late');
      await cleanedUp();
      clock.elapse(interval);
      expect(captures, 1);
      expect(sent, isEmpty);
    },
  );

  test(
    'a broken frame and failed recognition or publication all retry',
    () async {
      frame = <int>[0xff, 0xd8, 0xff];
      int attempts = 0;
      start(
        describe: () async {
          if (recognitions == 1) throw Exception('recognizer unavailable');
          return 'desk';
        },
        publish: (_) async {
          if (++attempts == 1) throw const SocketException('offline');
        },
      );
      await cleanedUp();
      expect(recognitions, 0);
      frame = red;
      clock.elapse(interval);
      await cleanedUp();
      expect(recognitions, 1);
      expect(attempts, 0);
      clock.elapse(interval);
      await cleanedUp();
      expect(attempts, 1);
      expect(sent, isEmpty);
      clock.elapse(interval);
      await cleanedUp();
      expect(sent, <String>['desk']);
      clock.elapse(interval);
      await cleanedUp();
      expect(captures, 5);
      expect(recognitions, 3);
      expect(attempts, 2);
    },
  );
}

List<int> _jpeg(int r, int g, int b) => img.encodeJpg(
  img.fill(img.Image(width: 96, height: 96), color: img.ColorRgb8(r, g, b)),
);

Future<void> _until(bool Function() ready) async {
  final Stopwatch watch = Stopwatch()..start();
  while (!ready()) {
    if (watch.elapsed > const Duration(seconds: 3)) {
      fail('Timed out waiting for the sampler');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}
