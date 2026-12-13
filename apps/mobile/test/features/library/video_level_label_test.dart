import 'package:common_learn_english/features/library/domain/video_difficulty.dart';
import 'package:common_learn_english/features/library/presentation/library_mock_data.dart';
import 'package:common_learn_english/features/library/presentation/video_difficulty_provider.dart';
import 'package:common_learn_english/features/library/presentation/widgets/video_level_label.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _NoScan extends VideoDifficultyNotifier {
  @override
  VideoDifficultyState build() => const VideoDifficultyState();
}

void main() {
  test('unsupported import defaults do not become ratings', () {
    for (final String source in <String>['Bilibili', 'YouTube']) {
      final LibraryCourseData course = emptyLibraryCourse.copyWith(
        level: 'A2',
        sourceLabel: source,
        title: 'Basic conversation',
      );
      expect(audienceLabel(course, null), '水平待评估');
      expect(resolvedCourseCefr(course, null), isNull);
      expect(
        audienceLabel(course.copyWith(title: 'Conversation B2'), null),
        '适合 B2 · 中高级',
      );
    }
  });
  test('subtitle result takes priority and ranges remain intact', () {
    final LibraryCourseData course = emptyLibraryCourse.copyWith(
      level: 'B1–B2',
    );
    expect(audienceLabel(course, null), '适合 B1–B2');
    const VideoDifficultyEstimate result = VideoDifficultyEstimate(
      cefr: 'C1',
      top3000Coverage: 0.65,
      tokenCount: 210,
      typeCount: 125,
      fingerprint: 'sample',
      computedAtMs: 1,
    );
    expect(audienceLabel(course, result), '适合 约 C1 · 高级');
  });
  testWidgets('small covers show the level without overflow', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        // ignore: always_specify_types
        overrides: [videoDifficultyProvider.overrideWith(_NoScan.new)],
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 84,
              child: VideoLevelLabel(
                course: emptyLibraryCourse.copyWith(level: 'B2'),
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('适合 B2 · 中高级'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
