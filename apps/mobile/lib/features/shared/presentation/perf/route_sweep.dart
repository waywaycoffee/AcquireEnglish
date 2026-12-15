import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show FrameTiming, FramePhase;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:path_provider/path_provider.dart';
import '../global_back_bubble.dart';

/// Used only by locally instrumented builds. No button presses or form submissions.
Iterable<String> routeInventory(
  List<RouteBase> routes, [
  String parent = '',
]) sync* {
  for (final route in routes) {
    var path = parent;
    if (route is GoRoute) {
      path = route.path.startsWith('/') ? route.path : '$parent/${route.path}';
      yield path;
    }
    yield* routeInventory(route.routes, path);
  }
}

const excludedRoutes = {
  '/onboarding',
  '/onboarding/auth-guide',
  '/login',
  '/login/phone',
  '/login/wechat',
  '/register',
  '/exam/session',
  '/exam/reading/paper',
  '/exam/reading/mock',
  '/exam/reading/guided',
  '/review/session',
  '/review/sm2',
  '/study-play',
  '/ear-grind/play',
  '/reading/nce-player',
  '/share/moments',
  '/ai-tutor/photo',
  '/ai-tutor/liveclass',
  '/ai-tutor/session',
  '/pdf-export-preview',
  '/subtitle-vocab',
  '/script-book',
  '/grammar/analyze',
};

Map<String, num> frameStats(List<int> costs, List<int> intervals, int budget) {
  costs.sort();
  intervals.sort();
  int percentile(List<int> data) =>
      data.isEmpty ? 0 : data[(data.length * .95).ceil() - 1];
  return {
    'frames': costs.length,
    'p95Us': percentile(costs),
    'interval95Us': percentile(intervals),
    'slow': costs.where((n) => n > budget).length,
    'activeFps': intervals.isEmpty
        ? 0
        : 1000000 * intervals.length / intervals.reduce((a, b) => a + b),
  };
}

Future<void> runRouteSweep(GoRouter router) async {
  if (!const bool.fromEnvironment('ROUTE_SWEEP') || !Platform.isAndroid) return;
  final dir = await getExternalStorageDirectory();
  if (dir == null) return;
  final marker = File('${dir.path}/sweep.request');
  if (!await marker.exists()) return;
  final requested = (await marker.readAsLines()).toSet();
  await marker.delete();
  final output = File('${dir.path}/sweep.jsonl');
  final paths = routeInventory(router.configuration.routes).toSet();
  await output.writeAsString('${jsonEncode({'inventory': paths.toList()})}\n');
  final binding = WidgetsBinding.instance;
  Future<void> wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));
  await wait(5000);
  const samples = {
    '/grammar/topic/:id': '/grammar/topic/grammar-basic-sentence-complement',
    '/grammar/node/:id': '/grammar/node/grammar-basic-sentence-complement',
    '/grammar/level/:levelId': '/grammar/level/L-MD-1',
    '/writing/track/:trackId': '/writing/track/zhongkao',
    '/learn/:kind': '/learn/dialogue',
    '/reading/textbooks/nce/:book': '/reading/textbooks/nce/1',
    '/explore/cafe/:stage': '/explore/cafe/1',
  };
  for (final path in paths) {
    final location = samples[path] ?? path;
    if (excludedRoutes.contains(path) ||
        location.contains(':') ||
        requested.isNotEmpty && !requested.contains(path))
      continue;
    if (binding.lifecycleState != AppLifecycleState.resumed) break;
    final frames = <FrameTiming>[];
    final gaps = <int>[];
    final hz = binding.platformDispatcher.views.first.display.refreshRate;
    final budget = (1000000 / (hz > 0 ? hz : 60)).round();
    final record = <String, Object>{'path': path, 'budgetUs': budget};
    for (int pass = 1; pass <= 3; pass++) {
      if (pass > 1) {
        if (binding.lifecycleState != AppLifecycleState.resumed) break;
        router.go('/settings/about');
        await wait(450);
      }
      final sample = <FrameTiming>[];
      void collect(List<FrameTiming> batch) => sample.addAll(batch);
      binding.addTimingsCallback(collect);
      try {
        final startFrame = Completer<int>();
        binding.scheduleFrameCallback((_) {
          startFrame.complete(
            binding.currentSystemFrameTimeStamp.inMicroseconds,
          );
        });
        router.go(location);
        final startUs = await startFrame.future.timeout(
          const Duration(seconds: 3),
        );
        await wait(650);
        ScrollPosition? position;
        bool error = false;
        void inspect(Element e) {
          final w = e.widget;
          if (w is Offstage && w.offstage) return;
          if (w is ErrorWidget) error = true;
          if (e is StatefulElement && e.state is ScrollableState) {
            final p = (e.state as ScrollableState).position;
            if (p.hasContentDimensions &&
                p.axis == Axis.vertical &&
                p.maxScrollExtent > p.pixels + 40)
              position ??= p;
          }
          e.visitChildren(inspect);
        }

        final page = appRouteStackProbe.currentPage;
        final matched =
            router.routerDelegate.currentConfiguration.uri.path == location;
        page?.subtreeContext?.visitChildElements(inspect);
        record['status'] = !matched
            ? 'redirect'
            : error
            ? 'error'
            : page?.isCurrent != true
            ? 'obscured'
            : 'opened';
        final p = position;
        record['scroll'] ??= false;
        if (p != null && record['status'] == 'opened') {
          final start = p.pixels;
          await p.animateTo(
            (start + 520).clamp(start, p.maxScrollExtent),
            duration: const Duration(milliseconds: 450),
            curve: Curves.easeOut,
          );
          if (p.hasPixels)
            await p.animateTo(
              start,
              duration: const Duration(milliseconds: 450),
              curve: Curves.easeOut,
            );
          record['scroll'] = true;
        }
        // Release engines may deliver frame timings in batches up to a second later.
        await wait(1150);
        sample.removeWhere(
          (f) => f.timestampInMicroseconds(FramePhase.vsyncStart) < startUs,
        );
      } catch (_) {
        record['status'] = 'failed';
      } finally {
        binding.removeTimingsCallback(collect);
      }
      final times = sample
          .map((f) => f.timestampInMicroseconds(FramePhase.vsyncStart))
          .toList();
      for (int i = 1; i < times.length; i++) {
        gaps.add(times[i] - times[i - 1]);
      }
      frames.addAll(sample);
      record['passes'] = pass;
      if (record['status'] != 'opened' ||
          path == '/settings/about' ||
          frames.length >= 30 &&
              path != '/settings/preferences' &&
              path != '/ai-tutor/curriculum')
        break;
    }
    record.addAll(
      frameStats(
        [
          for (final f in frames)
            f.buildDuration > f.rasterDuration
                ? f.buildDuration.inMicroseconds
                : f.rasterDuration.inMicroseconds,
        ],
        gaps.where((n) => n > 0 && n <= 100000).toList(),
        budget,
      ),
    );
    record['longGaps'] = gaps.where((n) => n > 100000).length;
    await output.writeAsString(
      '${jsonEncode(record)}\n',
      mode: FileMode.append,
    );
  }
  router.go('/home');
  await output.writeAsString('{"finished":true}\n', mode: FileMode.append);
}
