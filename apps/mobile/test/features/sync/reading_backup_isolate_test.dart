import 'dart:isolate';

import 'package:common_learn_english/features/reading/data/reading_vocab_lists.dart';
import 'package:common_learn_english/features/reading/domain/reading_doc.dart';
import 'package:common_learn_english/features/sync/data/reading_library_merge.dart';
import 'package:flutter_test/flutter_test.dart';

ReadingLibrarySnapshot _snapshot({required int docs, required int chars}) {
  final List<ReadingDoc> list = <ReadingDoc>[
    for (int i = 0; i < docs; i++)
      ReadingDoc(
        id: 'doc-$i',
        title: 'Book $i',
        sourceType: ReadingSourceType.import,
        plainText: 'word${i * 7} ' * (chars ~/ 8),
        segments: <ReadingSegment>[
          ReadingSegment(text: 'seg $i', startMs: i, endMs: i + 500),
        ],
        createdAt: DateTime.utc(2026, 1, 1).add(Duration(days: i)),
      ),
  ];
  return ReadingLibrarySnapshot(
    docs: list,
    progress: <String, ReadingProgress>{
      for (int i = 0; i < docs; i++)
        'doc-$i': ReadingProgress(
          docId: 'doc-$i',
          offsetChars: i,
          percent: i / docs,
          lastOpenedAt: DateTime.utc(2026, 2, 1),
        ),
    },
    vocabLists: ReadingVocabLists(
      known: <String>{'hello', 'world'},
      focus: <String>{'grammar'},
    ),
  );
}

void main() {
  test('ReadingDoc 快照可以跨 isolate 传递并还原', () async {
    final ReadingLibrarySnapshot local = _snapshot(docs: 40, chars: 6000);
    final Map<String, dynamic> state = local.toStateJson();

    final ReadingLibrarySnapshot remote = await Isolate.run(
      () => ReadingLibrarySnapshot.fromStateJson(state),
    );

    expect(remote.docs.length, local.docs.length);
    expect(remote.docs.first.id, 'doc-0');
    expect(remote.docs.last.plainText.length, local.docs.last.plainText.length);
    expect(remote.docs.first.createdAt, local.docs.first.createdAt);
    expect(remote.progress.length, local.progress.length);
    expect(remote.progress['doc-3']!.offsetChars, 3);
    expect(remote.vocabLists.known, contains('hello'));
    expect(remote.vocabLists.focus, contains('grammar'));
  });

  test('isolate 内合并结果与主线程合并一致', () async {
    final ReadingLibrarySnapshot local = _snapshot(docs: 30, chars: 4000);
    final ReadingLibrarySnapshot remote = await Isolate.run(
      () => ReadingLibrarySnapshot.fromStateJson(
        _snapshot(docs: 30, chars: 4000).toStateJson(),
      ),
    );

    final ReadingLibrarySnapshot inIsolate = await Isolate.run(
      () => mergeReadingLibraries(local, remote),
    );
    final ReadingLibrarySnapshot onMain = mergeReadingLibraries(local, remote);

    expect(
      inIsolate.docs.map((ReadingDoc d) => d.id).toList(),
      onMain.docs.map((ReadingDoc d) => d.id).toList(),
    );
    expect(inIsolate.progress.length, onMain.progress.length);
    expect(inIsolate.vocabLists.known, onMain.vocabLists.known);
  });
}