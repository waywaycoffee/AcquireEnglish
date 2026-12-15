import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../community/presentation/community_social_screen.dart';
import '../../../community/presentation/community_works_screen.dart';
import '../../../community/presentation/study_pk_screen.dart';
import '../../../exam/data/exam_reading_paper_store.dart';
import '../../../flashcards/flashcards_providers.dart';
import '../../../oral_plan/presentation/oral_plan_screen.dart';
import '../../../phrases/presentation/chunk_studio.dart';
import '../../../reading/presentation/reading_library_provider.dart';
import '../../../review_hub/presentation/review_hub_screen.dart';
import '../../../settings/presentation/ai_subtitle_management_screen.dart';
import '../../../settings/presentation/cloud_subtitle_library_screen.dart';
import '../../../settings/presentation/learning_preferences_screen.dart';
import '../../../word_guard/domain/word_guard_stages.dart';
import '../../../word_guard/presentation/wg_hall_screen.dart';
import '../../../word_guard/presentation/wg_loadout_screen.dart';
import '../../../word_guard/presentation/wg_pet_room_screen.dart';
import '../../../word_guard/presentation/wg_stage_map_screen.dart';

/// Screen constructors for pages normally reached by imperative navigator pushes.
/// Keep these outside the app's router so they never create public deep links.
final Map<String, WidgetBuilder> sweepPages = {
  'push/learning-preferences': (_) => const LearningPreferencesScreen(),
  'push/subtitle-management': (_) => const AiSubtitleManagementScreen(),
  'push/cloud-subtitles': (_) => const CloudSubtitleLibraryScreen(),
  'push/community-social': (_) => const CommunitySocialScreen(),
  'push/community-works': (_) => const CommunityWorksScreen(),
  'push/study-pk': (_) => const StudyPkScreen(),
  'push/oral-plan': (_) => const OralPlanScreen(),
  'push/review-hub': (_) => const ReviewHubScreen(),
  'push/game-hall': (_) => const WgHallScreen(),
  'push/game-map': (_) => const WgStageMapScreen(),
  'push/game-pets': (_) => const WgPetRoomScreen(),
  'push/game-loadout': (_) => WgLoadoutScreen(stage: stageOf(1)!),
  'push/chunk-directory': (_) => const ChunkStudioDirectory(),
};

/// Resolve ids on device. Never write personal identifiers to performance logs.
Future<String?> sweepLocation(BuildContext context, String path) async {
  final container = ProviderScope.containerOf(context, listen: false);
  switch (path) {
    case '/words/flashcards/:id':
      final cards = await container
          .read(flashcardsClientProvider)
          .listCards()
          .timeout(const Duration(seconds: 5));
      for (final card in cards) {
        if (card.status == 'ILLUSTRATED' && card.id.isNotEmpty) {
          return '/words/flashcards/${Uri.encodeComponent(card.id)}';
        }
      }
      return null;
    case '/reading/:docId':
      final books = container.read(readingLibraryProvider).builtin;
      if (books.isEmpty) return null;
      return '/reading/${Uri.encodeComponent(books.first.id)}';
    case '/exam/reading/paper':
    case '/exam/reading/guided':
    case '/exam/reading/mock':
      final papers = container.read(examReadingPaperProvider).papers;
      if (papers.isEmpty) return null;
      return '$path?paperId=${Uri.encodeQueryComponent(papers.first.id)}';
    default:
      return path.contains(':') ? null : path;
  }
}
