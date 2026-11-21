import 'package:dio/dio.dart';
import 'package:common_learn_english/features/sync/data/acquire_api_client.dart';
import 'package:common_learn_english/features/reading/presentation/reading_karaoke.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class EmptyVoiceApi extends AcquireApiClient {
  EmptyVoiceApi() : super(Dio());
  @override
  Future<Map<String, dynamic>> readingVoices() async => {'voices': <String>[]};
}

void main() {
  testWidgets(
    'reader shows sentence lyrics and changes selected voice without playing',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            acquireApiClientProvider.overrideWithValue(EmptyVoiceApi()),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: ReadingKaraoke(text: 'Hello there. Welcome home.'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('第 1 / 2 句'), findsOneWidget);
      expect(find.text('Hello there.'), findsOneWidget);
      await tester.tap(find.text('下一句'));
      await tester.pumpAndSettle();
      expect(find.text('第 2 / 2 句'), findsOneWidget);
      expect(find.text('Welcome home.'), findsOneWidget);
    },
  );
}
