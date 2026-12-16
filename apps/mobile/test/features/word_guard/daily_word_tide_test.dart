import 'dart:io';

import 'package:common_learn_english/features/authentication/presentation/account_storage.dart';
import 'package:common_learn_english/features/daily_review/domain/daily_review.dart';
import 'package:common_learn_english/features/word_guard/domain/daily_word_tide.dart';
import 'package:common_learn_english/features/word_guard/presentation/word_guard_collectibles_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  final now = DateTime(2026, 12, 16, 12);
  final tomorrow = now.add(const Duration(days: 1));
  ReviewSource source(
    int index, {
    String? word,
    bool due = false,
    bool learned = true,
  }) => ReviewSource(
    key: 'item:$index',
    kind: ReviewKind.word,
    question: word ?? 'word$index',
    answer: '释义$index',
    english: '',
    chinese: '',
    sourceLabel: 'test',
    legacyLastReview: now.subtract(const Duration(days: 1)),
    legacyReviewCount: learned ? 1 : 0,
    legacyDue: due ? now : tomorrow,
  );
  DailyWordTide? build(List<ReviewSource> sources) => DailyWordTide.create(
    now,
    sources,
    const DailyReviewState().synchronize(sources, now),
    {'item:8'},
  );
  final ten = List.generate(10, (index) => source(index));

  test('到期优先于错词及已学，忽略大小写去重，最多15词', () {
    final tide = build([
      ...List.generate(20, (index) => source(index)),
      source(21, word: ' WORD3 ', due: true),
    ])!;
    expect(tide.cards.length, 15);
    expect(tide.cards.take(3).map((card) => card.reviewKey), [
      'item:21',
      'item:8',
      'item:0',
    ]);
    expect(tide.cards.any((card) => card.reviewKey == 'item:3'), isFalse);
    expect(tideStage.waveCount, 3);
    expect(tideStage.id, 0);
  });

  test('不足十词不以未学词凑数，十词可开局', () {
    expect(build([...ten.take(9), source(12, learned: false)]), isNull);
    final sources = [...ten.take(9), source(12, learned: false)];
    final tide = DailyWordTide.create(
      now,
      sources,
      const DailyReviewState().synchronize(sources, now),
      <String>{},
      learned: {'item:12'},
    );
    expect(tide!.cards.last.reviewKey, 'item:12');
    expect(build(ten)!.cards.length, 10);
  });

  test('只累计实际作答，重复词错答优先', () {
    final answers = TideAnswers();
    final cards = build(ten)!.cards;
    answers.record(cards.first, true);
    answers.record(cards.first, false);
    answers.record(cards.first, true);
    answers.record(cards.last, true);
    expect(answers.results, {
      cards.first.reviewKey: false,
      cards.last.reviewKey: true,
    });
  });

  test('快照重载、账号隔离、首通幂等、跨日重置且主线不变', () async {
    final dir = await Directory.systemTemp.createTemp('tide');
    Hive.init(dir.path);
    await Hive.openBox<String>('prefs');
    addTearDown(() async {
      await Hive.close();
      await dir.delete(recursive: true);
    });
    ProviderContainer user(String account) {
      final container = ProviderContainer(
        overrides: [studyAccountProvider.overrideWithValue(account)],
      );
      addTearDown(container.dispose);
      return container;
    }

    final tide = build(ten)!;
    expect(tide.finish(false).claimed, isFalse);
    final first = user('one');
    final store = first.read(wordGuardCollectiblesProvider.notifier);
    await store.openTide(tide.day, () => tide);
    expect(await store.claimTide(tide.day), isTrue);
    final reload = user('one');
    final again = reload.read(wordGuardCollectiblesProvider.notifier);
    final saved = await again.openTide(tide.day, () => fail('不得重抽'));
    expect(saved!.encode(), tide.finish(true).encode());
    expect(await again.claimTide(tide.day), isFalse);
    expect(reload.read(wordGuardCollectiblesProvider).marbles, 1);
    expect(reload.read(wordGuardCollectiblesProvider).stageStars, isEmpty);
    final other = user('two').read(wordGuardCollectiblesProvider.notifier);
    expect(await other.openTide(tide.day, () => null), isNull);
    final next = reviewDayKey(tomorrow);
    await again.openTide(next, () => DailyWordTide(next, tide.cards, false));
    expect(await again.claimTide(next), isTrue);
    expect(reload.read(wordGuardCollectiblesProvider).marbles, 2);
  });
}
