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
}) async {
  final AuthSessionState session = ref.read(authSessionProvider) as AuthSessionState;
  if (!session.isLoggedIn || session.accessToken.isEmpty) return;
  final String account = ref.read(studyAccountProvider) as String;
  final AcquireApiClient api =
      ref.read(acquireApiClientProvider) as AcquireApiClient;

  Map<String, dynamic> status = <String, dynamic>{};
  try {
    status = await api.syncStatus(token: session.accessToken);
  } catch (_) {}

  await Future.wait(<Future<void>>[
    _safe(() => (ref.read(readAloudReportProvider.notifier) as ReadAloudReport).sync()),
    _safe(() async {
      await (ref.read(progressSyncServiceProvider) as ProgressSyncService)
          .pullIndexed();
    }),
    _safe(() async {
      await (ref.read(vocabSyncServiceProvider) as VocabSyncService)
          .pullAndMerge();
    }),
    _safe(() async {
      await (ref.read(phraseSyncServiceProvider) as PhraseSyncService)
          .pullAndMerge();
    }),
    _safe(() => _syncReadingBackup(ref, api, session.accessToken, account, status, pushLocal)),
    _safe(() => _syncWordbookBackup(ref, api, session.accessToken, account, status, pushLocal)),
    _safe(() => _syncAppSettingsBackup(ref, api, session.accessToken, account, status, pushLocal)),
    _safe(() => _syncLearningModules(ref, api, status, pushLocal)),
    _safe(() async {
      await (ref.read(dailyReviewProvider.notifier) as dynamic)
          .syncCloudBackup();
    }),
  ]);

  if (pushLocal) {
    await _safe(() async {
      await (ref.read(vocabSyncServiceProvider) as VocabSyncService)
          .pushAllFavorites();
    });
    await _safe(() async {
      await (ref.read(phraseSyncServiceProvider) as PhraseSyncService).pushAll();
    });
  }
}

Future<void> _safe(Future<void> Function() action) async {
  try {
    await action();
  } catch (_) {}
}

