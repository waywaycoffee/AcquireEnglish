import 'package:common_learn_english/features/ai_tutor/presentation/immersive_tutor_launch.dart';
import 'package:common_learn_english/features/player/presentation/player_mock_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ImmersiveTutorLaunchContext', () {
    test('askRouteQuery encodes companion ask session params', () {
      const ImmersiveTutorLaunchContext launch = ImmersiveTutorLaunchContext(
        contextExcerpt: 'Hello world',
        contextPassage: 'Hello world\n你好世界',
        timedMediaId: 'ep1',
        timeSeconds: 12.5,
        materialId: 'ep1',
        materialType: 'episode',
        chinese: '你好世界',
      );
      final Uri uri = Uri(query: launch.askRouteQuery);
      expect(uri.queryParameters['mode'], 'ask');
      expect(uri.queryParameters['companion'], 'ask_anytime');
      // Contract A: deep-link ask must not auto-burn a teach pack.
      expect(uri.queryParameters.containsKey('auto'), isFalse);
      expect(uri.queryParameters['material'], 'ep1');
      expect(uri.queryParameters['type'], 'episode');
      expect(uri.queryParameters['excerpt'], 'Hello world');
      expect(uri.queryParameters['passage'], 'Hello world\n你好世界');
      expect(uri.queryParameters['media'], 'ep1');
      expect(uri.queryParameters['time'], '12.50');
      expect(uri.queryParameters['zh'], '你好世界');
    });

    test('fromSubtitleLine includes nearby ±N lines in passage', () {
      final List<PlayerSubtitleLine> lines = <PlayerSubtitleLine>[
        const PlayerSubtitleLine(
          startTime: '0:00',
          english: 'One',
          chinese: '一',
          startMs: 0,
          endMs: 1000,
        ),
        const PlayerSubtitleLine(
          startTime: '0:01',
          english: 'Two focus',
          chinese: '二',
          startMs: 1000,
          endMs: 2000,
        ),
        const PlayerSubtitleLine(
          startTime: '0:02',
          english: 'Three',
          chinese: '三',
          startMs: 2000,
          endMs: 3000,
        ),
      ];
      final ImmersiveTutorLaunchContext launch =
          ImmersiveTutorLaunchContext.fromSubtitleLine(
        line: lines[1],
        episodeId: 'ep-nearby',
        allLines: lines,
        nearbyRadius: 1,
      );
      expect(launch.contextExcerpt, 'Two focus');
      expect(launch.materialType, 'episode');
      expect(launch.materialId, 'ep-nearby');
      expect(launch.timedMediaId, 'ep-nearby');
      expect(launch.contextPassage, contains('One'));
      expect(launch.contextPassage, contains('>> Two focus'));
      expect(launch.contextPassage, contains('Three'));
      expect(launch.askRouteQuery, contains('type=episode'));
      expect(launch.askRouteQuery, contains('excerpt=Two+focus'));
    });

    test('fromSubtitleLine maps dh-hl episode id to bare clip materialId', () {
      const PlayerSubtitleLine line = PlayerSubtitleLine(
        startTime: '0:02',
        english: 'quietly polishing the routine of my life',
        chinese: '',
        startMs: 2000,
        endMs: 5000,
      );
      final ImmersiveTutorLaunchContext launch =
          ImmersiveTutorLaunchContext.fromSubtitleLine(
        line: line,
        episodeId: 'dh-hl-dh-s01e01-pilot-intro',
      );
      expect(launch.materialId, 'dh-s01e01-pilot-intro');
      expect(launch.timedMediaId, 'dh-hl-dh-s01e01-pilot-intro');
    });

    test('fromReading prefers focused sentence as excerpt', () {
      final ImmersiveTutorLaunchContext launch =
          ImmersiveTutorLaunchContext.fromReading(
        docId: 'doc-9',
        focusedSentence: 'She closed the book.',
        pageOrDocPassage: 'Chapter one...\nShe closed the book.\nThe end.',
        chinese: '她合上了书。',
      );
      expect(launch.materialType, 'reading');
      expect(launch.materialId, 'doc-9');
      expect(launch.contextExcerpt, 'She closed the book.');
      expect(launch.contextPassage, contains('Chapter one'));
      expect(launch.chinese, '她合上了书。');
    });

    test('fromTapBook uses type=tapbook consistently', () {
      final ImmersiveTutorLaunchContext launch =
          ImmersiveTutorLaunchContext.fromTapBook(
        bookId: 'tap-1',
        excerpt: 'apple',
        passage: 'I see an apple.\n我看见一个苹果。',
        chinese: '苹果',
        pageIndex: 2,
      );
      expect(launch.materialType, 'tapbook');
      expect(launch.materialId, 'tap-1');
      expect(launch.contextExcerpt, 'apple');
      final Uri uri = Uri(query: launch.askRouteQuery);
      expect(uri.queryParameters['type'], 'tapbook');
      expect(uri.queryParameters['material'], 'tap-1');
      expect(uri.queryParameters['excerpt'], 'apple');
      expect(uri.queryParameters['time'], '2.00');
    });
  });

  group('buildNearbySubtitlePassage', () {
    test('marks focus line with >> prefix', () {
      const PlayerSubtitleLine focus = PlayerSubtitleLine(
        startTime: '0:01',
        english: 'Focus',
        chinese: '',
        startMs: 1000,
        endMs: 2000,
      );
      final String passage = buildNearbySubtitlePassage(
        allLines: const <PlayerSubtitleLine>[
          PlayerSubtitleLine(
            startTime: '0:00',
            english: 'Before',
            chinese: '',
            startMs: 0,
            endMs: 1000,
          ),
          focus,
          PlayerSubtitleLine(
            startTime: '0:02',
            english: 'After',
            chinese: '',
            startMs: 2000,
            endMs: 3000,
          ),
        ],
        focus: focus,
        radius: 1,
      );
      expect(passage, 'Before\n>> Focus\nAfter');
    });
  });
}
