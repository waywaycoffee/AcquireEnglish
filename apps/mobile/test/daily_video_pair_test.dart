import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:common_learn_english/features/reading/presentation/widgets/daily_video_pair.dart';

void main() {
  test('ten distinct classrooms per cycle with no repeats at boundaries', () {
    String? last;
    for (var cycle = 0; cycle < 20; cycle++) {
      final seen = <String>{};
      for (var i = 0; i < 10; i++) {
        final room = DailyRooms.next();
        expect(room, isNot(last));
        expect(seen.add(room), isTrue);
        last = room;
      }
      expect(seen, unorderedEquals(DailyRooms.scenes));
    }
  });
  testWidgets('small self view swaps twice without recreating the camera', (
    tester,
  ) async {
    const camera = Key('camera');
    const teacher = Key('teacher');
    var toggles = 0;
    Widget view(bool history) => MaterialApp(
      home: Center(
        child: SizedBox(
          width: 390,
          height: 210,
          child: DailyVideoPair(
            teacher: const Placeholder(key: teacher),
            learner: const Placeholder(key: camera),
            label: '仅本机',
            status: 'Mia',
            caption: const Text('字幕'),
            toggleChat: () => toggles++,
            history: history ? const Text('聊天记录') : null,
          ),
        ),
      ),
    );
    await tester.pumpWidget(view(false));
    final element = tester.element(find.byKey(camera));
    final small = tester.getSize(find.byKey(camera)).width;
    expect(small, greaterThan(150));
    expect(
      tester.getCenter(find.byKey(camera)).dx,
      greaterThan(tester.getCenter(find.byKey(teacher)).dx),
    );
    await tester.tapAt(tester.getCenter(find.byKey(camera)));
    await tester.pump();
    expect(tester.getSize(find.byKey(camera)).width, greaterThan(small));
    expect(toggles, 0);
    await tester.tapAt(tester.getCenter(find.byKey(camera)));
    expect(toggles, 1);
    await tester.pumpWidget(view(true));
    expect(find.text('课堂对话'), findsOneWidget);
    await tester.tap(find.byTooltip('返回视频'));
    expect(toggles, 2);
    await tester.pumpWidget(view(false));
    expect(find.text('聊天记录'), findsNothing);
    await tester.tapAt(tester.getCenter(find.byKey(teacher)));
    await tester.pump();
    expect(tester.getSize(find.byKey(camera)).width, lessThanOrEqualTo(small));
    expect(tester.element(find.byKey(camera)), same(element));
  });
}
