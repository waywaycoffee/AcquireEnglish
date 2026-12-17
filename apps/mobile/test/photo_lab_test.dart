import 'dart:convert';
import 'package:fsrs/fsrs.dart' as fsrs;
import 'package:common_learn_english/features/phrases/data/chunk_library.dart';
import 'package:common_learn_english/features/phrases/domain/teaching_skill.dart';
import 'dart:io';
import 'package:common_learn_english/features/ai_tutor/domain/photo_album.dart';
import 'package:common_learn_english/features/ai_tutor/domain/photo_cut.dart';
import 'package:common_learn_english/features/ai_tutor/domain/photo_scene.dart';
import 'package:common_learn_english/features/ai_tutor/domain/photo_lesson.dart';
import 'package:common_learn_english/features/ai_tutor/presentation/ai_tutor_photo_chat_screen.dart';
import 'package:common_learn_english/features/digital_human/domain/scene_word_label.dart';
import 'package:common_learn_english/features/daily_review/domain/daily_review.dart';
import 'package:common_learn_english/features/daily_review/presentation/daily_review_provider.dart';
import 'package:common_learn_english/features/authentication/presentation/account_storage.dart';
import 'package:common_learn_english/features/phrases/domain/chunk_course.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as im;

class _Reviews extends DailyReviewNotifier {
  @override
  DailyReviewState build() => const DailyReviewState();
}

