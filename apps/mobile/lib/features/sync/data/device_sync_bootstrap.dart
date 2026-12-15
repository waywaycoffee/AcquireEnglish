import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:dio/dio.dart';
import 'package:hive_ce/hive.dart';

import '../../../constants/endpoints.dart';
import '../../authentication/presentation/account_storage.dart';
import '../../authentication/presentation/auth_session.dart';
import '../../daily_review/presentation/daily_review_provider.dart';
import '../../exam/data/exam_error_book_store.dart';
import '../../home/presentation/read_aloud_report_provider.dart';
import '../../exam/domain/exam_profile.dart';
import '../../exam/presentation/exam_profile_provider.dart';
import '../../reading/data/reading_vocab_lists.dart';
import '../../reading/domain/reading_doc.dart';
import '../../reading/domain/reading_shelf_prune.dart';
import '../../reading/presentation/reading_library_provider.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../words/domain/word_review_settings.dart';
import '../../words/presentation/word_book_provider.dart';
import '../../words/presentation/word_review_settings_provider.dart';
import '../../writing/data/writing_draft_store.dart';
import '../../writing/domain/writing_models.dart';
import 'acquire_api_client.dart';
import 'document_revision_store.dart';
import 'phrase_sync_service.dart';
import 'personal_records.dart';
import 'progress_sync_service.dart';
import 'reading_library_merge.dart';
import 'vocab_sync_service.dart';
import 'wordbook_merge.dart';

const List<String> kLearningModuleKinds = <String>[
  'ipa',
  'phonics',
  'chunks',
  'listening',
  'dialogue',
];

/// Pull (and optionally push) all cross-device study domains after login/resume.
Future<void> runDeviceSyncBootstrap(
  dynamic ref, {
  bool pushLocal = false,
  void Function(String)? onFailure,
}) async {
  final AuthSessionState session =
      ref.read(authSessionProvider) as AuthSessionState;
  if (!session.isLoggedIn || session.accessToken.isEmpty) return;
  final String account = ref.read(studyAccountProvider) as String;
  final AcquireApiClient api =
      ref.read(acquireApiClientProvider) as AcquireApiClient;

  Map<String, dynamic> status = <String, dynamic>{};
  try {
    status = await api.syncStatus(token: session.accessToken);
  } catch (_) {
    onFailure?.call('同步状态');
  }

  Future<void> checked(String name, Future<void> Function() job) async {
    try {
      if (ref.read(studyAccountProvider) != account) throw StateError('账号已切换');
      await job();
    } catch (_) {
      onFailure?.call(name);
    }
  }

  await Future.wait(<Future<void>>[
    checked(
      '朗读',
      () => (ref.read(readAloudReportProvider.notifier) as ReadAloudReport)
          .sync(),
    ),
    checked('视频进度', () async {
      await (ref.read(progressSyncServiceProvider) as ProgressSyncService)
          .syncPending();
    }),
    checked('收藏词', () async {
      await (ref.read(vocabSyncServiceProvider) as VocabSyncService)
          .pullAndMerge();
    }),
    checked('短语', () async {
      await (ref.read(phraseSyncServiceProvider) as PhraseSyncService)
          .pullAndMerge();
    }),
    checked(
      '阅读书架',
      () => _syncReadingBackup(
        ref,
        api,
        session.accessToken,
        account,
        status,
        pushLocal,
      ),
    ),
    checked(
      '词书',
      () => _syncWordbookBackup(
        ref,
        api,
        session.accessToken,
        account,
        status,
        pushLocal,
      ),
    ),
    checked(
      '学习设置',
      () => _syncAppSettingsBackup(
        ref,
        api,
        session.accessToken,
        account,
        status,
        pushLocal,
      ),
    ),
    checked(
      '学习模块',
      () => syncLearningModules(ref, api, account, session.accessToken),
    ),
    checked('复习', () async {
      await (ref.read(dailyReviewProvider.notifier) as dynamic)
          .syncCloudBackup();
    }),
  ]);

  if (pushLocal) {
    await checked('收藏词', () async {
      final result =
          await (ref.read(vocabSyncServiceProvider) as VocabSyncService)
              .pushAllFavorites();
      if (result.failed > 0) throw StateError('部分上传失败');
    });
    await checked('短语', () async {
      final result =
          await (ref.read(phraseSyncServiceProvider) as PhraseSyncService)
              .pushAll();
      if (result.failed > 0) throw StateError('部分上传失败');
    });
  }
}

