import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../settings/presentation/settings_provider.dart';
import '../data/reading_catalog.dart';

final Provider<ReadingCatalogClient> readingCatalogClientProvider =
    Provider<ReadingCatalogClient>(
      (Ref ref) => ReadingCatalogClient(
        apiBaseUrl: ref.watch(learningSettingsProvider).resolvedCloudApiBaseUrl,
      ),
    );