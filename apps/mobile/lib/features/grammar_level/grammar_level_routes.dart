import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'presentation/grammar_level_screen.dart';
import 'presentation/grammar_path_screen.dart';

/// 挂到现有 router 的 routes 列表里即可：
/// `...grammarLevelRoutes`，别改 `/grammar` 既有路由。
final List<RouteBase> grammarLevelRoutes = <RouteBase>[
  GoRoute(
    path: '/grammar/path',
    builder: (BuildContext context, GoRouterState state) =>
        const GrammarPathScreen(),
  ),
  GoRoute(
    path: '/grammar/level/:levelId',
    builder: (BuildContext context, GoRouterState state) => GrammarLevelScreen(
      levelId: state.pathParameters['levelId']!,
    ),
  ),
];
