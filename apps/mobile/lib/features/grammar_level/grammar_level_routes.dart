import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'presentation/grammar_level_screen.dart';
import 'presentation/grammar_review_screen.dart';

/// 挂到现有 router 的 routes 列表里即可：
/// `/grammar` is the learning path; preserve the old deep link.
final List<RouteBase> grammarLevelRoutes = <RouteBase>[

  GoRoute(
    path: '/grammar/path',
    redirect: (BuildContext context, GoRouterState state) => '/grammar',
  ),
  GoRoute(
    path: '/grammar/review',
    builder: (BuildContext context, GoRouterState state) => const GrammarReviewScreen(),
  ),
  GoRoute(
    path: '/grammar/level/:levelId',
    builder: (BuildContext context, GoRouterState state) =>
        GrammarLevelScreen(levelId: state.pathParameters['levelId']!),
  ),
];
