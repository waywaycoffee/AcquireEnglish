import 'package:common_learn_english/features/shared/presentation/perf/route_sweep.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter/material.dart';

void main() {
  test('inventory includes deep routes and dynamic templates', () {
    GoRoute page(String name, [List<RouteBase> children = const []]) => GoRoute(
      path: name,
      builder: (_, _) => const SizedBox(),
      routes: children,
    );
    expect(
      routeInventory([
        page('/a', [
          page('b', [
            page('c', [page(':id')]),
          ]),
        ]),
      ]).last,
      '/a/b/c/:id',
    );
  });
  test('uses device budget and actual presentation cadence proxy', () {
    final stats = frameStats([1000, 9000, 19000], [10000, 15000], 8333);
    expect(stats['slow'], 2);
    expect(stats['activeFps'], 80);
    expect(stats['p95Us'], 19000);
  });
}
