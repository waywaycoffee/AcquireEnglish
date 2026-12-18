import 'package:common_learn_english/core/diagnostics/sentry_setup.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

void main() {
  test('unapproved SDK events cannot leave the device', () {
    expect(
      authorizedEvent(SentryEvent(message: SentryMessage('sensitive')), Hint()),
      isNull,
    );
  });
  test('strip exception text and local variables', () {
    final SentryEvent event = SentryEvent(
      exceptions: <SentryException>[
        SentryException(
          type: 'StateError',
          value: 'secret',
          stackTrace: SentryStackTrace(
            frames: <SentryStackFrame>[
              SentryStackFrame(
                fileName: '/secret/app.dart',
                contextLine: 'secret',
              ),
            ],
          ),
        ),
      ],
    );
    final SentryEvent? clean = scrubSentryPii(event, Hint());
    expect(clean!.toJson().toString(), isNot(contains('secret')));
  });
  test('scrubSentryPii removes user identity and auth headers', () {
    final SentryEvent event = SentryEvent(
      message: SentryMessage('boom'),
      user: SentryUser(
        id: 'u1',
        email: 'parent@example.com',
        username: 'parent',
        ipAddress: '1.2.3.4',
      ),
      request: SentryRequest(
        url: 'https://example.com/api/x',
        cookies: 'sid=abc',
        headers: <String, String>{
          'Authorization': 'Bearer secret',
          'Cookie': 'sid=abc',
          'X-Api-Key': 'key',
          'Content-Type': 'application/json',
        },
      ),
    );

    final SentryEvent? scrubbed = scrubSentryPii(event, Hint());

    expect(scrubbed, isNotNull);
    expect(scrubbed!.user, isNull);
    expect(scrubbed.request!.cookies, isNull);
    expect(scrubbed.request!.headers.keys, <String>['Content-Type']);
    expect(scrubbed.request!.headers['Content-Type'], 'application/json');
    expect(scrubbed.message?.formatted, 'boom');
  });

  test('scrubSentryPii keeps events without request or user', () {
    final SentryEvent? scrubbed = scrubSentryPii(
      SentryEvent(message: SentryMessage('plain')),
      Hint(),
    );
    expect(scrubbed, isNotNull);
    expect(scrubbed!.user, isNull);
    expect(scrubbed.request, isNull);
  });
}
