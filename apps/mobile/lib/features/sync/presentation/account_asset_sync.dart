import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../authentication/presentation/auth_session.dart';
import '../../avatar/presentation/avatar_provider.dart';
import 'cloud_catalog_sync.dart';
import 'user_assets_provider.dart';

/// Keep the three independent reads active even when login navigates away
/// from its widget, or the restored route isn't the home screen.
final accountAssetSyncProvider = Provider<void>((Ref ref) {
  ref.listen(userAssetsProvider, (_, _) {});
  ref.listen(avatarMeProvider, (_, _) {});
  ref.listen(cloudCatalogSyncProvider, (_, _) {});
});

void refreshAccountAssets(WidgetRef ref) {
  if (!ref.read(authSessionProvider).isLoggedIn) return;
  ref.invalidate(userAssetsProvider);
  ref.invalidate(avatarMeProvider);
  ref.invalidate(cloudCatalogSyncProvider);
}
