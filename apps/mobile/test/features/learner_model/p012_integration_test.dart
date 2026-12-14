import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:common_learn_english/features/ai_tutor/domain/private_tutor_daily_theme.dart';
import 'package:common_learn_english/features/daily_review/domain/daily_review.dart';
import 'package:common_learn_english/features/daily_review/domain/review_gloss.dart';
import 'package:common_learn_english/features/learner_model/data/learner_skill_profile_store.dart';
import 'package:common_learn_english/features/learner_model/domain/learner_skill_profile.dart';
import 'package:common_learn_english/features/reading/data/reading_cover_cache.dart';

void main() {
  final now = DateTime(2026, 12, 14, 12);
  ProbeAttempt answer(
    String key,
    int days,
    bool ok, {
    LearnerSkill skill = LearnerSkill.vocab,
  }) => ProbeAttempt(
    skill: skill,
    itemId: key,
    band: 'B1',
    day: now.subtract(Duration(days: days)),
    correct: ok,
  );
  test(
    'same-day retries cannot erase a miss; later success retires the tutor target',
    () {
      final attempts = [
        answer('bridge', 1, false),
        answer('bridge', 1, true),
        answer('bridge', 0, true),
      ];
      expect(firstAttemptsOnly(attempts).map((e) => e.correct), [false, true]);
      expect(personalLesson(attempts.take(1), now).words, ['bridge']);
      expect(
        personalLesson(attempts, now).slug,
        PrivateTutorDailyTheme.forDay(now).slug,
      );
    },
  );
  test(
    'recent listening difficulties select a listening lesson without using raw identifiers',
    () {
      final plan = personalLesson([
        answer('secret-episode:300', 0, false, skill: LearnerSkill.listening),
        answer('expired', 15, false),
      ], now);
      expect(plan.labelZh, '听辨训练');
      expect(plan.words, isNot(contains('expired')));
      expect(plan.slug, isNot(contains('secret')));
    },
  );
  test(
    'real store deduplicates, expires old data, separates accounts and skills',
    () async {
      final dir = await Directory.systemTemp.createTemp();
      Hive.init(dir.path);
      await Hive.openBox<String>('prefs');
      addTearDown(() async {
        await Hive.close();
        await dir.delete(recursive: true);
      });
      final store = LearnerSkillProfileStore('testUser');
      await store.recordProbe(attempt: answer('old', 31, false));
      await store.recordProbe(attempt: answer('bank', 1, false));
      await store.recordProbe(attempt: answer('bank', 1, true));
      for (final w in ['hill', 'long', 'bird', 'fly']) {
        await store.recordProbe(attempt: answer(w, 0, true));
      }
      expect(store.loadProbes(), hasLength(5));
      expect(store.loadProbes().first.correct, isFalse);
      expect(store.load().estimate(LearnerSkill.vocab).band, 'B2');
      expect(store.load().estimate(LearnerSkill.reading).band, 'B1');
      expect(LearnerSkillProfileStore('other').loadProbes(), isEmpty);
    },
  );
  test(
    'switching original sentences also switches translation and does not inherit a seek target',
    () {
      const source = ReviewSource(
        key: 'word:bank',
        kind: ReviewKind.word,
        question: 'bank',
        answer: 'n. 银行；河岸',
        english: 'bank',
        chinese: '银行',
        sourceLabel: 'first',
        startMs: 9000,
        exampleEn: 'At the bank.',
        exampleZh: '在银行。',
        relatedSources: [
          ReviewSourceLink(
            label: 'other',
            english: 'On the river bank.',
            chinese: '在河岸上。',
          ),
        ],
      );
      final other = source.forContext(label: 'other');
      expect(reviewGloss(source, source.answer), '银行');
      expect(
        reviewGloss(
          other,
          source.answer,
          contextual: '银行',
          lookupExample: source.exampleEn,
        ),
        '河岸',
      );
      expect(other.startMs, isNull);
      expect(reviewGloss(other, '岸边；金融机构'), '岸边；金融机构');
    },
  );
  test(
    'cover paths accept catalogue and media-relative names without a doubled extension',
    () {
      for (final path in [
        'covers/abc.jpg',
        'reading/covers/abc.jpg',
        'media/reading/covers/abc.jpg',
        'abc.jpg',
      ]) {
        expect(
          resolveReadingCoverRemoteUrl(path),
          endsWith('/media/reading/covers/abc.jpg'),
        );
      }
    },
  );
}
