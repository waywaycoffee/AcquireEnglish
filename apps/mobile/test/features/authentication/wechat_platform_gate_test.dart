import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:common_learn_english/features/authentication/data/wechat_auth_helper.dart';

void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('WeChat SDK is Android-only', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(WechatAuthHelper.isPlatformSupported, isTrue);
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(WechatAuthHelper.isPlatformSupported, isFalse);
    expect(WechatAuthHelper.unsupportedLoginMessage, contains('iOS'));
  });

  test('requestAuthCode fails fast without touching fluwx on iOS', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await expectLater(
      WechatAuthHelper.requestAuthCode(),
      throwsA(isA<StateError>()),
    );
  });
}
