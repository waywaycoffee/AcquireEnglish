import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce/hive.dart';

import '../../authentication/presentation/account_storage.dart';
import '../data/tapbook_catalog_cache.dart';
import '../data/tapbook_progress_store.dart';

enum ReadingRecentKind { pictureBook, comic }

class ReadingRecentItem {
  const ReadingRecentItem({
    required this.kind,
    required this.bookId,
    required this.title,
    required this.openedAtMs,
    this.coverUrl = '',
    this.genre = '',
    this.chapter = 1,
  });

  factory ReadingRecentItem.fromJson(Map<String, dynamic> json) =>
      ReadingRecentItem(
        kind: ReadingRecentKind.values.byName(json['kind'] as String),
        bookId: json['bookId'] as String,
        title: json['title'] as String,
        openedAtMs: json['openedAtMs'] as int,
        coverUrl: json['coverUrl'] as String? ?? '',
        genre: json['genre'] as String? ?? '',
        chapter: json['chapter'] as int? ?? 1,
      );

  final ReadingRecentKind kind;
  final String bookId;
  final String title;
  final int openedAtMs;
  final String coverUrl;
  final String genre;
  final int chapter;

  Map<String, Object> toJson() => <String, Object>{
    'kind': kind.name,
    'bookId': bookId,
    'title': title,
    'openedAtMs': openedAtMs,
    if (coverUrl.isNotEmpty) 'coverUrl': coverUrl,
    'genre': genre,
    'chapter': chapter,
  };

  bool matches(ReadingRecentItem other) =>
      kind == other.kind && bookId == other.bookId && genre == other.genre;
}

const int readingRecentLimit = 5;
const String _storageKey = 'reading_recent_media_v1';
const String _pictureHistoryStartedKey =
    'reading_recent_picture_history_started';

final NotifierProvider<ReadingRecentNotifier, List<ReadingRecentItem>>
readingRecentProvider =
    NotifierProvider<ReadingRecentNotifier, List<ReadingRecentItem>>(
      ReadingRecentNotifier.new,
    );

class ReadingRecentNotifier extends Notifier<List<ReadingRecentItem>> {
  @override
  List<ReadingRecentItem> build() {
    final String account = ref.watch(studyAccountProvider);
    final String? raw = readStudyStorage(_storageKey, account);
    if (raw == null) return const <ReadingRecentItem>[];
    try {
      return (jsonDecode(raw) as List<dynamic>)
          .map(
            (dynamic row) =>
                ReadingRecentItem.fromJson(row as Map<String, dynamic>),
          )
          .toList(growable: false);
    } on Object {
      return const <ReadingRecentItem>[];
    }
  }

  Future<void> record(ReadingRecentItem item) async {
    final String account = ref.read(studyAccountProvider);
    final List<ReadingRecentItem> next = <ReadingRecentItem>[
      item,
      ...state.where((ReadingRecentItem previous) => !previous.matches(item)),
    ].take(readingRecentLimit).toList(growable: false);
    state = next;
    if (Hive.isBoxOpen('prefs')) {
      final Box<String> box = Hive.box<String>('prefs');
      await box
          .putAll(<String, String>{
            studyStorageKey(_storageKey, account): jsonEncode(next),
            if (item.kind == ReadingRecentKind.pictureBook)
              _pictureHistoryStartedKey: '1',
          })
          .catchError((Object _) {});
    }
  }
}

// Earlier versions saved the last picture book and page without a timestamp.
final FutureProvider<ReadingRecentItem?> legacyRecentPictureBookProvider =
    FutureProvider<ReadingRecentItem?>((Ref ref) async {
      ref.watch(studyAccountProvider);
      if (Hive.isBoxOpen('prefs') &&
          Hive.box<String>('prefs').containsKey(_pictureHistoryStartedKey)) {
        return null;
      }
      final TapbookProgress progress = await TapbookProgressStore.read();
      final String? bookId = progress.bookId;
      if (bookId == null) return null;
      final List<Map<String, dynamic>> catalog =
          await TapbookCatalogCache.read();
      final Map<String, dynamic>? book = catalog
          .where((Map<String, dynamic> row) => row['book_id'] == bookId)
          .firstOrNull;
      return ReadingRecentItem(
        kind: ReadingRecentKind.pictureBook,
        bookId: bookId,
        title: book?['title']?.toString() ?? '上次读过的绘本',
        openedAtMs: 0,
        coverUrl: book?['cover_url']?.toString() ?? '',
      );
    });

final FutureProvider<Map<String, String>> recentPictureBookCoversProvider =
    FutureProvider<Map<String, String>>((Ref ref) async {
      final List<Map<String, dynamic>> rows = await TapbookCatalogCache.read();
      return <String, String>{
        for (final Map<String, dynamic> row in rows)
          if (row['book_id'] is String && row['cover_url'] is String &&
              row['category'] != 'magazine')
            row['book_id'] as String: row['cover_url'] as String,
      };
    });
