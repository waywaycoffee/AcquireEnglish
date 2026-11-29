import 'package:common_learn_english/features/growth/domain/growth_badge_catalog.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('catalog covers stick effort harvest oral and progress clamps', () {
    expect(kGrowthBadgeCatalog, isNotEmpty);
    expect(
      kGrowthBadgeCatalog.map((GrowthBadgeDef d) => d.category).toSet(),
      containsAll(<GrowthBadgeCategory>[
        GrowthBadgeCategory.stick,
        GrowthBadgeCategory.effort,
        GrowthBadgeCategory.harvest,
        GrowthBadgeCategory.oral,
      ]),
    );

    const GrowthBadgeMetrics metrics = GrowthBadgeMetrics(
      streakDays: 7,
      totalStudyMinutes: 90,
      savedWords: 12,
      articlesRead: 2,
      completedVideos: 1,
      shadowingCount: 6,
    );
    final GrowthBadgeDef streak7 = kGrowthBadgeCatalog.firstWhere(
      (GrowthBadgeDef d) => d.id == 'streak_7',
    );
    expect(metrics.progressFor(streak7), 7);
    expect(
      metrics.progressFor(
        kGrowthBadgeCatalog.firstWhere((GrowthBadgeDef d) => d.id == 'minutes_60'),
      ),
      60,
    );
    expect(
      GrowthBadgeView(
        def: streak7,
        progress: 5,
        unlocked: false,
      ).nearComplete,
      isTrue,
    );
  });
}
