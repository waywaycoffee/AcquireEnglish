import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../authentication/presentation/auth_session.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/hub_ui.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';
import 'community_hot_tab.dart';
import 'community_me_tab.dart';
import 'community_popular_tab.dart';
import 'community_provider.dart';
import 'community_social_screen.dart';
import 'adventure_ui.dart';
import 'exam_assets_tab.dart';
import 'feature_feedback_tab.dart';
import 'study_desk_screen.dart';

class CommunityScreen extends ConsumerStatefulWidget {
  const CommunityScreen({super.key});

  @override
  ConsumerState<CommunityScreen> createState() => _CommunityScreenState();
}

class _CommunityScreenState extends ConsumerState<CommunityScreen> {
  int _tab = 0;

  Future<void> _refreshAll() async {
    await Future.wait(<Future<void>>[
      ref.read(communityFeedProvider.notifier).refresh(),
      ref.read(communityLeaderboardProvider.notifier).refresh(),
      ref.read(communityPeopleProvider.notifier).refresh(),
      ref.read(communityHotProvider.notifier).refresh(),
      ref.read(communityPopularProvider.notifier).refresh(),
    ]);
  }

  static const String _studyDeskPath = '/study-desk';

  bool _goRouterHasPath(GoRouter router, String path) {
    bool walk(RouteBase base, String parent) {
      if (base is GoRoute) {
        final String full = parent.isEmpty
            ? base.path
            : '$parent/${base.path}'.replaceAll(RegExp(r'//+'), '/');
        if (full == path || '/$full'.replaceAll('//', '/') == path) {
          return true;
        }
        for (final RouteBase child in base.routes) {
          if (walk(child, full)) return true;
        }
      }
      return false;
    }

    for (final RouteBase base in router.configuration.routes) {
      if (walk(base, '')) return true;
    }
    return false;
  }

  void _openStudyDesk() {
    final GoRouter? router = GoRouter.maybeOf(context);
    if (router != null && _goRouterHasPath(router, _studyDeskPath)) {
      context.push(_studyDeskPath);
      return;
    }
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => const StudyDeskScreen(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool loggedIn = ref.watch(authSessionProvider).isLoggedIn;
    ref.listen(
      authSessionProvider.select(
        (AuthSessionState session) => session.isLoggedIn,
      ),
      (bool? previous, bool next) {
        if (next && previous != next) unawaited(_refreshAll());
      },
    );

    final List<Widget> pages = <Widget>[
      const ExamAssetsTab(),
      const CommunityHotTab(),
      const CommunityPopularTab(),
      const FeatureFeedbackTab(),
      const CommunityMeTab(),
    ];

    return PadScaffold(
      currentDestination: AppNavDestination.discover,
      showContinueLearning: false,
      topBar: PadTopBar(
        title: '学习社区',
        description: '冒险地图 · 咖啡馆语伴 · 真题与素材共建，不靠灌水榜',
        leading: padSidebarRevealLeading(ref),
        actions: <Widget>[
          IconButton(
            tooltip: '同桌学习桌',
            icon: const Icon(Icons.table_restaurant_outlined),
            onPressed: loggedIn ? _openStudyDesk : null,
          ),
          IconButton(
            tooltip: '消息、收藏与管理',
            icon: const Icon(Icons.notifications_outlined),
            onPressed: loggedIn
                ? () => Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        builder: (_) => const CommunitySocialScreen(),
                      ),
                    )
                : null,
          ),
          IconButton(
            tooltip: '刷新',
            onPressed: () => unawaited(_refreshAll()),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          if (_tab == 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: AdventureHeroBanner(
                chapterTitle: '一起学 · 冒险地图',
                stageLabel: '考试营地',
                progressLabel: loggedIn ? '同桌桌位已开放' : '登录解锁同桌',
                chapterIndex: 1,
                ctaLabel: loggedIn ? '进入同桌学习桌' : '登录后开桌',
                onContinue: loggedIn
                    ? _openStudyDesk
                    : () {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('请先登录，再进入同桌学习桌'),
                          ),
                        );
                      },
                nodeCount: 5,
                clearedCount: loggedIn ? 2 : 0,
                nodeLabels: const <String>['真题', '听力', '阅读', '同桌', '装扮'],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 10, 8, 0),
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: <Color>[
                    AdventurePalette.nightInk,
                    AdventurePalette.cafeWarm,
                  ],
                ),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: AdventurePalette.pathAmber.withValues(alpha: 0.22),
                ),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: AdventurePalette.nightInk.withValues(alpha: 0.35),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                children: <Widget>[
                  for (final (int i, String label) in <(int, String)>[
                    (0, '考试'),
                    (1, '素材'),
                    (2, '热门'),
                    (3, '反馈'),
                    (4, '我的'),
                  ])
                    Expanded(
                      child: _SegTab(
                        label: label,
                        selected: _tab == i,
                        onTap: () => setState(() => _tab = i),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: (!loggedIn && (_tab == 0 || _tab == 4))
                ? ListView(
                    padding: const EdgeInsets.all(24),
                    children: <Widget>[
                      HubSurface(
                        child: Text(
                          _tab == 0
                              ? '登录后可浏览与上传考试真题资料（音频、脚本、词表）。'
                              : '登录后可管理形象、信用分、收藏与同桌学习。'
                              '公开素材与热门榜无需登录即可浏览。',
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.5,
                            fontWeight: FontWeight.w700,
                            color: AppDesignTokens.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  )
                : IndexedStack(index: _tab, children: pages),
          ),
        ],
      ),
    );
  }
}

class _SegTab extends StatelessWidget {
  const _SegTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected
          ? AdventurePalette.pathAmber
          : Colors.transparent,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 13,
              color: selected
                  ? AppDesignTokens.onAccent
                  : AdventurePalette.cafeGlow.withValues(alpha: 0.88),
            ),
          ),
        ),
      ),
    );
  }
}
