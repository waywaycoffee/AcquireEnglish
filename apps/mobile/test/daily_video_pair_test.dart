import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:common_learn_english/features/reading/presentation/widgets/daily_video_pair.dart';

void main() {
  testWidgets('small self view swaps twice without recreating the camera', (
    tester,
  ) async {
    const camera = Key('camera');
    const teacher = Key('teacher');
    Widget view(bool history) => MaterialApp(
      home: Center(
        child: SizedBox(
          width: 390,
          height: 210,
          child: DailyVideoPair(
            teacher: const Placeholder(key: teacher),
            learner: const Placeholder(key: camera),
            label: '仅本机',
            history: history ? const Text('聊天记录') : null,
          ),
        ),
      ),
    );
    await tester.pumpWidget(view(true));
    final element = tester.element(find.byKey(camera));
    final small = tester.getSize(find.byKey(camera)).width;
    expect(
      tester.getCenter(find.byKey(camera)).dx,
      lessThan(tester.getCenter(find.byKey(teacher)).dx),
    );
    await tester.tapAt(tester.getCenter(find.byKey(camera)));
    await tester.pump();
    expect(tester.getSize(find.byKey(camera)).width, greaterThan(small));
    await tester.pumpWidget(view(false));
    expect(find.text('聊天记录'), findsNothing);
    await tester.tapAt(tester.getCenter(find.byKey(teacher)));
    await tester.pump();
    expect(tester.getSize(find.byKey(camera)).width, lessThanOrEqualTo(small));
    expect(tester.element(find.byKey(camera)), same(element));
  });
}