void main() {
  final verified = File('assets/data/photo-approved.json');
  if (verified.existsSync())
    test(
      'all approved senses load, have 8 examples and can be reached via photo labels',
      () {
        final pack =
            jsonDecode(verified.readAsStringSync()) as Map<String, dynamic>;
        final lib = mergePhotoBook(defaultLibrary, parseChunkBook(pack));
        final added = lib.lessons
            .where((c) => c.id.startsWith('ext.factory.'))
            .toList();
        expect(added.length, (pack['words'] as List).length);
        for (final c in added) {
          expect(c.skill!.examples.length, 8);
          final words = c.skill!.examples.expand(
            (e) => RegExp(
              '[a-z]+',
            ).allMatches(e.english.toLowerCase()).map((m) => m.group(0)!),
          );
          expect(
            words.any(
              (w) => photoMatches(lib, [w]).any((match) => match.id == c.id),
            ),
            isTrue,
            reason: c.id,
          );
        }
      },
    );
  test(
    'listen game plays whole labels or ordered recordings and stops between clips',
    () async {
      final calls = <String>[];
      bool active = true;
      Future<void> quiz(String word, {bool stop = false}) => playPhotoLabel(
        word,
        clips: {'ball': 'recording'},
        current: () => active,
        cached: (w) async => w == 'red ball' ? 'whole' : null,
        play: (w, url) async {
          calls.add(url);
          if (stop) active = false;
        },
      );
      await quiz('ball');
      await quiz('red ball');
      await quiz('power strip');
      expect(calls.take(2), ['recording', 'whole']);
      expect(calls[2], endsWith('/us/power.mp3'));
      expect(calls[3], endsWith('/us/strip.mp3'));
      await quiz('plastic bag', stop: true);
      expect(calls.last, endsWith('/us/plastic.mp3'));
      expect(calls.length, 5);
    },
  );

  test(
    'photo index uses all eight examples and preserves a single FSRS identity across restart',
    () {
      const extra = ChunkSense(
        'ext.factory.test',
        'take a walk',
        '走一走',
        '家庭',
        '准备出门',
        'Let’s [take a walk].',
        'Where?',
        skill: walkSkill,
      );
      final batch = ChunkLibrary([extra]);
      final library = mergePhotoBook(
        mergePhotoBook(defaultLibrary, batch),
        batch,
      );
      expect(library.lessons.length, chunkCourse.length + 1);
      final match = photoMatches(library, ['lake']).first;
      expect(match.id, extra.id);
      expect(match.example, contains('lake'));
      final key = 'phrase:${match.cardId}';
      var clock = DateTime.utc(2026, 12, 1);
      var state = const DailyReviewState();
      final seen = <String>{};
      for (var i = 0; i < 8; i++) {
        final c = match.at(i);
        seen.add(c.example);
        final source = ReviewSource(
          key: 'phrase:${c.cardId}',
          kind: ReviewKind.phrase,
          question: c.blank,
          answer: c.answer,
          english: c.example,
          chinese: c.meaning,
          sourceLabel: i.isEven ? '实景英语' : '阅读',
        );
        state = state.synchronize([source], clock);
        expect(state.records.length, 1);
        state = state.grade(
          key,
          i == 3 ? fsrs.Rating.again : fsrs.Rating.good,
          clock,
          expectedReviews: i,
        );
        state = DailyReviewState.fromJson(
          jsonDecode(jsonEncode(state.toJson())) as Map<String, dynamic>,
        );
        final record = state.records[key]!;
        expect(record.reviews, i + 1);
        expect(record.card.due.isAfter(clock), isTrue);
        clock = record.card.due;
      }
      expect(seen.length, 8);
      expect(state.records[key]!.lapses, 1);
    },
  );

  late Directory dir;
  late String path;
  const labels = [SceneWordLabel(word: 'ball'), SceneWordLabel(word: 'dog')];
  setUp(() {
    dir = Directory.systemTemp.createTempSync('sceneLab');
    path = '${dir.path}/original.png';
    final img = im.Image(width: 100, height: 80);
    im.fillRect(
      img,
      x1: 10,
      y1: 10,
      x2: 39,
      y2: 39,
      color: im.ColorRgb8(255, 0, 0),
    );
    im.fillRect(
      img,
      x1: 60,
      y1: 10,
      x2: 79,
      y2: 39,
      color: im.ColorRgb8(255, 0, 0),
    );
    File(path).writeAsBytesSync(im.encodePng(img));
  });
  tearDown(() => dir.deleteSync(recursive: true));
  test(
    'target practice, stable cards, cautious mode, level and no path in prompt',
    () {
      final matches = photoMatches(defaultLibrary, ['red balls', 'dog']);
      expect(matches.map((e) => e.id), [
        'pick.lift',
        'look.for',
        'look.after',
        'front',
      ]);
      expect(
        photoMatches(
          defaultLibrary,
          ['ball', 'dog'],
          due: {matches[2].cardId},
        ).first.id,
        'look.after',
      );
      expect(photoMatches(defaultLibrary, ['ball', 'sharp knives']), isEmpty);
      final plan = PhotoLesson(
        path,
        ['ball'],
        () => [],
        sense: matches.first,
        level: 2,
      );
      expect(plan.target, 'Pick up the ball.');
      expect(plan.context(1), contains('L2'));
      expect(plan.context(1), isNot(contains(path)));
      expect(matches.first.at(7).cardId, matches.first.cardId);
      expect(
        PhotoLesson(
          path,
          ['ball'],
          () => [],
          hazard: true,
          sense: matches.first,
        ).target,
        isNull,
      );
    },
  );
  test(
    'connected foreground does not include another object of the same color',
    () {
      final cut = cutPhoto(path, .2, .2, 40)!;
      expect(cut.contains(.2, .2), isTrue);
      expect(cut.contains(.7, .2), isFalse);
      expect(cut.contains(1, 1), isFalse);
      expect(im.decodePng(cut.piece)!.width, 30);
      expect(im.decodePng(cut.changed)!.getPixel(20, 20).r, lessThan(255));
      expect(cutPhoto(path, .95, .95, 40), isNull);
    },
  );
  test(
    'local albums are account scoped and deleting a copy preserves the original',
    () async {
      final a = PhotoAlbum(dir, 'a'), b = PhotoAlbum(dir, 'b');
      await a.save(path, labels);
      expect(await b.list(), isEmpty);
      final shot = (await a.list()).single;
      expect(shot.labels.last.word, 'dog');
      await expectLater(b.remove(shot), throwsArgumentError);
      await a.remove(shot);
      expect(await a.list(), isEmpty);
      expect(File(path).existsSync(), isTrue);
    },
  );
  testWidgets(
    'sensitive labels suppress actions even when a safe word is first',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            studyAccountProvider.overrideWithValue('a'),
            dailyReviewProvider.overrideWith(_Reviews.new),
          ],
          child: MaterialApp(
            home: PhotoSceneLab(
              path: path,
              labels: const [
                SceneWordLabel(word: 'ball'),
                SceneWordLabel(word: 'knife'),
              ],
              account: 'a',
            ),
          ),
        ),
      );
      expect(find.textContaining('请保持距离'), findsOneWidget);
      for (final name in ['拖动物品', '家庭寻宝', '动作挑战', '和 Mia 练三轮']) {
        expect(find.text(name), findsNothing);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'light theme launches all six game panels and handles correction',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            studyAccountProvider.overrideWithValue('a'),
            dailyReviewProvider.overrideWith(_Reviews.new),
          ],
          child: MaterialApp(
            home: PhotoSceneLab(path: path, labels: labels, account: 'a'),
          ),
        ),
      );
      for (final mode in ['帮 Mia 纠错', '家庭寻宝', '拖动物品', '找不同', '动作挑战', '听音找物']) {
        await tester.tap(find.text(mode));
        await tester.pump();
        expect(find.text(mode), findsOneWidget);
        expect(find.bySemanticsLabel("Mia 伴学老师"), findsOneWidget);
        if (mode == '帮 Mia 纠错') {
          await tester.tap(find.text('我来纠正'));
          await tester.pump();
          expect(find.textContaining('挑战成功'), findsOneWidget);
        }
        if (mode == '家庭寻宝') {
          await tester.scrollUntilVisible(
            find.text('Find an apple.'),
            100,
            scrollable: find.byType(Scrollable).first,
          );
          expect(find.text('Find an apple.'), findsOneWidget);
        }
        if (mode == '拖动物品' || mode == '找不同')
          expect(find.textContaining('截取相近颜色'), findsOneWidget);
        await tester.tap(find.byType(BackButton));
        await tester.pump();
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  test('background cut from original and re-encoded album copy', () async {
    final album = PhotoAlbum(dir, 'child');
    await album.save(path, labels);
    for (final photo in [path, (await album.list()).single.path]) {
      final cut = await segmentPhoto(photo, .2, .2, 74);
      expect(cut?.contains(.2, .2), isTrue);
      expect(cut?.contains(.7, .2), isFalse);
    }
  });
  testWidgets(
    'dark compact photo lab switches objects, plays an action and returns',
    (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            studyAccountProvider.overrideWithValue('a'),
            dailyReviewProvider.overrideWith(_Reviews.new),
          ],
          child: MaterialApp(
            theme: ThemeData.dark(),
            home: PhotoSceneLab(path: path, labels: labels, account: 'a'),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Pick up the ball.'), findsOneWidget);
      await tester.tap(find.text('dog'));
      await tester.pump();
      expect(find.text('Who can look after the dog?'), findsOneWidget);
      await tester.tap(find.text('动作挑战'));
      await tester.pump();
      await tester.tap(find.text('dog'));
      await tester.pump();
      expect(find.textContaining('挑战成功'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pump();
      expect(find.text('实景英语'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
