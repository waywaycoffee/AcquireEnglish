import 'package:common_learn_english/features/phrases/presentation/family_session.dart';
import 'dart:io';
import 'package:hive_ce/hive.dart';
import 'package:common_learn_english/features/phrases/domain/chunk_course.dart';
import 'package:common_learn_english/features/phrases/presentation/chunk_stage.dart';
import 'package:common_learn_english/features/digital_human/domain/coach_animation_timeline.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:common_learn_english/features/phrases/presentation/chunk_studio.dart';
import 'package:common_learn_english/features/phrases/presentation/phrase_book_provider.dart';
import 'package:common_learn_english/features/settings/presentation/settings_provider.dart';

class _Settings extends LearningSettingsNotifier {
  @override
  LearningSettingsState build() => LearningSettingsState.defaults();
}

class _Book extends PhraseBookNotifier {
  @override
  List<PhraseEntry> build() => [];
}

void main() {
  testWidgets('small dark screen: split cue, rotation and free ball game', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          learningSettingsProvider.overrideWith(_Settings.new),
          phraseBookProvider.overrideWith(_Book.new),
        ],
        child: MaterialApp(
          theme: ThemeData.dark(),
          home: const Scaffold(
            body: ChunkContextLink(
              sentence: 'Ben dropped his hat. He picked it up.',
              focus: 'up',
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.textContaining('学本句语块'));
    await tester.pumpAndSettle();
    expect(find.textContaining('捡起物品'), findsOneWidget);
    await tester.ensureVisible(find.text('换一句'));
    await tester.tap(find.text('换一句'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('2 / 8'), findsOneWidget);
    final game = find.textContaining('捡球挑战');
    await tester.scrollUntilVisible(
      game,
      -140,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(game);
    await tester.pumpAndSettle();
    await tester.tap(find.text('看看提示'));
    await tester.pump();
    expect(find.textContaining('red 是红色'), findsOneWidget);
    await tester.tap(find.text('蓝球'));
    await tester.pump();
    expect(find.textContaining('再试一次'), findsOneWidget);
    await tester.tap(find.text('红球'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('You got it'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('save nonverbal family response independently', (tester) async {
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('chunk-prefs');
      Hive.init(dir.path);
      addTearDown(() async {
        await Hive.close();
        await dir.delete(recursive: true);
      });
      await Hive.openBox<String>('prefs');
    });
    final sense = chunkCourse.singleWhere((c) => c.id == 'walk');
    await tester.pumpWidget(
      MaterialApp(
        home: FamilySession(sense.skill!, 'sample-observation', (_) {}),
      ),
    );
    await tester.scrollUntilVisible(
      find.text('听懂了邀请或指令'),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('听懂了邀请或指令'));
    await tester.scrollUntilVisible(
      find.text('保存本轮观察'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('保存本轮观察'));
      await Hive.box<String>('prefs').flush();
    });
    final raw = Hive.box<String>('prefs').get('sample-observation');
    expect(raw, contains('"understood":true'));
    expect(raw, contains('"repeated":false'));
  });
  testWidgets('open all scenes directly and return', (tester) async {
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('chunk-prefs');
      Hive.init(dir.path);
      addTearDown(() async {
        await Hive.close();
        await dir.delete(recursive: true);
      });
      await Hive.openBox<String>('prefs');
    });
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => openChunkStudio(context),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('语块情景课'), findsOneWidget);
    expect(find.text('全部'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('stage survives rapid navigation and reduced motion', (
    tester,
  ) async {
    Widget show(int i, {bool reduced = false}) => ProviderScope(
      overrides: [learningSettingsProvider.overrideWith(_Settings.new)],
      child: MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: ChunkStage(
              lesson: chunkCourse[i],
              text: chunkCourse[i].example,
              reaction: CoachMotion.idle,
              neighbors: [if (i > 0) chunkCourse[i - 1], chunkCourse[i + 1]],
            ),
          ),
        ),
      ),
    );
    await tester.pumpWidget(show(0));
    final stage = tester.state(find.byType(ChunkStage));
    for (final i in [1, 2, 3, 2, 1, 0]) {
      await tester.pumpWidget(show(i));
      await tester.pump(const Duration(milliseconds: 55));
      expect(tester.state(find.byType(ChunkStage)), same(stage));
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(show(3, reduced: true));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(chunkCourse[3].example), findsOneWidget);
    expect(find.text(chunkCourse[0].example), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('open from a sentence, disambiguate, switch tasks and return', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          learningSettingsProvider.overrideWith(_Settings.new),
          phraseBookProvider.overrideWith(_Book.new),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: ChunkContextLink(
              sentence: 'I picked up Spanish.',
              focus: 'picked',
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.textContaining('学本句语块'));
    await tester.pumpAndSettle();
    expect(find.textContaining('自然学会'), findsOneWidget);
    expect(find.text('捡起物品'), findsNothing);
    await tester.tap(find.text('练一练'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('示范'), findsOneWidget);
    expect(find.text('返回场景'), findsOneWidget);
    for (final item in ['选义', '挖空', '判断', '找不同', '对话']) {
      await tester.tap(find.text(item));
      await tester.pump(const Duration(milliseconds: 350));
      expect(tester.takeException(), isNull);
    }
    await tester.tap(find.text('返回场景'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('练一练'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
