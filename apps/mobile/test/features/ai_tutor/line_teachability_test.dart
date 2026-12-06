import 'package:common_learn_english/features/ai_tutor/domain/companion_explain_cache.dart';
import 'package:common_learn_english/features/ai_tutor/domain/companion_teach_policy.dart';
import 'package:common_learn_english/features/ai_tutor/domain/line_teachability.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('assessLineTeachability', () {
    test('skips empty and filler-only cues', () {
      expect(assessLineTeachability('').isSkip, isTrue);
      expect(assessLineTeachability('Yeah.').isSkip, isTrue);
      expect(assessLineTeachability('Okay!').isSkip, isTrue);
      expect(assessLineTeachability('Oh, um…').isSkip, isTrue);
      expect(assessLineTeachability('Yes.').isSkip, isTrue);
      expect(assessLineTeachability('Hi').isSkip, isTrue);
      expect(assessLineTeachability('Really?').isSkip, isTrue);
    });

    test('skips chinese-only without english', () {
      final LineTeachability t = assessLineTeachability('', chinese: '好的');
      expect(t.isSkip, isTrue);
      expect(t.reason, 'no_english');
    });

    test('keeps teachable lines', () {
      final LineTeachability t = assessLineTeachability(
        'quietly polishing the routine of my life',
      );
      expect(t.decision, LineTeachDecision.full);
      expect(t.shouldAutoExplain, isTrue);
    });

    test('marks short content as light', () {
      final LineTeachability t = assessLineTeachability('Thank you.');
      expect(t.decision, LineTeachDecision.light);
      expect(t.preferLightPrompt, isTrue);
    });
  });

  group('CompanionExplainCache', () {
    setUp(CompanionExplainCache.debugClear);

    test('round-trips same cue and recognizes auto prompts', () {
      CompanionExplainCache.putLookup(
        materialId: 'ep1',
        excerpt: 'quietly polishing the routine of my life',
        timeSeconds: 16.2,
        reply: '这是把日常打磨到发亮。',
        audioUrl: '/a.mp3',
      );
      final CompanionExplainCacheEntry? hit = CompanionExplainCache.lookup(
        materialId: 'ep1',
        excerpt: 'Quietly Polishing the Routine of My Life!',
        timeSeconds: 16.21,
      );
      expect(hit, isNotNull);
      expect(hit!.reply, contains('打磨'));
      expect(hit.hasAudio, isTrue);
      expect(CompanionExplainCache.isAutoExplainPrompt(kBanxueExplainPrompt), isTrue);
      expect(
        CompanionExplainCache.isAutoExplainPrompt(kBanxueLightExplainPrompt),
        isTrue,
      );
      expect(CompanionExplainCache.isAutoExplainPrompt('这句话什么意思？'), isFalse);
    });
  });
}
