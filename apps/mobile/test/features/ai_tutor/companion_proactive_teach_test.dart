import 'package:common_learn_english/features/ai_tutor/domain/companion_mode.dart';
import 'package:common_learn_english/features/ai_tutor/domain/companion_teach_policy.dart';
import 'package:common_learn_english/features/ai_tutor/domain/companion_voice_intent.dart';
import 'package:common_learn_english/features/ai_tutor/presentation/companion_proactive_teach.dart';
import 'package:common_learn_english/features/ai_tutor/presentation/immersive_tutor_launch.dart';
import 'package:common_learn_english/features/player/presentation/player_mock_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('isCompanionStopPhrase', () {
    test('matches 懂了 / 知道了 / 停止 via voice intent', () {
      expect(isCompanionStopPhrase('懂了'), isTrue);
      expect(isCompanionStopPhrase('知道了！'), isTrue);
      expect(isCompanionStopPhrase('停止'), isTrue);
      expect(isCompanionStopPhrase('好的懂了'), isTrue);
      expect(isCompanionStopPhrase('别讲了'), isTrue);
      expect(parseCompanionVoiceIntent('懂了'), CompanionVoiceIntent.understood);
      expect(parseCompanionVoiceIntent('别讲了'), CompanionVoiceIntent.stopTeach);
    });

    test('ignores longer unrelated utterances', () {
      expect(isCompanionStopPhrase('我不懂这句话的语法'), isFalse);
      expect(isCompanionStopPhrase('再讲细一点'), isFalse);
      expect(isCompanionStopPhrase(''), isFalse);
    });
  });

  group('CompanionProactiveTeachGate', () {
    test('force start blocks while session open and short cooldown', () {
      final CompanionProactiveTeachGate gate = CompanionProactiveTeachGate();
      expect(gate.canForceStart(), isTrue);
      gate.markStarted();
      expect(gate.canForceStart(), isFalse);
      gate.markEnded();
      expect(gate.canForceStart(), isFalse); // 8s double-tap cooldown
      gate.debugReset();
      expect(gate.canForceStart(), isTrue);
    });

    test('auto start needs significant pause', () {
      final CompanionProactiveTeachGate gate = CompanionProactiveTeachGate();
      expect(gate.canAutoStart(), isFalse);
      gate.notePaused();
      expect(gate.canAutoStart(), isFalse);
    });
  });

  group('CompanionTeachPolicy', () {
    test('banxue maps to ask_anytime proactive', () {
      expect(CompanionTeachPolicy.banxue.shouldProactiveTeach, isTrue);
      expect(
        CompanionTeachPolicy.banxue.companionSessionMode,
        CompanionMode.askAnytime,
      );
      expect(CompanionTeachPolicy.jingjiang.shouldProactiveTeach, isFalse);
      expect(CompanionTeachPolicy.jingjiang.shouldSilentEnqueue, isTrue);
    });
  });

  group('banxueLaunchFromSubtitle', () {
    test('uses ±3..5 nearby radius', () {
      final List<PlayerSubtitleLine> lines = <PlayerSubtitleLine>[
        for (int i = 0; i < 9; i++)
          PlayerSubtitleLine(
            startTime: '0:0$i',
            english: 'Line $i',
            chinese: '第$i',
            startMs: i * 1000,
            endMs: (i + 1) * 1000,
          ),
      ];
      final ImmersiveTutorLaunchContext launch = banxueLaunchFromSubtitle(
        line: lines[4],
        episodeId: 'ep',
        allLines: lines,
        nearbyRadius: 4,
      );
      expect(launch.contextExcerpt, 'Line 4');
      expect(launch.contextPassage, contains('Line 0'));
      expect(launch.contextPassage, contains('>> Line 4'));
      expect(launch.contextPassage, contains('Line 8'));
    });
  });
}
