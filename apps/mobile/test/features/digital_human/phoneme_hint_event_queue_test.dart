import 'package:flutter_test/flutter_test.dart';

import 'package:common_learn_english/features/digital_human/data/phoneme_hint_event_queue.dart';
import 'package:common_learn_english/features/digital_human/domain/phoneme_hint_telemetry.dart';

PhonemeHintEvent _event(String word, {String? tap}) => PhonemeHintEvent(
  word: word,
  phonemes: const <String>['/θ/'],
  source: 'lexicon',
  charId: 'emma',
  surface: 'peer_oral',
  tappedPhoneme: tap,
  at: DateTime(2026, 12, 4),
);

void main() {
  group('PhonemeHintEventQueue', () {
    test('满批立即发送，kind 按是否点击区分', () async {
      final List<List<Map<String, Object?>>> posted =
          <List<Map<String, Object?>>>[];
      final PhonemeHintEventQueue queue = PhonemeHintEventQueue(
        post: (List<Map<String, Object?>> batch) async => posted.add(batch),
        batchSize: 3,
        flushDelay: const Duration(seconds: 30),
      );

      queue.add(_event('a'));
      queue.add(_event('b', tap: '/θ/'));
      expect(posted, isEmpty);

      queue.add(_event('c'));
      await Future<void>.delayed(const Duration(milliseconds: 10));

      expect(posted.length, 1);
      expect(posted.single.length, 3);
      expect(posted.single[0]['kind'], 'exposure');
      expect(posted.single[1]['kind'], 'tap');
      expect(posted.single[0]['word'], 'a');
      expect(posted.single[0]['phonemes'], <String>['/θ/']);
      queue.dispose();
    });

    test('未满批时到点自动发送', () async {
      final List<List<Map<String, Object?>>> posted =
          <List<Map<String, Object?>>>[];
      final PhonemeHintEventQueue queue = PhonemeHintEventQueue(
        post: (List<Map<String, Object?>> batch) async => posted.add(batch),
        batchSize: 99,
        flushDelay: const Duration(milliseconds: 20),
      );

      queue.add(_event('a'));
      await Future<void>.delayed(const Duration(milliseconds: 60));

      expect(posted.length, 1);
      expect(posted.single.length, 1);
      queue.dispose();
    });

    test('发送失败整批回到队首，下一轮重试清空', () async {
      int attempts = 0;
      final PhonemeHintEventQueue queue = PhonemeHintEventQueue(
        post: (List<Map<String, Object?>> batch) async {
          attempts++;
          if (attempts == 1) {
            throw StateError('offline');
          }
        },
        batchSize: 2,
        flushDelay: const Duration(milliseconds: 20),
      );

      queue.add(_event('a'));
      queue.add(_event('b'));
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(queue.pendingCount, 2);

      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(attempts, greaterThanOrEqualTo(2));
      expect(queue.pendingCount, 0);
      queue.dispose();
    });

    test('超出容量丢最旧的', () {
      final PhonemeHintEventQueue queue = PhonemeHintEventQueue(
        post: (List<Map<String, Object?>> batch) async {},
        batchSize: 99,
        flushDelay: const Duration(seconds: 30),
        capacity: 2,
      );

      queue.add(_event('a'));
      queue.add(_event('b'));
      queue.add(_event('c'));
      expect(queue.pendingCount, 2);
      queue.dispose();
    });
  });
}
