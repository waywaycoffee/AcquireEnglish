import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:common_learn_english/features/authentication/presentation/account_storage.dart';
import 'package:common_learn_english/features/authentication/presentation/auth_session.dart';
import 'package:common_learn_english/features/sync/data/acquire_api_client.dart';
import 'package:common_learn_english/features/sync/data/device_sync_bootstrap.dart';
import 'package:common_learn_english/features/sync/data/forest_sync.dart';
import 'package:common_learn_english/features/word_guard/presentation/word_guard_collectibles_provider.dart';
import 'package:common_learn_english/features/sync/data/personal_records.dart';
import 'package:common_learn_english/features/sync/data/progress_sync_service.dart';
import 'package:common_learn_english/features/writing/data/writing_draft_store.dart';
import 'package:common_learn_english/features/writing/domain/writing_models.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

class _Auth extends AuthSession {
  @override
  AuthSessionState build() =>
      const AuthSessionState(email: 'a', accessToken: 'a');
  void switchAccount() =>
      state = const AuthSessionState(email: 'b', accessToken: 'b');
}

class _Api extends AcquireApiClient {
  _Api() : super(Dio());
  final data = <String, Map<String, dynamic>>{};
  final writes = <Map<String, dynamic>>[];
  bool loseReply = false;
  bool legacy = false;
  Completer<void>? wait;
  @override
  Future<({int revision, Map<String, dynamic>? state})> documentBackup(
    String path, {
    String? token,
    int? revision,
    Map<String, dynamic>? state,
  }) async {
    final key = '$token/$path';
    if (wait != null) await wait!.future;
    if (state != null) {
      if (legacy && state['local']['endlessDay'] != null) {
        final options = RequestOptions(path: path);
        throw DioException(
          requestOptions: options,
          response: Response<dynamic>(requestOptions: options, statusCode: 422),
        );
      }
      writes.add(state);
      data[key] = (state['local'] ?? state) as Map<String, dynamic>;
      if (loseReply) {
        loseReply = false;
        throw const SocketException('lost reply');
      }
    }
    return (revision: data.containsKey(key) ? 1 : 0, state: data[key]);
  }
}

