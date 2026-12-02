import 'dart:io';

import 'package:common_learn_english/features/ai_tutor/data/companion_teach_queue_store.dart';
import 'package:common_learn_english/features/ai_tutor/domain/companion_teach_policy.dart';
import 'package:common_learn_english/features/daily_path/data/today_journey_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('companion_teach_queue');
    Hive.init(directory.path);
    await Hive.openBox<String>('prefs');
  });

  tearDown(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  test('enqueueSilent only records under jingjiang policy', () async {
    final CompanionTeachQueueStore store = CompanionTeachQueueStore(
      'learner',
      DateTime(2026, 12, 2),
    );

    expect(
      await store.enqueueSilent(
        policy: CompanionTeachPolicy.banxue,
        materialType: 'episode',
        materialId: 'ep-1',
        excerpt: 'Hello world',
        force: true,
      ),
      isFalse,
    );
    expect(store.isEmpty, isTrue);

    expect(
      await store.enqueueSilent(
        policy: CompanionTeachPolicy.jingjiang,
        materialType: 'episode',
        materialId: 'ep-1',
        excerpt: 'Hello world',
        passage: 'Hello world\n你好世界',
        timeSeconds: 12.5,
        force: true,
      ),
      isTrue,
    );
    expect(store.length, 1);
    expect(store.items.first.materialId, 'ep-1');
    expect(store.items.first.timeSeconds, 12.5);
  });

  test('dedupes fingerprint and respects cooldown', () async {
    final CompanionTeachQueueStore store = CompanionTeachQueueStore(
      'learner',
      DateTime(2026, 12, 2),
    );
    final DateTime t0 = DateTime(2026, 12, 2, 10);

    expect(
      await store.enqueueSilent(
        policy: CompanionTeachPolicy.jingjiang,
        materialType: 'reading',
        materialId: 'book-1',
        excerpt: 'Once upon a time',
        time: t0,
        force: true,
      ),
      isTrue,
    );
    expect(
      await store.enqueueSilent(
        policy: CompanionTeachPolicy.jingjiang,
        materialType: 'reading',
        materialId: 'book-1',
        excerpt: 'Once upon a time',
        time: t0.add(const Duration(seconds: 5)),
        force: true,
      ),
      isFalse,
    );
    expect(
      await store.enqueueSilent(
        policy: CompanionTeachPolicy.jingjiang,
        materialType: 'reading',
        materialId: 'book-1',
        excerpt: 'A different line',
        time: t0.add(const Duration(seconds: 10)),
      ),
      isFalse,
    );
    expect(
      await store.enqueueSilent(
        policy: CompanionTeachPolicy.jingjiang,
        materialType: 'reading',
        materialId: 'book-1',
        excerpt: 'A different line',
        time: t0.add(const Duration(seconds: 50)),
      ),
      isTrue,
    );
    expect(store.length, 2);
  });

  test('gate requires videoDone and readingDone with pending items', () async {
    final DateTime day = DateTime(2026, 12, 2);
    final CompanionTeachQueueStore queue =
        CompanionTeachQueueStore('learner', day);
    final TodayJourneyStore journey = TodayJourneyStore('learner', day);

    await journey.saveQuotas(
      videoMinutes: 20,
      vocabCount: 0,
      readingWords: 500,
    );
    await queue.enqueueSilent(
      policy: CompanionTeachPolicy.jingjiang,
      materialType: 'episode',
      materialId: 'ep-2',
      excerpt: 'Knowledge point',
      force: true,
    );

    expect(queue.canOfferBatch(journey.studyPlan), isFalse);
    expect(queue.shouldPromptBatch(journey.studyPlan), isFalse);

    await journey.saveProgress(
      videoDoneMs: 20 * 60 * 1000,
      readingWordsDone: 500,
    );
    expect(journey.studyPlan.videoDone, isTrue);
    expect(journey.studyPlan.readingDone, isTrue);
    expect(queue.canOfferBatch(journey.studyPlan), isTrue);
    expect(queue.shouldPromptBatch(journey.studyPlan), isTrue);

    await queue.dismissPrompt();
    expect(queue.shouldPromptBatch(journey.studyPlan), isFalse);
    expect(queue.canOfferBatch(journey.studyPlan), isTrue);

    await queue.markBatchCompletedAndClear();
    expect(queue.isEmpty, isTrue);
    expect(queue.canOfferBatch(journey.studyPlan), isFalse);
  });

  test('policy store round-trips in prefs', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    expect(
      CompanionTeachPolicyX.parse(null),
      CompanionTeachPolicy.off,
    );
    await CompanionTeachPolicyStore.save(CompanionTeachPolicy.jingjiang);
    expect(CompanionTeachPolicyStore.load(), CompanionTeachPolicy.jingjiang);
    expect(
      await CompanionTeachPolicyStore.loadAsync(),
      CompanionTeachPolicy.jingjiang,
    );
    expect(CompanionTeachPolicyX.parse('banxue').isBanxue, isTrue);
  });

  test('buildBatchPassage joins queued excerpts', () async {
    final CompanionTeachQueueStore store = CompanionTeachQueueStore(
      'learner',
      DateTime(2026, 12, 2),
    );
    await store.enqueueSilent(
      policy: CompanionTeachPolicy.jingjiang,
      materialType: 'episode',
      materialId: 'a',
      excerpt: 'First point',
      force: true,
    );
    await store.enqueueSilent(
      policy: CompanionTeachPolicy.jingjiang,
      materialType: 'reading',
      materialId: 'b',
      excerpt: 'Second point',
      force: true,
    );
    final String passage = store.buildBatchPassage();
    expect(passage, contains('First point'));
    expect(passage, contains('Second point'));
    expect(store.buildBatchExcerpt(), contains('2'));
  });
}
