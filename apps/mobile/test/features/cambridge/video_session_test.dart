import 'package:common_learn_english/features/cambridge/domain/video_session.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late VideoSeriesCache cache;
  final DateTime now = DateTime(2026, 12, 19);
  const String id = 'netdisk-series-abc';
  const String play = '/api/netdisk/play/1';
  const VideoSeries course = (
    id: id,
    lessons: {'One': play, 'Two': '/api/netdisk/play/2'},
  );
  int all = 0;
  int single = 0;
  String? saved;
  Future<String?> find({
    String name = 'One',
    String? hint = id,
    DateTime? time,
    VideoSeries? response = course,
  }) => cache.lookup(
    now: time ?? now,
    matches: (s) => s == name,
    hint: hint,
    detail: (s) async {
      single++;
      return response;
    },
    catalog: () async {
      all++;
      return [course];
    },
    remember: (s) async {
      saved = s;
    },
  );
  setUp(() {
    cache = VideoSeriesCache('accountA');
    all = 0;
    single = 0;
    saved = null;
  });
  test(
    'only fetch one series, and reuse the authenticated result for siblings',
    () async {
      expect(await find(), play);
      expect(await find(name: 'Two'), '/api/netdisk/play/2');
      expect((single, all, saved), (1, 0, id));
      cache.invalidate();
      await find();
      await find(time: now.add(const Duration(minutes: 9)));
      expect(single, 3);
    },
  );
  test('stale ID and missing local hints fall back to discovery', () async {
    expect(await find(response: null), play);
    expect(saved, id);
    final String key = cache.storageKey;
    cache = VideoSeriesCache('accountB');
    expect(cache.storageKey, isNot(key));
    expect(await find(hint: null), play);
    expect((single, all), (1, 2));
  });
  test(
    'stale links, mismatched series and non-netdisk paths cannot be used',
    () async {
      for (final VideoSeries invalid in <VideoSeries>[
        (id: id, lessons: {'One': '$play?exp=1'}),
        (id: 'other', lessons: {'One': '$play?exp=9999999999'}),
        (id: id, lessons: {'One': 'https://example.org/not-video'}),
      ]) {
        cache.invalidate();
        expect(await find(response: invalid), play);
      }
      expect(all, 3);
      expect(await find(name: 'missing'), isNull);
    },
  );
  test('bounded retry and manual reset', () {
    final VideoRetryBudget b = VideoRetryBudget();
    expect(b.next()!.inMilliseconds, 500);
    expect(b.next()!.inMilliseconds, 1600);
    expect(b.next(), isNull);
    b.reset();
    expect(b.next(), isNotNull);
  });
}