void main() {
  late Box<String> prefs;
  late _Api api;
  ProviderContainer create() {
    final app = ProviderContainer(
      overrides: [
        authSessionProvider.overrideWith(_Auth.new),
        acquireApiClientProvider.overrideWithValue(api),
      ],
    );
    return app;
  }

  setUp(() async {
    final dir = await Directory.systemTemp.createTemp('forest-sync');
    Hive.init(dir.path);
    prefs = await Hive.openBox<String>('prefs');
    api = _Api();
    addTearDown(() async {
      await Hive.close();
      await dir.delete(recursive: true);
    });
  });
  test(
    'legacy server syncs inventory while daily score stays on device',
    () async {
      final app = create();
      addTearDown(app.dispose);
      api.legacy = true;
      final sync = app.read(forestSyncProvider);
      final bag = app.read(wordGuardCollectiblesProvider.notifier);
      await bag.recordEndless(6);
      expect(await sync.run(), isTrue);
      expect(api.writes.single['local']['endlessDay'], isNull);
      expect(api.writes.single['local']['candy'], 12);
      expect(app.read(wordGuardCollectiblesProvider).endlessBest, 6);
      api.legacy = false;
      await bag.recordEndless(7);
      expect(await sync.run(), isTrue);
      expect(api.writes.last['local']['endlessBest'], 7);
    },
  );
  test(
    'lost acknowledgement and a subsequent edit survive app restart',
    () async {
      final first = create();
      final sync = first.read(forestSyncProvider);
      await first
          .read(wordGuardCollectiblesProvider.notifier)
          .grantRewards(candy: 4);
      api.loseReply = true;
      expect(await sync.run(), isFalse);
      first.dispose();
      final second = create();
      addTearDown(second.dispose);
      await second
          .read(wordGuardCollectiblesProvider.notifier)
          .grantRewards(candy: 3);
      expect(await second.read(forestSyncProvider).run(), isTrue);
      expect(api.writes.map((op) => op['sequence']), [1, 1, 2]);
      expect(api.writes[0], api.writes[1]);
      expect(api.writes.last['base']['candy'], 4);
      expect(second.read(wordGuardCollectiblesProvider).candy, 7);
      expect(await second.read(forestSyncProvider).run(), isTrue);
      expect(api.writes, hasLength(3));
    },
  );
  test(
    'new phone pulls cloud state and ignores late responses after logout',
    () async {
      final app = create();
      addTearDown(app.dispose);
      api.data['a/${ForestSync.path}'] = {
        'candy': 15,
        'unlockedPets': ['hamster', 'gecko'],
        'equippedPetId': 'gecko',
      };
      final sync = app.read(forestSyncProvider);
      expect(await sync.run(), isTrue);
      expect(app.read(wordGuardCollectiblesProvider).equippedPetId, 'gecko');
      expect(api.writes, isEmpty);
      api.wait = Completer<void>();
      final pending = sync.run();
      (app.read(authSessionProvider.notifier) as _Auth).switchAccount();
      api.wait!.complete();
      expect(await pending, isFalse);
      expect(app.read(wordGuardCollectiblesProvider).candy, 0);
      expect(await app.read(forestSyncProvider).run(), isTrue);
      expect(api.writes, isEmpty);
    },
  );
  test(
    'module bootstrap restores clean progress and unions offline completions',
    () async {
      final app = create();
      addTearDown(app.dispose);
      final key = studyStorageKey('module-v1:ipa', 'a');
      await prefs.put(
        key,
        jsonEncode({
          'lesson': 4,
          'line': 2,
          'completed': [3],
          'dirty': true,
        }),
      );
      for (final kind in kLearningModuleKinds) {
        api.data['a/api/learning-modules/$kind/progress'] = {
          'lesson': 2,
          'line': 1,
          'completed': [1],
        };
      }
      await syncLearningModules(app, api, 'a', 'a');
      expect(jsonDecode(prefs.get(key)!)['completed'], [1, 3]);
      expect(jsonDecode(prefs.get(key)!)['dirty'], false);
      expect(
        jsonDecode(
          prefs.get(studyStorageKey('module-v1:phonics', 'a'))!,
        )['lesson'],
        2,
      );
      expect(api.writes, hasLength(1));
    },
  );

  test(
    'drafts belong to one account and cloud restore does not queue an edit',
    () async {
      final app = create();
      addTearDown(app.dispose);
      await app.read(writingDraftsProvider.notifier).replaceFromCloud([
        const WritingDraft(
          id: '1',
          title: 'title',
          body: 'private',
          updatedAtMs: 10,
        ),
      ]);
      expect(app.read(writingDraftsProvider).single.body, 'private');
      (app.read(authSessionProvider.notifier) as _Auth).switchAccount();
      expect(app.read(writingDraftsProvider), isEmpty);
    },
  );

  test('draft merge keeps edits and respects local and remote deletions', () {
    final one = {'id': '1', 'updatedAtMs': 1};
    final two = {'id': '2', 'updatedAtMs': 2};
    final three = {'id': '3', 'updatedAtMs': 3};
    final result = mergePersonalRecords(
      local: [
        one,
        {'id': '3', 'updatedAtMs': 4},
      ],
      remote: [
        two,
        {'id': '3', 'updatedAtMs': 5},
      ],
      base: [one, two, three],
      limit: 80,
      timestamp: 'updatedAtMs',
    );
    expect(result, [
      {'id': '3', 'updatedAtMs': 5},
    ]);
  });

  test(
    'offline video progress is replayed only by the matching account',
    () async {
      final dio = Dio();
      final sent = <String>[];
      var offline = true;
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (req, handler) {
            if (req.method == 'GET') {
              handler.resolve(Response(requestOptions: req, data: []));
              return;
            }
            final body = req.data as Map<String, dynamic>;
            expect(req.headers['Authorization'], 'Bearer a');
            expect(req.extra['skip_auth_stamp'], true);
            sent.add(body['client_updated_at'] as String);
            if (offline) {
              handler.reject(DioException(requestOptions: req));
            } else {
              handler.resolve(
                Response(
                  requestOptions: req,
                  data: {...body, 'updated_at': sent.last},
                ),
              );
            }
          },
        ),
      );
      final client = AcquireApiClient(dio);
      final a = ProgressSyncService(client, account: 'a', token: 'a');
      final b = ProgressSyncService(client, account: 'b', token: 'b');
      await a.pushThrottled(courseId: 'c', lessonId: 'lesson', positionSec: 12);
      offline = false;
      await b.syncPending();
      expect(sent, hasLength(1));
      await a.syncPending();
      await a.syncPending();
      expect(sent, hasLength(2));
      expect(sent.first, sent.last);
      expect(await b.localUpdatedAt('lesson'), isNull);
    },
  );
}
