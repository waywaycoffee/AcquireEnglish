import 'package:common_learn_english/diagnostics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('discard URLs, query parameters, text and external stack frames', () {
    expect(diagnosticArea('/api/media/abc?token=secret'), 'media');
    expect(
      sourceLocations(
        StackTrace.fromString('#00 abs 777777 virt 0000ab32 secret'),
      ),
      <String>['virt 0000ab32'],
    );
    expect(diagnosticArea('/private-user?password=test'), 'other');
    expect(
      sourceLocations(
        StackTrace.fromString(
          'token=private\n#0 (package:common_learn_english/foo/bar.dart:17:6)\n'
          '#1 (package:other/private.dart:2:4)',
        ),
      ),
      <String>['foo/bar.dart:17:6'],
    );
  });

  testWidgets('consent is opt-in and isolated by account', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final BetaDiagnostics d = BetaDiagnostics()..bind('a@example.org', 'A');
    await tester.pump();
    expect(d.auto, false);
    await d.setAuto(true);
    d.bind('b@example.org', 'B');
    await tester.pump();
    expect(d.auto, false);
    d.bind('a@example.org', 'C');
    await tester.pump();
    expect(d.auto, true);
    d.bind('', '');
    expect(d.ready, false);
    expect(d.auto, false);
  });
}