Map<String, Object?> _asObjectMap(
  Map<dynamic, dynamic> item,
) => <String, Object?>{
  for (final MapEntry<dynamic, dynamic> e in item.entries) '${e.key}': e.value,
};

void _requireAccount(dynamic ref, String account, String token) {
  if (account.isEmpty ||
      ref.read(studyAccountProvider) != account ||
      ref.read(authSessionProvider).accessToken != token) {
    throw StateError('账号已切换');
  }
}

Future<void> _syncReadingBackup(
  dynamic ref,
  AcquireApiClient api,
  String token,
  String account,
  Map<String, dynamic> status,
  bool pushLocal,
) async {
  final int remoteRev = (status['reading'] as num?)?.toInt() ?? -1;
  final int localRev = DocumentRevisionStore.read('reading', account);
  final ReadingLibraryState library =
      ref.read(readingLibraryProvider) as ReadingLibraryState;
  final ReadingVocabLists lists =
      ref.read(readingVocabListsProvider) as ReadingVocabLists;
  ReadingLibrarySnapshot local = ReadingLibrarySnapshot(
    docs: library.userDocs,
    progress: library.progress,
    vocabLists: lists,
  );

  ({int revision, Map<String, dynamic>? state}) cloud;
  if (remoteRev == 0 &&
      localRev == 0 &&
      local.docs.isEmpty &&
      local.progress.isEmpty) {
    return;
  }
  if (remoteRev >= 0 && remoteRev == localRev && !pushLocal) {
    // Still pull if we have never applied (empty local shelf).
    if (local.docs.isNotEmpty || local.progress.isNotEmpty) return;
  }

  cloud = await api.documentBackup(Endpoints.readingBackup, token: token);
  _requireAccount(ref, account, token);

  final ReadingLibrarySnapshot? incoming = cloud.state == null
      ? null
      : await _mergeReadingBackup(local, cloud.state!);

  if (incoming != null) {
    _requireAccount(ref, account, token);
    await _applyReadingBackup(ref, incoming, account, token);
    local = incoming;
  } else {
    local = _shelfDropSeedSnapshot(local);
  }

  await DocumentRevisionStore.write('reading', account, cloud.revision);

  if (!pushLocal && incoming != null && cloud.revision == localRev) return;

  try {
    final ({int revision, Map<String, dynamic>? state}) uploaded = await api
        .documentBackup(
          Endpoints.readingBackup,
          token: token,
          revision: cloud.revision,
          state: await _readingUploadState(local),
        );
    await DocumentRevisionStore.write('reading', account, uploaded.revision);
  } on DioException catch (error) {
    if (error.response?.statusCode != 409) rethrow;
    final ({int revision, Map<String, dynamic>? state}) again = await api
        .documentBackup(Endpoints.readingBackup, token: token);
    if (again.state == null) rethrow;
    final ReadingLibrarySnapshot merged = await _mergeReadingBackup(
      local,
      again.state!,
    );
    _requireAccount(ref, account, token);
    await _applyReadingBackup(ref, merged, account, token);
    final ({int revision, Map<String, dynamic>? state}) uploaded = await api
        .documentBackup(
          Endpoints.readingBackup,
          token: token,
          revision: again.revision,
          state: await _readingUploadState(merged),
        );
    await DocumentRevisionStore.write('reading', account, uploaded.revision);
  }
}

/// 阅读备份是 5MB 级的 blob：解析 + 合并 + 瘦身在主 isolate 上要跑好几秒。
/// 鸿蒙的看门狗 6 秒判定主线程卡死会直接杀进程（THREAD_BLOCK_6S），
/// 所以这段纯计算整体下沉到后台 isolate；isolate 不可用时退回主线程。
Future<ReadingLibrarySnapshot> _mergeReadingBackup(
  ReadingLibrarySnapshot local,
  Map<String, dynamic> state,
) async {
  try {
    return await Isolate.run(
      () => _shelfDropSeedSnapshot(
        mergeReadingLibraries(
          local,
          ReadingLibrarySnapshot.fromStateJson(state),
        ),
      ),
    );
  } catch (_) {
    return _shelfDropSeedSnapshot(
      mergeReadingLibraries(local, ReadingLibrarySnapshot.fromStateJson(state)),
    );
  }
}

Future<Map<String, dynamic>> _readingUploadState(
  ReadingLibrarySnapshot snap,
) async {
  try {
    return await Isolate.run(
      () => shrinkReadingSnapshotForUpload(snap).toStateJson(),
    );
  } catch (_) {
    return shrinkReadingSnapshotForUpload(snap).toStateJson();
  }
}

