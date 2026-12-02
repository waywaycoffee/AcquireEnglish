import 'package:common_learn_english/features/ai_tutor/domain/companion_mode.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('CompanionMode', () {
    test('parse maps ask / companion to askAnytime', () {
      expect(
        CompanionModeX.parse(mode: 'ask'),
        CompanionMode.askAnytime,
      );
      expect(
        CompanionModeX.parse(companion: 'ask_anytime'),
        CompanionMode.askAnytime,
      );
      expect(
        CompanionModeX.parse(mode: 'guided', companion: 'ask_anytime'),
        CompanionMode.askAnytime,
      );
    });

    test('parse maps guided / daily to dailyLesson', () {
      expect(
        CompanionModeX.parse(mode: 'guided'),
        CompanionMode.dailyLesson,
      );
      expect(
        CompanionModeX.parse(companion: 'daily_lesson'),
        CompanionMode.dailyLesson,
      );
      expect(CompanionModeX.parse(), CompanionMode.dailyLesson);
    });

    test('labels and wire values stay product-facing', () {
      expect(CompanionMode.askAnytime.shortLabel, '随时问伴读');
      expect(CompanionMode.dailyLesson.shortLabel, '素材精讲');
      expect(CompanionMode.askAnytime.apiValue, 'ask_anytime');
      expect(CompanionMode.dailyLesson.apiValue, 'daily_lesson');
      expect(CompanionMode.askAnytime.sessionQueryMode, 'ask');
      expect(CompanionMode.dailyLesson.sessionQueryMode, 'guided');
      expect(CompanionMode.askAnytime.railTitle, '伴读');
      expect(
        CompanionMode.askAnytime.greetingHint,
        contains('视频 / 读的小说 / 绘本'),
      );
    });
  });
}

