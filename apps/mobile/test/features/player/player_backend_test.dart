import 'package:common_learn_english/features/player/presentation/player_backend.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('initializes media_kit backend once', () {
    bool initialized = false;

    initializeVideoPlayerBackend(
      ensureInitialized: () {
        initialized = true;
      },
    );

    expect(initialized, isTrue);
  });

  test('does not throw when native media_kit libs are missing', () {
    final bool ok = initializeVideoPlayerBackend(
      ensureInitialized: () => throw StateError('libmpv not found'),
    );

    expect(ok, isFalse);
  });
}
