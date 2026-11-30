import 'package:common_learn_english/features/player/domain/pronunciation_assessment.dart';
import 'package:common_learn_english/features/player/presentation/widgets/shadowing_word_legend.dart';
import 'package:common_learn_english/features/shared/presentation/pad/app_design_tokens.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('matchTag maps to four feedback colors', () {
    expect(
      shadowingMatchColor(
        const PronunciationWordResult(
          word: 'ok',
          referenceWord: 'ok',
          matchTag: 0,
          accuracy: 90,
        ),
      ),
      AppDesignTokens.brandGreen,
    );
    expect(
      shadowingMatchColor(
        const PronunciationWordResult(
          word: 'x',
          referenceWord: 'x',
          matchTag: 3,
        ),
      ),
      AppDesignTokens.orange,
    );
    expect(
      shadowingMatchColor(
        const PronunciationWordResult(
          word: '',
          referenceWord: 'miss',
          matchTag: 2,
        ),
      ),
      AppDesignTokens.textSecondary,
    );
    expect(
      shadowingMatchColor(
        const PronunciationWordResult(
          word: 'extra',
          referenceWord: '',
          matchTag: 1,
        ),
      ),
      AppDesignTokens.dangerText,
    );
  });
}
