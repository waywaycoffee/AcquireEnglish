import 'dart:async';

import 'package:common_learn_english/constants/endpoints.dart';
import 'package:common_learn_english/features/authentication/presentation/auth_session.dart';
import 'package:common_learn_english/features/avatar/presentation/avatar_provider.dart';
import 'package:common_learn_english/features/sync/data/acquire_api_client.dart';
import 'package:common_learn_english/features/sync/presentation/account_asset_sync.dart';
import 'package:common_learn_english/features/sync/presentation/cloud_catalog_sync.dart';
import 'package:common_learn_english/features/sync/presentation/user_assets_provider.dart';
import 'package:dio/dio.dart';
import 'package:dio_cache_interceptor/dio_cache_interceptor.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Auth extends AuthSession {
  @override
  AuthSessionState build() => const AuthSessionState();
  void login(String name) =>
      state = AuthSessionState(email: name, accessToken: name);
}

void main() {
  test(
    'signing in again with a reused token starts a new sync session',
    () async {
      final app = ProviderContainer(
        overrides: [authSessionProvider.overrideWith(_Auth.new)],
      );
      addTearDown(app.dispose);
      final auth = app.read(authSessionProvider.notifier);
      await auth.signIn(accessToken: 'same', email: 'a', memberNo: 'A');
      final first = app.read(authSessionProvider).loginGeneration;
      await auth.updateProfile(displayName: 'new name');
      expect(app.read(authSessionProvider).loginGeneration, first);
      await auth.signIn(accessToken: 'same', email: 'a');
      expect(app.read(authSessionProvider).loginGeneration, first + 1);
      expect(app.read(authSessionProvider).memberNo, 'A');
      await auth.signIn(accessToken: 'b', email: 'b');
      expect(app.read(authSessionProvider).memberNo, isEmpty);
    },
  );
  testWidgets('login without home, resume, retry, switch account and logout', (
    tester,
  ) async {
    final dio = Dio();
    var balance = 11;
    var requests = 0;
    var avatarRequests = 0;
    var catalog = 0;
    var offline = false;
    Completer<void>? wait;
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (req, handler) async {
          expectSync(
            req.extra.values.whereType<CacheOptions>().single.policy,
            CachePolicy.noCache,
          );
          final wallet = req.path == Endpoints.assets;
          if (wallet) {
            requests++;
          } else {
            avatarRequests++;
          }
          final captured = balance;
          if (wait != null) await wait!.future;
          if (offline) {
            handler.reject(DioException(requestOptions: req));
            return;
          }
          handler.resolve(
            Response<Map<String, dynamic>>(
              requestOptions: req,
              data: wallet
                  ? {
                      'wallet': {'balance_credits': captured},
                    }
                  : {'balance': captured},
            ),
          );
        },
      ),
    );
    final app = ProviderContainer(
      overrides: [
        authSessionProvider.overrideWith(_Auth.new),
        acquireApiClientProvider.overrideWithValue(AcquireApiClient(dio)),
        cloudCatalogSyncProvider.overrideWith((ref) async {
          if (ref.watch(authSessionProvider).isLoggedIn) catalog++;
        }),
      ],
    );
    addTearDown(app.dispose);
    late WidgetRef root;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: app,
        child: Consumer(
          builder: (context, ref, child) {
            root = ref;
            ref.watch(accountAssetSyncProvider);
            return const SizedBox();
          },
        ),
      ),
    );
    final auth = app.read(authSessionProvider.notifier) as _Auth;
    expect(requests + avatarRequests + catalog, 0);
    auth.login('a');
    await tester.pumpAndSettle();
    expect([requests, avatarRequests, catalog], [1, 1, 1]);
    expect(app.read(userAssetsProvider).asData?.value?.balanceCredits, 11);
    balance = 15;
    refreshAccountAssets(root);
    await tester.pumpAndSettle();
    expect([requests, avatarRequests, catalog], [2, 2, 2]);
    expect(app.read(avatarMeProvider).asData?.value.balance, 15);
    offline = true;
    refreshAccountAssets(root);
    await tester.pumpAndSettle();
    offline = false;
    balance = 21;
    await tester.pump(const Duration(seconds: 16));
    await tester.pumpAndSettle();
    expect(app.read(userAssetsProvider).asData?.value?.balanceCredits, 21);
    expect(app.read(avatarMeProvider).asData?.value.balance, 21);
    final slow = Completer<void>();
    wait = slow;
    refreshAccountAssets(root);
    await tester.pumpAndSettle();
    wait = null;
    balance = 45;
    auth.login('b');
    await tester.pumpAndSettle();
    slow.complete();
    await tester.pumpAndSettle();
    expect(app.read(userAssetsProvider).asData?.value?.balanceCredits, 45);
    expect(app.read(avatarMeProvider).asData?.value.balance, 45);
    balance = 53;
    final refreshed = app.read(userAssetsProvider.notifier).refresh();
    await tester.pumpAndSettle();
    await refreshed;
    expect(app.read(userAssetsProvider).asData?.value?.balanceCredits, 53);
    offline = true;
    refreshAccountAssets(root);
    await tester.pumpAndSettle();
    auth.login('');
    await tester.pumpAndSettle();
    final before = requests + avatarRequests;
    await tester.pump(const Duration(minutes: 6));
    expect(requests + avatarRequests, before);
    expect(app.read(userAssetsProvider).asData?.value, isNull);
    expect(app.read(avatarMeProvider).asData?.value.balance, 0);
  });
}
