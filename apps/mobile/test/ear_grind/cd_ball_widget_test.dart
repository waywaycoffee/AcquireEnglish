import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:common_learn_english/features/ear_grind/presentation/widgets/cd_ball_widget.dart';

void main() {
  testWidgets('CdBallWidget renders idle / playing / paused', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Row(
            children: <Widget>[
              CdBallWidget(state: CdBallPlaybackState.idle),
              CdBallWidget(state: CdBallPlaybackState.playing, progress: 0.4),
              CdBallWidget(state: CdBallPlaybackState.paused, progress: 0.4),
            ],
          ),
        ),
      ),
    );
    expect(find.byType(CdBallWidget), findsNWidgets(3));
    expect(find.byIcon(Icons.pause_rounded), findsOneWidget);
  });
}
