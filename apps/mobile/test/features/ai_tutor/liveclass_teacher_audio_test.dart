import 'package:common_learn_english/features/ai_tutor/domain/liveclass_sample_lesson.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('generated lesson keeps teacher audio from script segments', () {
    final LiveclassLesson? lesson = LiveclassLesson.tryFromGeneratedPayload(
      <String, dynamic>{
        'lesson_id': 'lesson-audio',
        'title': '私教课',
        'source': 'llm',
        'papermorph': <String, dynamic>{
          'scenes': <Map<String, Object?>>[
            <String, Object?>{
              'kind': 'explain',
              'title': '开场',
              'narration': '今天我们练这几个词。',
              'demo_text': 'Hello there.',
            },
          ],
        },
        'script': <String, dynamic>{
          'segments': <Map<String, Object?>>[
            <String, Object?>{
              'kind': 'explain',
              'title': '开场',
              'narration': '今天我们练这几个词。',
              'demo_audio_url': 'https://example.com/scene_1.mp3',
            },
          ],
        },
      },
    );

    expect(lesson, isNotNull);
    expect(lesson!.scenes, isNotEmpty);
    expect(lesson.scenes.first.demoAudioUrl, 'https://example.com/scene_1.mp3');
  });

  test('scene row audio wins over segment backfill', () {
    final LiveclassLesson? lesson = LiveclassLesson.tryFromGeneratedPayload(
      <String, dynamic>{
        'lesson_id': 'lesson-row',
        'title': '私教课',
        'scene_list': <Map<String, Object?>>[
          <String, Object?>{
            'kind': 'explain',
            'title': '开场',
            'narration': '跟我读。',
            'demo_audio_url': 'https://example.com/row.mp3',
          },
        ],
        'script': <String, dynamic>{
          'segments': <Map<String, Object?>>[
            <String, Object?>{'demo_audio_url': 'https://example.com/seg.mp3'},
          ],
        },
      },
    );

    expect(lesson!.scenes.first.demoAudioUrl, 'https://example.com/row.mp3');
  });
}
