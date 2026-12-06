import 'dart:convert';

import 'package:common_learn_english/features/ai_tutor/domain/video_kp_sidecar.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final Map<String, dynamic> sample = jsonDecode('''
{
  "material_id": "dh-s01e01-pilot-intro",
  "teach_point": "quietly polishing the routine of my life",
  "clip_start_ms": 16180,
  "time_basis": "series",
  "atoms": [
    {
      "id": "kp_dh01_polish",
      "start_ms": 16000,
      "end_ms": 41000,
      "lemma": "polish",
      "chunk": "quietly polishing the routine of my life",
      "gloss": "把日常打磨得发亮",
      "why": "polish 接抽象名词",
      "example": "She's polishing her routine.",
      "cefr": "B1"
    }
  ]
}
''') as Map<String, dynamic>;

  group('VideoKpSidecar', () {
    test('clipIdFromEpisodeId strips dh-hl- prefix', () {
      expect(
        VideoKpSidecar.clipIdFromEpisodeId('dh-hl-dh-s01e01-pilot-intro'),
        'dh-s01e01-pilot-intro',
      );
      expect(
        VideoKpSidecar.clipIdFromEpisodeId('plain-ep'),
        'plain-ep',
      );
    });

    test('matches cue by chunk text and formats teach pack', () {
      final VideoKpSidecar sidecar = VideoKpSidecar.fromJson(sample);
      expect(
        sidecar.atomsForCue(
          excerpt:
              'In truth, I spent the day quietly polishing the routine of my life.',
        ),
        isNotEmpty,
      );
      final String? pack = sidecar.formatTeachPack(
        excerpt:
            'In truth, I spent the day quietly polishing the routine of my life.',
      );
      expect(pack, isNotNull);
      expect(pack!, contains('预置知识点'));
      expect(pack, contains('polish'));
      expect(pack, contains('把日常打磨得发亮'));
    });

    test('badges only lines whose English hits KP text', () {
      final VideoKpSidecar sidecar = VideoKpSidecar.fromJson(sample);
      final Set<int> badges = sidecar.badgeStartMsForLines(<
          ({int startMs, int endMs, String english})>[
        (startMs: 500, endMs: 2500, english: 'Hello neighbor.'),
        (
          startMs: 2000,
          endMs: 6000,
          english: 'quietly polishing the routine of my life',
        ),
        (startMs: 3000, endMs: 5000, english: 'Later that day.'),
      ]);
      expect(badges, <int>{2000});
    });
  });
}
