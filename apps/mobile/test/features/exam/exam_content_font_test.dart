import 'package:common_learn_english/features/exam/presentation/exam_content_font.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('clampExamContentFontSize snaps to step and bounds', () {
    expect(clampExamContentFontSize(16), 16);
    expect(clampExamContentFontSize(15), 16);
    expect(clampExamContentFontSize(17), 18);
    expect(clampExamContentFontSize(10), kExamContentFontSizeMin);
    expect(clampExamContentFontSize(40), kExamContentFontSizeMax);
  });

  test('exam content helper sizes keep relative hierarchy', () {
    expect(examPromptFontSize(16), 17);
    expect(examBodyFontSize(16), 16);
    expect(examMetaFontSize(16), 15);
    expect(examMetaFontSize(14), 13);
  });
}
