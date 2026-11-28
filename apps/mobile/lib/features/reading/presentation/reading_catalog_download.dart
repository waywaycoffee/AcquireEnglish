import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../authentication/presentation/auth_session.dart';
import '../../settings/presentation/settings_provider.dart';
import '../data/reading_catalog.dart';
import '../data/reading_ebooks_client.dart';
import '../domain/reading_doc.dart';
import 'reading_catalog_provider.dart';

/// Download one catalog row into a [ReadingDoc] (shelf-ready).
Future<ReadingDoc> downloadReadingCatalogEntry(
  WidgetRef ref, {
  required ReadingCatalogKind kind,
  required ReadingCatalogEntry entry,
}) async {
  if (entry.id.startsWith('ebook-')) {
    final String token = ref.read(authSessionProvider).accessToken.trim();
    if (token.isEmpty) {
      throw StateError('请先登录后再同步云端电子书');
    }
    final ReadingEbooksClient ebooks = ReadingEbooksClient(
      apiBaseUrl: ref.read(learningSettingsProvider).resolvedCloudApiBaseUrl,
      accessToken: token,
    );
    try {
      return await ebooks.downloadBook(entry.id);
    } finally {
      ebooks.close();
    }
  }
  if (entry.id.startsWith('starter-')) {
    return ref.read(readingCatalogClientProvider).downloadStarter(entry.id);
  }
  return ref
      .read(readingCatalogClientProvider)
      .downloadEntry(kind: kind, entry: entry);
}