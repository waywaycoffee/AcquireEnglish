import 'package:common_learn_english/features/community/data/community_models.dart';
import 'package:common_learn_english/features/community/presentation/community_hot_tab.dart';
import 'package:common_learn_english/features/community/presentation/community_provider.dart';
import 'package:common_learn_english/features/sync/data/acquire_api_client.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class _Hot extends CommunityHotNotifier {
  @override
  Future<CommunityHotBundle> build() async =>
      const CommunityHotBundle(shares: [], creators: []);
}

class _Feed extends CommunityFeedNotifier {
  @override
  Future<List<CommunityPostDto>> build() async => [];
}

class _Api extends AcquireApiClient {
  _Api() : super(Dio());
  @override
  Future<List<Map<String, dynamic>>> listCommunityPacks({
    String? cefr,
    String? topic,
    bool mine = false,
    bool recommend = false,
    String? learnerCefr,
  }) async => [];
}

void main() {
  testWidgets(
    'guest taps empty B站 pack, reaches login and returns without posting',
    (WidgetTester tester) async {
      final GoRouter router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, __) => const Scaffold(body: CommunityHotTab()),
          ),
          GoRoute(
            path: '/login',
            builder: (_, __) => const Scaffold(body: Text('验证登录入口')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            communityHotProvider.overrideWith(_Hot.new),
            communityFeedProvider.overrideWith(_Feed.new),
            acquireApiClientProvider.overrideWithValue(_Api()),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('还没有 B站学习资源'));
      await tester.pumpAndSettle();
      expect(find.text('验证登录入口'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      expect(find.text('还没有 B站学习资源'), findsOneWidget);
    },
  );
}