Map<String, Object?> _asObjectMap(Map<dynamic, dynamic> item) =>
    <String, Object?>{
      for (final MapEntry<dynamic, dynamic> e in item.entries) '${e.key}': e.value,
    };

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
  if (remoteRev == 0 && localRev == 0 && local.docs.isEmpty && local.progress.isEmpty) {
    return;
  }
  if (remoteRev >= 0 && remoteRev == localRev && !pushLocal) {
    // Still pull if we have never applied (empty local shelf).
    if (local.docs.isNotEmpty || local.progress.isNotEmpty) return;
  }

  try {
    cloud = await api.documentBackup(
      Endpoints.readingBackup,
      token: token,
    );
  } catch (_) {
    return;
  }

  final ReadingLibrarySnapshot? incoming = cloud.state == null
      ? null
      : await _mergeReadingBackup(local, cloud.state!);

  if (incoming != null) {
    await _applyReadingBackup(ref, incoming);
    local = incoming;
  } else {
    local = _shelfDropSeedSnapshot(local);
  }

  await DocumentRevisionStore.write('reading', account, cloud.revision);

  if (!pushLocal && incoming != null && cloud.revision == localRev) return;

  try {
    final ({int revision, Map<String, dynamic>? state}) uploaded =
        await api.documentBackup(
      Endpoints.readingBackup,
      token: token,
      revision: cloud.revision,
      state: await _readingUploadState(local),
    );
    await DocumentRevisionStore.write('reading', account, uploaded.revision);
  } on DioException catch (error) {
    if (error.response?.statusCode != 409) return;
    final ({int revision, Map<String, dynamic>? state}) again =
        await api.documentBackup(
      Endpoints.readingBackup,
      token: token,
    );
    if (again.state == null) return;
    final ReadingLibrarySnapshot merged =
        await _mergeReadingBackup(local, again.state!);
    await _applyReadingBackup(ref, merged);
    final ({int revision, Map<String, dynamic>? state}) uploaded =
        await api.documentBackup(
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
      mergeReadingLibraries(
        local,
        ReadingLibrarySnapshot.fromStateJson(state),
      ),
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
) async {
  await (ref.read(readingLibraryProvider.notifier) as ReadingLibraryNotifier)
      .replaceUserLibraryFromCloud(
        userDocs: snap.docs,
        progress: snap.progress,
      );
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
  List<WordEntry> local =
      List<WordEntry>.from(ref.read(wordBookProvider) as List<WordEntry>);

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
  if (remoteRev >= 0 && remoteRev == localRev && !pushLocal && local.isNotEmpty) {
    return;
  }

  late final ({int revision, Map<String, dynamic>? state}) cloud;
  try {
    cloud = await api.documentBackup(Endpoints.wordbookBackup, token: token);
  } catch (_) {
    return;
  }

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
    await (ref.read(wordBookProvider.notifier) as WordBookNotifier)
        .replaceFromCloud(local);

    final Object? remoteStreak = cloud.state!['streak'];
    if (remoteStreak is Map && Hive.isBoxOpen('prefs')) {
      await Hive.box<String>('prefs').put(
        'word_review_streak_v1',
        jsonEncode(remoteStreak),
      );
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
    if (error.response?.statusCode != 409) return;
    final again = await api.documentBackup(Endpoints.wordbookBackup, token: token);
    if (again.state == null) return;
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
  final String localBiliCookie =
      '${localSettings['bilibiliSessdata'] ?? ''}'.trim();

  if (remoteRev >= 0 && remoteRev == localRev && !pushLocal) return;

  late final ({int revision, Map<String, dynamic>? state}) cloud;
  try {
    cloud = await api.documentBackup(Endpoints.appSettingsBackup, token: token);
  } catch (_) {
    return;
  }

  bool cloudMissingBiliCookie = false;
  if (cloud.state != null) {
    final Object? ls = cloud.state!['learningSettings'];
    if (ls is Map && ls.isNotEmpty) {
      final String cloudCookie =
          '${ls['bilibiliSessdata'] ?? ''}'.trim();
      cloudMissingBiliCookie =
          localBiliCookie.isNotEmpty && cloudCookie.isEmpty;
      if (pushLocal) {
        // Local edit triggered this sync (e.g. digital-human picker). Do NOT
        // apply cloud first — that used to wipe digitalHumanId back to mia
        // and then re-upload the stale cloud persona.
        if (localBiliCookie.isEmpty && cloudCookie.isNotEmpty) {
          final Map<String, dynamic> patched =
              Map<String, dynamic>.from(localSettings);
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
      final Object? exam = cloud.state!['examProfile'];
      if (exam is Map && exam.isNotEmpty) {
        await (ref.read(examProfileProvider.notifier) as ExamProfileNotifier)
            .replaceFromCloud(
              ExamProfile.fromJson(Map<String, dynamic>.from(exam)),
            );
      }
      final Object? errors = cloud.state!['examErrorBook'];
      if (errors is List) {
        await (ref.read(examErrorBookProvider.notifier) as ExamErrorBookNotifier)
            .replaceFromCloud(
              errors
                  .whereType<Map>()
                  .map(
                    (Map e) =>
                        ExamErrorItem.fromJson(Map<String, dynamic>.from(e)),
                  )
                  .toList(growable: false),
            );
      }
      final Object? drafts = cloud.state!['writingDrafts'];
      if (drafts is List) {
        await (ref.read(writingDraftsProvider.notifier) as WritingDraftStore)
            .replaceFromCloud(
              drafts
                  .whereType<Map>()
                  .map(
                    (Map e) =>
                        WritingDraft.fromJson(Map<String, dynamic>.from(e)),
                  )
                  .toList(growable: false),
            );
      }
    }
  }

  await DocumentRevisionStore.write('appSettings', account, cloud.revision);

  final Map<String, dynamic> payload = <String, dynamic>{
    'version': 1,
    // After the pushLocal guard above, notifier still holds the device persona.
    'learningSettings': settingsNotifier.toSyncJson(),
    'wordReviewPrefs':
        (ref.read(wordReviewSettingsProvider) as WordReviewSettings).toJson(),
    'examProfile': (ref.read(examProfileProvider) as ExamProfile).toJson(),
    'examErrorBook': (ref.read(examErrorBookProvider) as List<ExamErrorItem>)
        .map((ExamErrorItem e) => e.toJson())
        .toList(growable: false),
    'writingDrafts': (ref.read(writingDraftsProvider) as List<WritingDraft>)
        .map((WritingDraft e) => e.toJson())
        .toList(growable: false),
  };

  // If cloud was empty and local has data, or explicit push, upload.
  // Also push when cloud settings omitted B 站 Cookie but this device has one.
  final bool shouldUpload = pushLocal ||
      cloud.state == null ||
      cloudMissingBiliCookie ||
      ((localSettings.isNotEmpty) && cloud.revision == localRev);
  if (!shouldUpload && cloud.state != null) return;

  try {
    final uploaded = await api.documentBackup(
      Endpoints.appSettingsBackup,
      token: token,
      revision: cloud.revision,
      state: payload,
    );
    await DocumentRevisionStore.write('appSettings', account, uploaded.revision);
  } on DioException catch (error) {
    if (error.response?.statusCode != 409) return;
    final again =
        await api.documentBackup(Endpoints.appSettingsBackup, token: token);
    if (again.state != null && !pushLocal) {
      final Object? ls = again.state!['learningSettings'];
      if (ls is Map && ls.isNotEmpty) {
        await settingsNotifier.applyFromCloud(Map<String, dynamic>.from(ls));
      }
    } else if (again.state != null && pushLocal) {
      // Conflict during local push: keep device persona / prefs, only adopt
      // cloud cookie when this device has none.
      final Object? ls = again.state!['learningSettings'];
      if (ls is Map && ls.isNotEmpty) {
        final String cloudCookie =
            '${ls['bilibiliSessdata'] ?? ''}'.trim();
        final String stillLocalCookie =
            '${settingsNotifier.toSyncJson()['bilibiliSessdata'] ?? ''}'.trim();
        if (stillLocalCookie.isEmpty && cloudCookie.isNotEmpty) {
          final Map<String, dynamic> patched =
              Map<String, dynamic>.from(settingsNotifier.toSyncJson());
          patched['bilibiliSessdata'] = ls['bilibiliSessdata'];
          patched['bilibiliUserId'] = ls['bilibiliUserId'];
          await settingsNotifier.applyFromCloud(patched);
        }
      }
    }
    final uploaded = await api.documentBackup(
      Endpoints.appSettingsBackup,
      token: token,
      revision: again.revision,
      state: <String, dynamic>{
        'version': 1,
        'learningSettings': settingsNotifier.toSyncJson(),
        'wordReviewPrefs':
            (ref.read(wordReviewSettingsProvider) as WordReviewSettings)
                .toJson(),
      },
    );
    await DocumentRevisionStore.write('appSettings', account, uploaded.revision);
  }
}

Future<void> _syncLearningModules(
  dynamic ref,
  AcquireApiClient api,
  Map<String, dynamic> status,
  bool pushLocal,
) async {
  final Object? modulesRaw = status['learningModules'];
  final Map<String, dynamic> modules = modulesRaw is Map
      ? Map<String, dynamic>.from(modulesRaw)
      : <String, dynamic>{};

  for (final String kind in kLearningModuleKinds) {
    await _safe(() async {
      final int remoteRev = (modules[kind] as num?)?.toInt() ?? 0;
      if (!pushLocal && remoteRev == 0) {
        // Still try pull once to hydrate empty module state.
      }
      final Map<String, dynamic> remote = await api.moduleProgress(kind);
      // Module UI owns merge; ensure GET works. Push is handled by module screens.
      if (pushLocal && remote['state'] == null) {
        // Nothing local to push without module notifier access.
      }
      // Touch ensures route is warm; detailed merge stays in module_screen.
      if (remote['revision'] is int) {
        // no-op: presence confirms mount + auth.
      }
    });
  }
}
