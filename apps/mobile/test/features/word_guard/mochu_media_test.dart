import 'dart:io';

import 'package:common_learn_english/features/word_guard/domain/word_guard_stages.dart';
import 'package:common_learn_english/features/word_guard/presentation/forest_cinema.dart';
import 'package:common_learn_english/features/word_guard/presentation/fx/mochu_media.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'previews show active skins and only include ranged enemies when unlocked',
    () {
      expect(forestPreview(stageOf(15)!), isNot(contains('moth')));
      expect(forestPreview(stageOf(17)!), containsAll(['twins', 'moth']));
      expect(forestPreview(stageOf(22)!), containsAll(['bloom', 'moth']));
      expect(
        forestPreview(stageOf(5)!, endless: true),
        containsAll(specialArt.values),
      );
    },
  );
  testWidgets('special gallery plays sheets without requesting a movie', (
    tester,
  ) async {
    final requested = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: ForestCinema(
            initial: 'moth',
            loadMovie: (id) async {
              requested.add(id);
              throw const SocketException('offline');
            },
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('星莓灯蛾'), findsWidgets);
    expect(find.byType(ForestPortrait), findsWidgets);
    expect(requested, isEmpty);
    expect(tester.takeException(), isNull);
  });
  test('43 action clips use their own namespace and correct character art', () {
    expect(ForestFilm.catalog, hasLength(74));
    for (final ForestFilm base in ForestFilm.all) {
      for (final String act in base.actions.keys) {
        final String id = '${base.id}_$act';
        final ForestFilm film = ForestFilm.byId(id);
        expect(film.baseId, base.id);
        expect(film.art, base.art);
        for (final String ext in <String>['mp4', 'webp']) {
          expect(
            ForestMedia.uri('$id.$ext').queryParameters['rel'],
            'misc/forest/${ext == 'webp' ? 'cut-v3' : 'actions-v2'}/$id.$ext',
          );
        }
      }
    }
  });
  testWidgets('action selection follows the active pet or boss', (
    WidgetTester tester,
  ) async {
    final List<String> requests = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: ForestCinema(
          initial: 'hamster',
          loadMovie: (String id) async {
            requests.add(id);
            throw const SocketException('offline');
          },
        ),
      ),
    );
    for (final String title in <String>['撒娇', '首领', '蓄力', '战败消散']) {
      final Finder chip = find.text(title);
      await tester.ensureVisible(chip);
      await tester.pump();
      await tester.tap(chip);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));
    }
    expect(requests, <String>[
      'hamster_love',
      'boss1',
      'boss1_charge',
      'boss1_death',
    ]);
    expect(tester.takeException(), isNull);
  });

  test('all forest film IDs match published media and stage pools', () {
    expect(
      ForestFilm.all.map((ForestFilm f) => f.id),
      unorderedEquals(
        'boss1 boss2 boss3 boss4 boss5 boss6 catNight catSnow chainBolt ember flyer frostNova gecko guardShield hamster heal healPulse meteor rapidFire shield slime split summon thornRing wordBurst comet strike aurora moth bloom twins'
            .split(' '),
      ),
    );
    expect(
      ForestFilmGroup.values.map(
        (ForestFilmGroup g) =>
            ForestFilm.all.where((ForestFilm f) => f.group == g).length,
      ),
      <int>[5, 9, 6, 8, 3],
    );
    for (final film in ForestFilm.effects) {
      expect(ForestFilm.byId(film.id), same(film));
      for (final ext in ['mp4', 'webp']) {
        final file = '${film.id}.$ext';
        expect(
          ForestMedia.uri(file).queryParameters['rel'],
          'misc/forest/cut-v3/$file',
        );
      }
    }
    for (final WordGuardStage stage in kWordGuardStages) {
      expect(forestEnemies.keys, containsAll(stage.enemyPool));
    }
  });
  test(
    'requests coalesce, movies and sheets cache separately, offline reuse',
    () async {
      final Directory dir = await Directory.systemTemp.createTemp();
      addTearDown(() => dir.delete(recursive: true));
      int calls = 0;
      final ForestMedia media = ForestMedia(
        directory: dir,
        fetch: (Uri uri) async {
          calls++;
          expect(uri.path, endsWith('/api/content/media/oss-redirect'));
          final String rel = uri.queryParameters['rel']!;
          expect(rel, startsWith('misc/forest/mochu-v1/hamster.'));
          return (rel.endsWith('.webp') ? 'RIFF0000WEBP' : '0000ftypisom')
              .codeUnits;
        },
      );
      await Future.wait(<Future<File>>[
        media.load('hamster'),
        media.load('hamster'),
        media.load('hamster', movie: true),
      ]);
      expect(calls, 2);
      final ForestMedia offline = ForestMedia(
        directory: dir,
        fetch: (_) async => throw const SocketException('offline'),
      );
      expect(
        await (await offline.load('hamster')).readAsString(),
        'RIFF0000WEBP',
      );
      expect(
        await (await offline.load('hamster', movie: true)).readAsString(),
        '0000ftypisom',
      );
      expect(await offline.sheet('shield'), isNull);
    },
  );
  test(
    'animation cache skips movies, resumes and retries only missing sheets',
    () async {
      final dir = await Directory.systemTemp.createTemp();
      addTearDown(() => dir.delete(recursive: true));
      final bytes = await File(
        'assets/word_guard/icon_thunder_orb.webp',
      ).readAsBytes();
      final requests = <String>[];
      final media = ForestMedia(
        directory: dir,
        fetch: (Uri url) async {
          final file = url.queryParameters['rel']!;
          requests.add(file);
          if (requests.length == 1) throw const SocketException('offline');
          return bytes;
        },
      );
      expect(await media.cacheSheets().first, 2);
      expect(requests, hasLength(3));
      expect(await media.cacheSheets().last, ForestFilm.catalog.length);
      expect(requests, hasLength(ForestFilm.catalog.length + 1));
      expect(requests.every((file) => file.endsWith('.webp')), isTrue);
      requests.clear();
      expect(await media.cacheSheets().last, ForestFilm.catalog.length);
      expect(requests, isEmpty);
    },
  );

  test('bad responses never poison retries', () async {
    final Directory dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    int calls = 0;
    final ForestMedia media = ForestMedia(
      directory: dir,
      fetch: (_) async => (++calls == 1 ? 'error' : '0000ftypisom').codeUnits,
    );
    await expectLater(media.load('boss1', movie: true), throwsFormatException);
    expect(await (await media.load('boss1', movie: true)).exists(), isTrue);
  });
  testWidgets('compact gallery switches rapidly and offers offline retry', (
    WidgetTester tester,
  ) async {
    final List<String> requested = <String>[];
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: ForestCinema(
          initial: 'boss1',
          loadMovie: (String id) async {
            requested.add(id);
            throw const SocketException('offline');
          },
        ),
      ),
    );
    expect(find.text(ForestFilm.byId('boss1').title), findsWidgets);
    for (final String title in <String>['伙伴', '小怪', '技能', '特效']) {
      await tester.ensureVisible(find.text(title));
      await tester.pump();
      await tester.tap(find.text(title));
      await tester.pump();
    }
    final Finder last = find.text(ForestFilm.all.last.title);
    await tester.ensureVisible(last);
    await tester.pump();
    await tester.tap(last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text(ForestFilm.all.last.title), findsNWidgets(2));
    expect(find.text('加载失败，重试'), findsOneWidget);
    expect(requested, <String>[ForestFilm.all.last.id]);
    await tester.tap(find.text('加载失败，重试'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(requested.length, 2);
    expect(tester.takeException(), isNull);
  });
}
