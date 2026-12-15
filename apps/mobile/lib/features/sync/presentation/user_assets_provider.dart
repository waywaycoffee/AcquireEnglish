import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../authentication/presentation/auth_session.dart';
import 'asset_retry.dart';
import '../data/user_assets_service.dart';

final AsyncNotifierProvider<UserAssetsNotifier, UserAssetsSnapshot?>
userAssetsProvider =
    AsyncNotifierProvider<UserAssetsNotifier, UserAssetsSnapshot?>(
      UserAssetsNotifier.new,
    );

class UserAssetsNotifier extends AsyncNotifier<UserAssetsSnapshot?> {
  final _retry = AssetRetry();

  @override
  Future<UserAssetsSnapshot?> build() async {
    final session = ref.watch(authSessionProvider);
    _retry.start(session.accessToken);
    if (!session.isLoggedIn) {
      return null;
    }
    final activeRef = ref;
    try {
      final result = await activeRef.read(userAssetsServiceProvider).fetch();
      if (activeRef.mounted) _retry.success();
      return result;
    } catch (_) {
      _retry.schedule(activeRef);
      return null;
    }
  }

  Future<void> refresh() async {
    ref.invalidateSelf();
    await future;
  }
}