Future<void> _applyReadingBackup(
  dynamic ref,
  ReadingLibrarySnapshot snap,
  String account,
  String token,
) async {
  await (ref.read(readingLibraryProvider.notifier) as ReadingLibraryNotifier)
      .replaceUserLibraryFromCloud(
        userDocs: snap.docs,
        progress: snap.progress,
      );
  _requireAccount(ref, account, token);
  await (ref.read(readingVocabListsProvider.notifier)
          as ReadingVocabListsNotifier)
      .replaceFromCloud(snap.vocabLists);
}

ReadingLibrarySnapshot _shelfDropSeedSnapshot(ReadingLibrarySnapshot snap) {
  final List<ReadingDoc> kept = prunePersonalReadingShelf(snap.docs);
  final Set<String> ids = kept.map((ReadingDoc d) => d.id).toSet();
  return ReadingLibrarySnapshot(
    docs: kept,
    progress: <String, ReadingProgress>{
      for (final MapEntry<String, ReadingProgress> e in snap.progress.entries)
        if (ids.contains(e.key)) e.key: e.value,
    },
    vocabLists: snap.vocabLists,
  );
}

Future<void> _syncWordbookBackup(
  dynamic ref,
  AcquireApiClient api,
  String token,
  String account,
  Map<String, dynamic> status,
  bool pushLocal,
) async {
  final int remoteRev = (status['wordbook'] as num?)?.toInt() ?? -1;
  final int localRev = DocumentRevisionStore.read('wordbook', account);
  List<WordEntry> local = List<WordEntry>.from(
    ref.read(wordBookProvider) as List<WordEntry>,
  );

  Map<String, dynamic>? streak;
  if (Hive.isBoxOpen('prefs')) {
    final String? raw = Hive.box<String>('prefs').get('word_review_streak_v1');
    if (raw != null && raw.isNotEmpty) {
      try {
        streak = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      } catch (_) {}
    }
  }

  if (remoteRev == 0 && localRev == 0 && local.isEmpty) return;
  if (remoteRev >= 0 &&
      remoteRev == localRev &&
      !pushLocal &&
      local.isNotEmpty) {
    return;
  }

  late final ({int revision, Map<String, dynamic>? state}) cloud;
  cloud = await api.documentBackup(Endpoints.wordbookBackup, token: token);
  _requireAccount(ref, account, token);

  if (cloud.state != null) {
    final Object? rawEntries = cloud.state!['entries'];
    final List<WordEntry> remote = <WordEntry>[];
    if (rawEntries is List) {
      for (final Object? item in rawEntries) {
        if (item is! Map) continue;
        try {
          remote.add(WordEntry.fromJson(_asObjectMap(item)));
        } catch (_) {}
      }
    }
    local = mergeWordBooks(local, remote);
    _requireAccount(ref, account, token);
    await (ref.read(wordBookProvider.notifier) as WordBookNotifier)
        .replaceFromCloud(local);

    final Object? remoteStreak = cloud.state!['streak'];
    if (remoteStreak is Map && Hive.isBoxOpen('prefs')) {
      await Hive.box<String>(
        'prefs',
      ).put('word_review_streak_v1', jsonEncode(remoteStreak));
      streak = Map<String, dynamic>.from(remoteStreak);
    }
  }

  await DocumentRevisionStore.write('wordbook', account, cloud.revision);

  final Map<String, dynamic> payload = <String, dynamic>{
    'version': 1,
    'entries': local.map((WordEntry e) => e.toJson()).toList(),
    if (streak != null) 'streak': streak,
  };

  try {
    final uploaded = await api.documentBackup(
      Endpoints.wordbookBackup,
      token: token,
      revision: cloud.revision,
      state: payload,
    );
    await DocumentRevisionStore.write('wordbook', account, uploaded.revision);
  } on DioException catch (error) {
    if (error.response?.statusCode != 409) rethrow;
    final again = await api.documentBackup(
      Endpoints.wordbookBackup,
      token: token,
    );
    if (again.state == null) rethrow;
    final Object? rawEntries = again.state!['entries'];
    final List<WordEntry> remote = <WordEntry>[];
    if (rawEntries is List) {
      for (final Object? item in rawEntries) {
        if (item is! Map) continue;
        try {
          remote.add(WordEntry.fromJson(_asObjectMap(item)));
        } catch (_) {}
      }
    }
    final List<WordEntry> merged = mergeWordBooks(local, remote);
    _requireAccount(ref, account, token);
    await (ref.read(wordBookProvider.notifier) as WordBookNotifier)
        .replaceFromCloud(merged);
    final uploaded = await api.documentBackup(
      Endpoints.wordbookBackup,
      token: token,
      revision: again.revision,
      state: <String, dynamic>{
        'version': 1,
        'entries': merged.map((WordEntry e) => e.toJson()).toList(),
        if (streak != null) 'streak': streak,
      },
    );
    await DocumentRevisionStore.write('wordbook', account, uploaded.revision);
  }
}

