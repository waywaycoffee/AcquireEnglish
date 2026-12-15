import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../authentication/presentation/account_storage.dart';
import '../../authentication/presentation/auth_session.dart';
import '../../settings/presentation/settings_provider.dart';
import '../data/reading_catalog.dart';
import '../data/reading_ebooks_client.dart';
import '../domain/reading_doc.dart';
import 'reading_library_provider.dart';

final readingColdStartProvider = FutureProvider<void>((Ref ref) async {
  final String account = ref.watch(studyAccountProvider);
  final String base = ref.watch(learningSettingsProvider).resolvedCloudApiBaseUrl;
  ref.read(readingLibraryProvider);
  for (int i = 0; i < 40 && !ref.read(readingLibraryProvider).ready; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 100));
    if (!ref.mounted) return;
  }
  if (!ref.mounted || !ref.read(readingLibraryProvider).ready) return;

  // Ensure 绿野仙踪 once, then pull curated ECS ebooks (哈利波特等) into 我的书.
  await _ensureWizardOfOz(ref, account: account, base: base);
  if (!ref.mounted || account != ref.read(studyAccountProvider)) return;
  await _syncCuratedEbooks(ref, account: account, base: base);
});

Future<void> _ensureWizardOfOz(
  Ref ref, {
  required String account,
  required String base,
}) async {
  final bool hasWizardOfOz = ref
      .read(readingLibraryProvider)
      .userDocs
      .any(
        (ReadingDoc doc) =>
            doc.id == kDefaultWizardOfOzEntry.stableDocId ||
            doc.id.toLowerCase().contains('wizard-of-oz') ||
            '${doc.title}${doc.titleZh}'.contains('绿野仙踪'),
      );
  if (hasWizardOfOz) return;
  try {
    final ReadingCatalogClient client = ReadingCatalogClient(apiBaseUrl: base);
    final ReadingDoc book = await client.downloadEntry(
      kind: ReadingCatalogKind.standardebooks,
      entry: kDefaultWizardOfOzEntry,
    );
    if (!ref.mounted || account != ref.read(studyAccountProvider)) return;
    await ref.read(readingLibraryProvider.notifier).addDoc(
          book,
          checkQuota: false,
        );
  } catch (_) {
    // Offline: shelf stays empty until catalog download succeeds.
  }
}

Future<void> _syncCuratedEbooks(
  Ref ref, {
  required String account,
  required String base,
}) async {
  final String token = ref.read(authSessionProvider).accessToken.trim();
  if (token.isEmpty) return;
  final ReadingEbooksClient client = ReadingEbooksClient(
    apiBaseUrl: base,
    accessToken: token,
  );
  try {
    final List<ReadingEbookSeries> seriesList = await client.listSeries();
    for (final ReadingEbookSeries series in seriesList) {
      if (_isTestShortSeries(series.seriesId)) continue;
      for (final ReadingEbookSeriesBook book in series.books) {
        if (book.wordCount > 0 && book.wordCount < 8000) continue;
        if (!ref.mounted || account != ref.read(studyAccountProvider)) return;
        final ReadingDoc? existing =
            ref.read(readingLibraryProvider).docById(book.docId);
        if (existing != null && existing.hasBody) continue;
        try {
          final ReadingDoc doc = await client.downloadBook(book.docId);
          if (!ref.mounted || account != ref.read(studyAccountProvider)) return;
          await ref.read(readingLibraryProvider.notifier).addDoc(
                doc,
                checkQuota: false,
              );
        } catch (_) {
          // Skip one failed book; continue the rest of the series.
        }
      }
    }
  } catch (_) {
    // Offline / not logged in: keep whatever is already on device.
  } finally {
    client.close();
  }
}

bool _isTestShortSeries(String seriesId) {
  switch (seriesId.trim().toLowerCase()) {
    case 'freekids':
    case 'newsinlevels':
    case 'onestop':
      return true;
    default:
      return false;
  }
}
