import 'package:flutter_test/flutter_test.dart';
import 'package:common_learn_english/features/serial_manga/domain/shared_vocab_novel.dart';
import 'package:common_learn_english/features/serial_manga/presentation/shared_novel_genre_sheet.dart';

SharedNovelGenreItem _item({
  required String genre,
  required String status,
  bool ready = false,
}) {
  return SharedNovelGenreItem(
    genre: genre,
    label: genre,
    hook: '',
    status: status,
    ready: ready,
  );
}

void main() {
  group('sharedNovelNeedsGenrePrompt', () {
    test('prompts when catalog has only missing genres', () {
      final List<SharedNovelGenreItem> items = <SharedNovelGenreItem>[
        _item(genre: '校园', status: 'missing'),
        _item(genre: '科幻', status: 'missing'),
      ];
      expect(sharedNovelNeedsGenrePrompt(items), isTrue);
    });

    test('skips when any genre is ready', () {
      final List<SharedNovelGenreItem> items = <SharedNovelGenreItem>[
        _item(genre: '校园', status: 'ready', ready: true),
        _item(genre: '科幻', status: 'missing'),
      ];
      expect(sharedNovelNeedsGenrePrompt(items), isFalse);
    });

    test('skips when any genre is generating', () {
      final List<SharedNovelGenreItem> items = <SharedNovelGenreItem>[
        _item(genre: '校园', status: 'generating'),
        _item(genre: '科幻', status: 'missing'),
      ];
      expect(sharedNovelNeedsGenrePrompt(items), isFalse);
    });

    test('does not prompt on empty catalog', () {
      expect(sharedNovelNeedsGenrePrompt(const <SharedNovelGenreItem>[]), isFalse);
    });
  });
}