Future<void> _syncAppSettingsBackup(
  dynamic ref,
  AcquireApiClient api,
  String token,
  String account,
  Map<String, dynamic> status,
  bool pushLocal,
) async {
  final int remoteRev = (status['appSettings'] as num?)?.toInt() ?? -1;
  final int localRev = DocumentRevisionStore.read('appSettings', account);

  final LearningSettingsNotifier settingsNotifier =
      ref.read(learningSettingsProvider.notifier) as LearningSettingsNotifier;
  final Map<String, Object?> localSettings = settingsNotifier.toSyncJson();
  final String localBiliCookie = '${localSettings['bilibiliSessdata'] ?? ''}'
      .trim();

  final box = Hive.box<String>('prefs');
  final key = studyStorageKey('personal_records_sync_v1', account);
  final base = jsonDecode(box.get(key) ?? '{}') as RecordJson;
  RecordJson localRecords() => {
    'examProfile': (ref.read(examProfileProvider) as ExamProfile).toJson(),
    'examErrorBook': (ref.read(examErrorBookProvider) as List<ExamErrorItem>)
        .map((e) => e.toJson())
        .toList(),
    'writingDrafts': (ref.read(writingDraftsProvider) as List<WritingDraft>)
        .map((e) => e.toJson())
        .toList(),
  };
  if (remoteRev > 0 &&
      remoteRev == localRev &&
      !pushLocal &&
      jsonEncode(base) == jsonEncode(localRecords()))
    return;

  late final ({int revision, Map<String, dynamic>? state}) cloud;
  cloud = await api.documentBackup(Endpoints.appSettingsBackup, token: token);
  _requireAccount(ref, account, token);

  bool cloudMissingBiliCookie = false;
  if (cloud.state != null) {
    final Object? ls = cloud.state!['learningSettings'];
    if (ls is Map && ls.isNotEmpty) {
      final String cloudCookie = '${ls['bilibiliSessdata'] ?? ''}'.trim();
      cloudMissingBiliCookie =
          localBiliCookie.isNotEmpty && cloudCookie.isEmpty;
      if (pushLocal) {
        // Local edit triggered this sync (e.g. digital-human picker). Do NOT
        // apply cloud first — that used to wipe digitalHumanId back to mia
        // and then re-upload the stale cloud persona.
        if (localBiliCookie.isEmpty && cloudCookie.isNotEmpty) {
          final Map<String, dynamic> patched = Map<String, dynamic>.from(
            localSettings,
          );
          patched['bilibiliSessdata'] = ls['bilibiliSessdata'];
          patched['bilibiliUserId'] = ls['bilibiliUserId'];
          await settingsNotifier.applyFromCloud(patched);
        }
      } else {
        await settingsNotifier.applyFromCloud(Map<String, dynamic>.from(ls));
      }
    }
    // On explicit local push, keep device prefs/drafts; only pull when !pushLocal.
    if (!pushLocal) {
      final Object? wr = cloud.state!['wordReviewPrefs'];
      if (wr is Map && wr.isNotEmpty) {
        await (ref.read(wordReviewSettingsProvider.notifier)
                as WordReviewSettingsNotifier)
            .replaceFromCloud(
              WordReviewSettings.fromJson(Map<String, dynamic>.from(wr)),
            );
      }
    }
  }
  _requireAccount(ref, account, token);
  final local = localRecords();
  final records = <String, dynamic>{};
  final cloudProfile = cloud.state?['examProfile'];
  records['examProfile'] =
      cloudProfile is Map &&
          (base.isEmpty ||
              jsonEncode(local['examProfile']) ==
                  jsonEncode(base['examProfile']))
      ? cloudProfile
      : local['examProfile'];
  for (final field in ['examErrorBook', 'writingDrafts']) {
    final drafts = field == 'writingDrafts';
    records[field] = mergePersonalRecords(
      local: (local[field] as List).cast<RecordJson>(),
      remote: cloud.state?[field],
      base: base[field],
      limit: drafts ? 80 : 500,
      timestamp: drafts ? 'updatedAtMs' : 'createdAtMs',
    );
  }

  final Map<String, dynamic> payload = <String, dynamic>{
    'version': 1,
    // After the pushLocal guard above, notifier still holds the device persona.
    'learningSettings': settingsNotifier.toSyncJson(),
    'wordReviewPrefs':
        (ref.read(wordReviewSettingsProvider) as WordReviewSettings).toJson(),
    ...records,
  };
  final changed = records.keys.any(
    (field) => jsonEncode(cloud.state?[field]) != jsonEncode(records[field]),
  );
  var revision = cloud.revision;
  if (pushLocal || cloud.state == null || cloudMissingBiliCookie || changed) {
    // A conflicting save is retried from a fresh snapshot on the next sync.
    // Do not upload an incomplete settings document at a newer revision.
    final saved = await api.documentBackup(
      Endpoints.appSettingsBackup,
      token: token,
      revision: cloud.revision,
      state: payload,
    );
    if (records.keys.any((field) => saved.state?[field] == null)) {
      throw StateError('服务器尚未支持个人记录备份');
    }
    revision = saved.revision;
  }
  _requireAccount(ref, account, token);
  if (jsonEncode(local) != jsonEncode(localRecords()))
    throw StateError('同步期间有新编辑');
  if (jsonEncode(local['examProfile']) != jsonEncode(records['examProfile'])) {
    await (ref.read(examProfileProvider.notifier) as ExamProfileNotifier)
        .replaceFromCloud(
          ExamProfile.fromJson(records['examProfile'] as RecordJson),
        );
  }
  _requireAccount(ref, account, token);
  if (jsonEncode(local['examErrorBook']) !=
      jsonEncode(records['examErrorBook'])) {
    await (ref.read(examErrorBookProvider.notifier) as ExamErrorBookNotifier)
        .replaceFromCloud(
          (records['examErrorBook'] as List<RecordJson>)
              .map(ExamErrorItem.fromJson)
              .toList(),
        );
  }
  _requireAccount(ref, account, token);
  if (jsonEncode(local['writingDrafts']) !=
      jsonEncode(records['writingDrafts'])) {
    await (ref.read(writingDraftsProvider.notifier) as WritingDraftStore)
        .replaceFromCloud(
          (records['writingDrafts'] as List<RecordJson>)
              .map(WritingDraft.fromJson)
              .toList(),
        );
  }
  await box.put(key, jsonEncode(records));
  await DocumentRevisionStore.write('appSettings', account, revision);
}

