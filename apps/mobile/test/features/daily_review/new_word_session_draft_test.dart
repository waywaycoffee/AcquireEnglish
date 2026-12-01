import 'dart:io';

import 'package:common_learn_english/features/daily_review/data/new_word_session_draft.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('ae_draft_');
    Hive.init(tempDir.path);
    if (!Hive.isBoxOpen('prefs')) {
      await Hive.openBox<String>('prefs');
    }
    await Hive.box<String>('prefs').clear();
  });

  tearDown(() async {
    if (Hive.isBoxOpen('prefs')) {
      await Hive.box<String>('prefs').close();
    }
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  test('draft store isolates batches by syllabus book id', () async {
    final DateTime now = DateTime.now();
    final NewWordSessionDraftStore gaokao = NewWordSessionDraftStore(
      account: 'u1',
      bookId: 'gaokao_core',
    );
    final NewWordSessionDraftStore cet4 = NewWordSessionDraftStore(
      account: 'u1',
      bookId: 'cet4_core',
    );

    await gaokao.save(
      NewWordSessionDraft(
        wordKeys: const <String>['syllabus:gaokao_core:drive'],
        stage: 0,
        index: 0,
        round: 0,
        updatedAt: now,
      ),
    );

    expect(gaokao.load(now)?.wordKeys.first, 'syllabus:gaokao_core:drive');
    expect(cet4.load(now), isNull);

    await cet4.save(
      NewWordSessionDraft(
        wordKeys: const <String>['syllabus:cet4_core:hair'],
        stage: 0,
        index: 0,
        round: 0,
        updatedAt: now,
      ),
    );
    expect(cet4.load(now)?.wordKeys.first, 'syllabus:cet4_core:hair');
    expect(gaokao.load(now)?.wordKeys.first, 'syllabus:gaokao_core:drive');
  });

  test('draft rejects keys from another book', () async {
    final DateTime now = DateTime.now();
    final NewWordSessionDraftStore store = NewWordSessionDraftStore(
      account: 'u1',
      bookId: 'gaokao_core',
    );
    // Simulate a corrupted / cross-book draft written under this key.
    await Hive.box<String>('prefs').put(
      store.storageKey,
      '{"wordKeys":["syllabus:cet4_core:ability"],"stage":0,"index":0,"round":0,'
      '"updatedAt":"${now.toIso8601String()}","deferred":[],"mistakes":[],'
      '"saved":[],"phonicsOpen":false,"sentenceIndex":0,"sentenceFilled":false,'
      '"complete":false}',
    );
    expect(store.load(now), isNull);
  });

  test('draft store isolates sequential vs shuffle modes', () async {
    final DateTime now = DateTime.now();
    final NewWordSessionDraftStore sequential = NewWordSessionDraftStore(
      account: 'u1',
      bookId: 'gaokao_core',
      mode: 'sequential',
    );
    final NewWordSessionDraftStore shuffle = NewWordSessionDraftStore(
      account: 'u1',
      bookId: 'gaokao_core',
      mode: 'shuffle',
    );

    await sequential.save(
      NewWordSessionDraft(
        wordKeys: const <String>['syllabus:gaokao_core:zebra'],
        stage: 0,
        index: 0,
        round: 0,
        updatedAt: now,
      ),
    );
    expect(sequential.load(now)?.wordKeys.first, 'syllabus:gaokao_core:zebra');
    expect(shuffle.load(now), isNull);

    await shuffle.save(
      NewWordSessionDraft(
        wordKeys: const <String>['syllabus:gaokao_core:apple'],
        stage: 1,
        index: 0,
        round: 0,
        updatedAt: now,
      ),
    );
    expect(shuffle.load(now)?.wordKeys.first, 'syllabus:gaokao_core:apple');
    expect(sequential.load(now)?.wordKeys.first, 'syllabus:gaokao_core:zebra');
    expect(sequential.storageKey, isNot(shuffle.storageKey));
  });
}
