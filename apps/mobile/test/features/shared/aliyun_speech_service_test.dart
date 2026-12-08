import 'package:common_learn_english/features/shared/data/aliyun_speech_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('default English vocab voice is Olivia Lin', () {
    expect(
      kDefaultAliyunTtsVoice,
      'qwen-audio-3.0-tts-flash-loongolivialin',
    );
  });

  test('cloudTtsTextLooksChinese detects gloss vs headword', () {
    expect(cloudTtsTextLooksChinese('apple'), isFalse);
    expect(cloudTtsTextLooksChinese("There's gotta be something"), isFalse);
    expect(cloudTtsTextLooksChinese('苹果'), isTrue);
    expect(cloudTtsTextLooksChinese('他一定有什么问题'), isTrue);
    expect(cloudTtsTextLooksChinese('apple 苹果'), isTrue);
  });

  test('resolveCloudTtsVoice prefers EN Olivia when settings empty', () {
    expect(
      resolveCloudTtsVoice(text: 'hello', settingsVoice: ''),
      kDefaultAliyunTtsVoice,
    );
    expect(
      resolveCloudTtsVoice(text: '你好', settingsVoice: ''),
      kDefaultAliyunTtsVoiceZh,
    );
  });

  test('explicit settings voice wins for any text', () {
    expect(
      resolveCloudTtsVoice(text: 'hello', settingsVoice: 'longze_v3.1'),
      'longze_v3.1',
    );
    expect(
      resolveCloudTtsVoice(text: '你好', settingsVoice: 'longze_v3.1'),
      'longze_v3.1',
    );
  });
}