Future<void> syncLearningModules(
  dynamic ref,
  AcquireApiClient api,
  String account,
  String token,
) async {
  if (account.isEmpty || !Hive.isBoxOpen('prefs')) return;
  final box = Hive.box<String>('prefs');
  void checkAccount() {
    if (ref.read(studyAccountProvider) != account ||
        ref.read(authSessionProvider).accessToken != token) {
      throw StateError('账号已切换');
    }
  }

  await Future.wait(
    kLearningModuleKinds.map((kind) async {
      final key = studyStorageKey('module-v1:$kind', account);
      final path = 'api/learning-modules/$kind/progress';
      for (int attempt = 0; attempt < 3; attempt++) {
        checkAccount();
        final cloud = await api.documentBackup(path, token: token);
        checkAccount();
        final raw = box.get(key);
        final local = raw == null
            ? <String, dynamic>{}
            : (int.tryParse(raw) != null
                  ? <String, dynamic>{
                      'lesson': int.parse(raw),
                      'line': 0,
                      'dirty': true,
                    }
                  : jsonDecode(raw) as Map<String, dynamic>);
        var result = cloud.state;
        if (local['dirty'] == true || (result == null && local.isNotEmpty)) {
          final completed = <int>{
            ...?(result?['completed'] as List?)?.whereType<int>(),
            ...?(local['completed'] as List?)?.whereType<int>(),
          };
          try {
            result = (await api.documentBackup(
              path,
              token: token,
              revision: cloud.revision,
              state: <String, dynamic>{
                'version': 1,
                'lesson': local['lesson'],
                'line': local['line'] ?? 0,
                'completed': completed.toList(),
              },
            )).state;
          } on DioException catch (error) {
            if (error.response?.statusCode == 409) continue;
            rethrow;
          }
        }
        checkAccount();
        if (box.get(key) != raw) continue;
        if (result != null) {
          await box.put(key, jsonEncode({...result, 'dirty': false}));
        }
        return;
      }
      throw StateError('模块进度持续变化');
    }),
  );
}
