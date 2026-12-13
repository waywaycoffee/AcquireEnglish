import 'package:common_learn_english/features/reading/domain/companion_review.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('deduplicate spoken English while preserving contractions', () {
    expect(companionWords("老师：Don't, don’t! Crow crow. blue-green"), [
      "Don't",
      'Crow',
      'blue-green',
    ]);
  });
  test('failed judgement and correct responses never become errors', () {
    expect(
      companionCorrection({
        'ok': false,
        'meaning_status': 'wrong',
        'outcome': 'hint_retry',
      }),
      isNull,
    );
    expect(
      companionCorrection({
        'ok': true,
        'meaning_status': 'correct',
        'form_status': 'ok',
        'outcome': 'praise',
      }),
      isNull,
    );
  });
  test('distinguish missing ideas from form corrections', () {
    expect(
      companionCorrection({
        'ok': true,
        'meaning_status': 'partial',
        'outcome': 'hint_retry',
      }),
      '要点不全',
    );
    expect(
      companionCorrection({
        'ok': true,
        'meaning_status': 'correct',
        'form_status': 'minor_error',
        'outcome': 'model_readback',
      }),
      '表达待改进',
    );
  });
  test('same prompt in different lessons has different identity', () {
    expect(companionKey(['a', 'bc']), isNot(companionKey(['ab', 'c'])));
  });
}
