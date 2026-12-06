import 'package:common_learn_english/features/grammar_level/data/grammar_level_api.dart';
import 'package:common_learn_english/features/grammar_level/data/grammar_level_models.dart';
import 'package:common_learn_english/features/grammar_level/presentation/grammar_review_screen.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:riverpod/src/framework.dart';

import 'grammar_review_screen_test.dart' as prefix0;

class ReviewApi extends GrammarLevelApi {
  ReviewApi() : super(Dio());
  bool corrected = false;
  int calls = 0;
  @override
  Future<List<Map<String, dynamic>>> fetchReview({int limit = 10}) async {
    calls++;
    return corrected
        ? <Map<String, dynamic>>[]
        : <Map<String, dynamic>>[
            for (int i = 0; i < 2; i++)
              <String, dynamic>{
                'level_id': 'practice-1',
                'point_title': '一般现在时',
                'item': <String, String>{'stem': '复习题 $i'},
              },
          ];
  }
}

void main() {
  testWidgets(
    'due mistakes group by level and refresh after correcting original level',
    (WidgetTester tester) async {
      final prefix0.ReviewApi api = ReviewApi();
      final GoRouter router = GoRouter(
        initialLocation: '/grammar/review',
        routes: <RouteBase>[
          GoRoute(
            path: '/grammar/review',
            builder: (_, __) => const GrammarReviewScreen(),
          ),
          GoRoute(
            path: '/grammar/level/:id',
            builder: (BuildContext context, GoRouterState state) => Scaffold(
              body: TextButton(
                onPressed: () {
                  api.corrected = true;
                  context.pop();
                },
                child: Text('完成 ${state.pathParameters['id']}'),
              ),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            grammarLevelApiProvider.overrideWithValue(api),
            grammarPathProvider.overrideWith(
              (Ref ref) async => const GrammarPath(
                packTitle: 'grammar',
                nextLevelId: null,
                units: <GrammarUnit>[],
              ),
            ),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('一般现在时'), findsOneWidget);
      expect(find.text('2 道待复习错题'), findsOneWidget);
      expect(find.text('重练这一关'), findsOneWidget);
      await tester.tap(find.text('重练这一关'));
      await tester.pumpAndSettle();
      expect(find.text('完成 practice-1'), findsOneWidget);
      await tester.tap(find.text('完成 practice-1'));
      await tester.pumpAndSettle();
      expect(find.text('今天没有到期错题'), findsOneWidget);
      expect(api.calls, 2);
    },
  );

  test(
    'completed paths have no next point and server next-level recommendation wins',
    () {
      GrammarPointNode point(String id, String state) => GrammarPointNode(
        id: id,
        title: id,
        summary: '',
        state: state,
        stars: 0,
        maxStars: 3,
        isExamKey: false,
        levels: <GrammarLevelNode>[
          GrammarLevelNode(
            id: '$id-level',
            kind: 'drill',
            title: id,
            state: state,
            bestStars: 0,
          ),
        ],
      );
      final List<GrammarPointNode> points = <GrammarPointNode>[
        point('first', 'available'),
        point('recommended', 'available'),
      ];
      GrammarPath path(String? next, List<GrammarPointNode> nodes) =>
          GrammarPath(
            packTitle: '',
            nextLevelId: next,
            units: <GrammarUnit>[GrammarUnit(id: 'u', title: '', points: nodes)],
          );
      expect(path('recommended-level', points).nextPoint?.id, 'recommended');
      expect(path(null, <GrammarPointNode>[point('done', 'mastered')]).nextPoint, isNull);
      expect(path(null, <GrammarPointNode>[point('locked', 'locked')]).nextPoint, isNull);
    },
  );
}
