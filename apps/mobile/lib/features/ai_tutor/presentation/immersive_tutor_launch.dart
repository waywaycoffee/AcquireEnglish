import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../authentication/presentation/auth_session.dart';
import '../../learn_loop/data/learn_loop_client.dart';
import '../../player/presentation/player_mock_state.dart';
import '../../player/presentation/widgets/ai_grammar_analysis_sheet.dart';
import '../../settings/presentation/settings_provider.dart';
import 'ai_tutor_session_screen.dart';

/// Context passed into ECS `tutor/ask` as immersive_reading / timed media.
class ImmersiveTutorLaunchContext {
  const ImmersiveTutorLaunchContext({
    this.contextExcerpt = '',
    this.contextPassage = '',
    this.timedMediaId = '',
    this.timeSeconds,
    this.materialId = '',
    this.materialType = 'episode',
    this.chinese = '',
  });

  final String contextExcerpt;
  final String contextPassage;
  final String timedMediaId;
  final double? timeSeconds;
  final String materialId;
  final String materialType;
  final String chinese;

  factory ImmersiveTutorLaunchContext.fromSubtitleLine({
    required PlayerSubtitleLine line,
    required String episodeId,
    String passageExtra = '',
  }) {
    final String en = line.english.trim();
    final String zh = line.chinese.trim();
    final String passage = passageExtra.trim().isNotEmpty
        ? passageExtra.trim()
        : (zh.isEmpty ? en : '$en\n$zh');
    final String mid = episodeId.trim().isEmpty ? 'subtitle' : episodeId.trim();
    return ImmersiveTutorLaunchContext(
      contextExcerpt: en,
      contextPassage: passage,
      timedMediaId: mid,
      timeSeconds: line.startMs / 1000.0,
      materialId: mid,
      materialType: 'episode',
      chinese: zh,
    );
  }

  String get askRouteQuery {
    final Map<String, String> q = <String, String>{
      'mode': 'ask',
      'companion': 'ask_anytime',
      'auto': 'explain',
      if (materialId.isNotEmpty) 'material': materialId,
      if (materialType.isNotEmpty) 'type': materialType,
      if (contextExcerpt.isNotEmpty) 'excerpt': contextExcerpt,
      if (contextPassage.isNotEmpty) 'passage': contextPassage,
      if (timedMediaId.isNotEmpty) 'media': timedMediaId,
      if (timeSeconds != null) 'time': timeSeconds!.toStringAsFixed(2),
      if (chinese.isNotEmpty) 'zh': chinese,
    };
    return Uri(queryParameters: q).query;
  }
}

/// Logged-in learners → 随时问伴学; otherwise grammar sheet fallback.
Future<void> openImmersiveTutorOrGrammar(
  BuildContext context,
  WidgetRef ref, {
  required ImmersiveTutorLaunchContext launch,
  String episodeId = '',
  bool preferPush = true,
}) async {
  final bool loggedIn = ref.read(authSessionProvider).isLoggedIn;
  if (loggedIn && launch.contextExcerpt.trim().isNotEmpty) {
    final String path =
        '${AiTutorSessionScreen.route}?${launch.askRouteQuery}';
    if (preferPush) {
      await context.push(path);
    } else {
      context.go(path);
    }
    return;
  }
  await showAiGrammarAnalysisSheet(
    context,
    english: launch.contextExcerpt,
    chinese: launch.chinese,
    episodeId: episodeId.isNotEmpty ? episodeId : launch.timedMediaId,
  );
}

/// Mark a word hard via learn-loop (no-op when logged out).
Future<bool> markTutorHardWordFromRef(
  WidgetRef ref, {
  required String word,
  String materialId = '',
}) async {
  final String trimmed = word.trim();
  if (trimmed.isEmpty) return false;
  if (!ref.read(authSessionProvider).isLoggedIn) return false;
  try {
    await LearnLoopClient(
      apiBaseUrl: ref.read(learningSettingsProvider).resolvedCloudApiBaseUrl,
      authToken: ref.read(authSessionProvider).accessToken,
    ).markTutorHardWord(
      word: trimmed,
      materialId: materialId,
    );
    return true;
  } catch (_) {
    return false;
  }
}