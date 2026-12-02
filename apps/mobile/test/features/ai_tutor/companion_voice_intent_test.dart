import 'package:common_learn_english/features/ai_tutor/domain/companion_voice_intent.dart';
import 'package:common_learn_english/features/digital_human/domain/coach_animation_timeline.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseCompanionVoiceIntent', () {
    test('stopTeach phrases', () {
      expect(parseCompanionVoiceIntent('停止'), CompanionVoiceIntent.stopTeach);
      expect(parseCompanionVoiceIntent('别讲了'), CompanionVoiceIntent.stopTeach);
      expect(parseCompanionVoiceIntent('停一下'), CompanionVoiceIntent.stopTeach);
      expect(parseCompanionVoiceIntent('stop'), CompanionVoiceIntent.stopTeach);
    });

    test('understood phrases end teach', () {
      expect(parseCompanionVoiceIntent('懂了'), CompanionVoiceIntent.understood);
      expect(parseCompanionVoiceIntent('知道了！'), CompanionVoiceIntent.understood);
      expect(parseCompanionVoiceIntent('明白了'), CompanionVoiceIntent.understood);
      expect(parseCompanionVoiceIntent('好的懂了'), CompanionVoiceIntent.understood);
      expect(parseCompanionVoiceIntent('got it'), CompanionVoiceIntent.understood);
      expect(parseCompanionVoiceIntent('懂了').endsTeachSession, isTrue);
      expect(parseCompanionVoiceIntent('停止').endsTeachSession, isTrue);
    });

    test('askExplain / repeat / continueLearn', () {
      expect(parseCompanionVoiceIntent('不会'), CompanionVoiceIntent.askExplain);
      expect(parseCompanionVoiceIntent('什么意思'), CompanionVoiceIntent.askExplain);
      expect(parseCompanionVoiceIntent('再讲一遍'), CompanionVoiceIntent.repeat);
      expect(parseCompanionVoiceIntent('再说一次'), CompanionVoiceIntent.repeat);
      expect(parseCompanionVoiceIntent('继续'), CompanionVoiceIntent.continueLearn);
      expect(parseCompanionVoiceIntent('接着讲'), CompanionVoiceIntent.continueLearn);
    });

    test('longer free questions stay unknown', () {
      expect(
        parseCompanionVoiceIntent('我不懂这句话的语法结构，能结合例句讲吗'),
        CompanionVoiceIntent.unknown,
      );
      expect(parseCompanionVoiceIntent(''), CompanionVoiceIntent.unknown);
    });
  });

  group('expressionMotion / companionCoachMotion', () {
    test('maps intents to CoachMotion', () {
      expect(
        CompanionVoiceIntent.understood.expressionMotion,
        CoachMotion.encouraging,
      );
      expect(
        CompanionVoiceIntent.askExplain.expressionMotion,
        CoachMotion.thinking,
      );
      expect(
        CompanionVoiceIntent.repeat.expressionMotion,
        CoachMotion.speaking,
      );
    });

    test('live flags override last intent', () {
      expect(
        companionCoachMotion(
          recording: true,
          tutorSpeaking: false,
          thinking: false,
          lastIntent: CompanionVoiceIntent.understood,
        ),
        CoachMotion.listening,
      );
      expect(
        companionCoachMotion(
          recording: false,
          tutorSpeaking: false,
          thinking: true,
          lastIntent: CompanionVoiceIntent.understood,
        ),
        CoachMotion.thinking,
      );
      expect(
        companionCoachMotion(
          recording: false,
          tutorSpeaking: true,
          thinking: false,
          lastIntent: CompanionVoiceIntent.understood,
        ),
        CoachMotion.speaking,
      );
      expect(
        companionCoachMotion(
          recording: false,
          tutorSpeaking: false,
          thinking: false,
          lastIntent: CompanionVoiceIntent.understood,
        ),
        CoachMotion.encouraging,
      );
    });
  });
}
