import 'package:common_learn_english/features/digital_human/domain/coach_animation_timeline.dart';
import 'package:common_learn_english/features/digital_human/domain/guided_lesson.dart';
import 'package:common_learn_english/features/digital_human/presentation/guided_lesson_score_celebration.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('guided lesson stars and DH reaction stay aligned', () {
    expect(guidedLessonScoreStars(90), 3);
    expect(guidedLessonScoreStars(72), 2);
    expect(guidedLessonScoreStars(40), 1);
    expect(
      coachFollowReadReactionForScore(score: 90, passed: true),
      CoachMotion.celebrating,
    );
    expect(
      coachFollowReadReactionForScore(score: 40, passed: false),
      CoachMotion.encouraging,
    );
  });

  test('DhScript parses sample segment shapes', () {
    final DhScript script = DhScript.fromJson(<String, Object?>{
      'script_id': 'demo',
      'title': 'Demo',
      'material_type': 'chunk',
      'material_id': 'it_turns_out',
      'version': 1,
      'segments': <Map<String, Object?>>[
        <String, Object?>{
          'node_id': 'demo1',
          'kind': 'shadow',
          'title': '跟读',
          'narration': '请跟读',
          'demo_text': 'It turns out that he was right.',
          'question': <String, Object?>{
            'prompt': '跟读',
            'reference': 'It turns out that he was right.',
            'score_mode': 'pronunciation',
            'pass_score': 80,
          },
        },
      ],
    });
    expect(script.segments.single.needsResponse, isTrue);
    expect(script.segments.single.question?.passScore, 80);
  });

  test('shortCompanionHook keeps emphasis only', () {
    expect(
      shortCompanionHook('Tree: 从眼前这棵树说起'),
      '从这棵树说起',
    );
    expect(
      shortCompanionHook('从这棵树说起'),
      '从这棵树说起',
    );
    expect(
      shortCompanionHook(
        'Look at this tree in front of you carefully today',
      ),
      'Look at this tree in front of you',
    );
  });

  test('classifyDuplexLocal matches PRD topic lock', () {
    expect(classifyDuplexLocal('今天天气不错'), DuplexAction.pullback);
    expect(classifyDuplexLocal('帮我写一篇作文'), DuplexAction.handoffTutor);
    expect(classifyDuplexLocal('再读一遍'), DuplexAction.repeat);
    expect(classifyDuplexLocal('和 run out 有什么区别'), DuplexAction.answer);
  });

  test('Explicit microphone settings override legacy scene inference', () {
    expect(
      DhSegment.fromJson(<String, dynamic>{
        'kind': 'quiz',
        'mic_state': 'off',
      }).needsResponse,
      isFalse,
    );
    expect(
      DhSegment.fromJson(<String, dynamic>{
        'kind': 'explain',
        'mic_state': 'on',
      }).needsResponse,
      isTrue,
    );
  });
}
