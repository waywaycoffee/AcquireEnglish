import 'package:common_learn_english/features/shared/data/word_pronunciation_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('pronunciationEndGraceFor scales with word length', () {
    expect(pronunciationEndGraceFor('a').inMilliseconds, 1000);
    expect(pronunciationEndGraceFor('cat').inMilliseconds, greaterThan(1000));
    expect(
      pronunciationEndGraceFor('internationalization').inMilliseconds,
      greaterThan(pronunciationEndGraceFor('cat').inMilliseconds),
    );
    expect(
      pronunciationEndGraceFor('internationalization').inMilliseconds,
      lessThanOrEqualTo(3500),
    );
  });

  test('pronunciationSpeakTimeoutFor covers long guided narrations', () {
    expect(pronunciationSpeakTimeoutFor('hi').inSeconds, greaterThanOrEqualTo(12));
    final String longZh =
        '今天我们学一个很常用的语块：it turns out。它常用来表达「结果发现」「原来是」。听我先示范一遍。';
    expect(
      pronunciationSpeakTimeoutFor(longZh).inSeconds,
      greaterThan(8),
    );
    expect(
      pronunciationSpeakTimeoutFor(longZh * 4).inSeconds,
      lessThanOrEqualTo(90),
    );
  });

  test('uses native Android TTS channel before plugin fallback', () async {
    const MethodChannel channel = MethodChannel('test_native_tts');
    final List<MethodCall> calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
          calls.add(call);
          return true;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    final WordPronunciationTtsClient client = WordPronunciationTtsClient(
      nativeChannel: channel,
    );

    await client.speakText('街道', language: 'zh-CN');

    expect(calls, hasLength(1));
    expect(calls.single.method, 'speak');
    expect(calls.single.arguments, <String, Object>{
      'text': '街道',
      'language': 'zh-CN',
      'engine': '',
      'voice': '',
      'rate': 0.75,
    });
  });

  test('passes selected TTS engine and voice to native channel', () async {
    const MethodChannel channel = MethodChannel('test_native_tts_engine');
    final List<MethodCall> calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
          calls.add(call);
          return true;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    final WordPronunciationTtsClient client = WordPronunciationTtsClient(
      nativeChannel: channel,
    );

    await client.speakText(
      'street',
      engine: 'com.example.tts',
      voice: 'en-us-female',
    );

    expect(calls.single.arguments, containsPair('engine', 'com.example.tts'));
    expect(calls.single.arguments, containsPair('voice', 'en-us-female'));
  });

  test('stops native Android TTS playback', () async {
    const MethodChannel channel = MethodChannel('test_native_tts_stop');
    final List<MethodCall> calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
          calls.add(call);
          return true;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    await WordPronunciationTtsClient(nativeChannel: channel).stop();

    expect(calls.single.method, 'stop');
  });

  test('teacher playback cannot synthesize a replacement on failure', () async {
    final _FakeWordPronunciationTtsClient device =
        _FakeWordPronunciationTtsClient();
    int alternateCloudRequests = 0;
    final WordPronunciationService playback = WordPronunciationService(
      ttsClient: device,
      cloudAudioResolver: (String _) async {
        alternateCloudRequests++;
        return null;
      },
    );
    for (final String clip in <String>[' ', 'broken.mp3']) {
      await expectLater(
        playback.playRecordingOnly('Hello', recordedUrl: clip),
        throwsA(isA<WordPronunciationException>()),
      );
    }
    expect(device.spokenTexts, isEmpty);
    expect(alternateCloudRequests, 0);
  });

  test('uses requested language before speaking', () async {
    final _FakeWordPronunciationTtsClient client =
        _FakeWordPronunciationTtsClient();
    final WordPronunciationService service = WordPronunciationService(
      ttsClient: client,
    );

    await service.speak('街道', language: 'zh-CN');

    expect(client.languages, <String>['zh-CN']);
    expect(client.spokenTexts, <String>['街道']);
  });
}

class _FakeWordPronunciationTtsClient extends WordPronunciationTtsClient {
  final List<String> languages = <String>[];
  final List<String> spokenTexts = <String>[];

  @override
  Future<void> speakText(
    String text, {
    String language = 'en-US',
    String engine = '',
    String voice = '',
    double rate = 0.75,
    String? renderPath,
    void Function(String text, int start, int end, String word)? onTtsProgress,
  }) async {
    languages.add(language);
    spokenTexts.add(text);
  }

  @override
  Future<void> stop() async {}
}
