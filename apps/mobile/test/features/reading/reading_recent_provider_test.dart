import 'dart:io';

import 'package:common_learn_english/features/authentication/presentation/account_storage.dart';
import 'package:common_learn_english/features/reading/presentation/reading_recent_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  test(
    'recent media saves the latest chapter per story across restarts',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'reading-recent-test-',
      );
      Hive.init(directory.path);
      await Hive.openBox<String>('prefs');
      addTearDown(() async {
        await Hive.close();
        await directory.delete(recursive: true);
      });

      final ProviderContainer first = ProviderContainer.test(
        overrides: [studyAccountProvider.overrideWithValue('reader-a')],
      );
      final ReadingRecentNotifier history = first.read(
        readingRecentProvider.notifier,
      );
      await history.record(
        const ReadingRecentItem(
          kind: ReadingRecentKind.comic,
          bookId: 'vocabulary',
          genre: 'school',
          title: 'School Story',
          openedAtMs: 1,
        ),
      );
      await history.record(
        const ReadingRecentItem(
          kind: ReadingRecentKind.pictureBook,
          bookId: 'picture-book',
          title: 'Picture Book',
          openedAtMs: 2,
        ),
      );
      await history.record(
        const ReadingRecentItem(
          kind: ReadingRecentKind.comic,
          bookId: 'vocabulary',
          genre: 'school',
          title: 'School Story',
          chapter: 3,
          openedAtMs: 3,
        ),
      );

      await Hive.close();
      await Hive.openBox<String>('prefs');
      final ProviderContainer reopened = ProviderContainer.test(
        overrides: [studyAccountProvider.overrideWithValue('reader-a')],
      );
      final List<ReadingRecentItem> recent = reopened.read(
        readingRecentProvider,
      );
      expect(recent.map((ReadingRecentItem item) => item.title), <String>[
        'School Story',
        'Picture Book',
      ]);
      expect(recent.first.chapter, 3);

      final ProviderContainer otherAccount = ProviderContainer.test(
        overrides: [studyAccountProvider.overrideWithValue('reader-b')],
      );
      expect(otherAccount.read(readingRecentProvider), isEmpty);
    },
  );
}
