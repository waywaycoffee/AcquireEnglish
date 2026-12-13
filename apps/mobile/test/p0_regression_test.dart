import 'dart:io';
import 'package:common_learn_english/features/onboarding/presentation/auth_guide_keys.dart';
import 'package:common_learn_english/features/daily_review/domain/daily_review.dart';
import 'package:common_learn_english/features/daily_review/domain/review_gloss.dart';
import 'package:common_learn_english/features/reading/data/reading_cover_cache.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  test('guide completion does not dismiss a new notice', () async {
    final Directory dir = await Directory.systemTemp.createTemp();
    Hive.init(dir.path);
    addTearDown(() async {
      await Hive.close();
      await dir.delete(recursive: true);
    });
    final Box<String> box = await Hive.openBox<String>('prefs');
    restoreStartupAcknowledgements();
    expect(readSessionSplashDone(), isFalse);
    await box.put(kAuthSourceGuideCompleteKey, '1');
    restoreStartupAcknowledgements();
    expect(readSessionSplashDone(), isTrue);
    expect(sessionBetaNoticeDismissed.value, isFalse);
    markSessionBetaNoticeDismissed();
    await box.flush();
    sessionBetaNoticeDismissed.value = false;
    restoreStartupAcknowledgements();
    expect(sessionBetaNoticeDismissed.value, isTrue);
  });
  test('name and acronym have different senses', () {
    String meaning(String sentence) => reviewGloss(
      ReviewSource(
        key: '1',
        kind: ReviewKind.word,
        question: 'alice',
        answer: '计算机缩写',
        english: 'alice',
        chinese: '',
        sourceLabel: '',
        exampleEn: sentence,
      ),
      '计算机缩写',
    );
    expect(meaning('Alice is here.'), contains('爱丽丝'));
    expect(meaning('Start ALICE.'), '计算机缩写');
  });
  test('short words do not steal novel covers', () {
    expect(featuredReadingCoverRelativeForTitle('A'), isNull);
    expect(
      featuredReadingCoverRelativeForTitle('Pride and Prejudice（傲慢与偏见）'),
      contains('d7eb514'),
    );
  });
}
