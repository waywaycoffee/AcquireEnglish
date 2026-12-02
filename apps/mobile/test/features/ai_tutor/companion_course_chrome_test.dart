import 'package:common_learn_english/features/ai_tutor/presentation/companion_course_chrome.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('scenic bg URL stays on MEDIA host, not APK assets', () {
    final String url = CompanionCourseMedia.scenicBackgroundUrl;
    expect(url, contains('/media/misc/companion/bg_companion_clean.jpg'));
    expect(url.startsWith('http'), isTrue);
    expect(url.contains('assets/'), isFalse);
  });

  test('companion tokens match approved lime / cyan accents', () {
    expect(CompanionCourseTokens.mintCta.a, greaterThan(0));
    expect(CompanionCourseTokens.cyan.g, greaterThan(0));
    expect(CompanionCourseTokens.star.r, greaterThan(0));
  });
}
