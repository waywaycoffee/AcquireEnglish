import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../authentication/presentation/auth_session.dart';
import '../../learn_loop/data/learn_loop_client.dart';
import '../../player/presentation/player_mock_state.dart';
import '../../player/presentation/widgets/ai_grammar_analysis_sheet.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../domain/companion_teach_policy.dart';
import '../domain/line_teachability.dart';
import '../domain/video_kp_sidecar.dart';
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
    this.discussionQuestions = const <Map<String, String>>[],
  });

  final String contextExcerpt;
  final String contextPassage;
  final String timedMediaId;
  final double? timeSeconds;
  final String materialId;
  final String materialType;
  final String chinese;

  /// 书的预置精讲包：fact / opinion / transfer。
  final List<Map<String, String>> discussionQuestions;

  factory ImmersiveTutorLaunchContext.fromSubtitleLine({
    required PlayerSubtitleLine line,
    required String episodeId,
    String passageExtra = '',
    List<PlayerSubtitleLine> allLines = const <PlayerSubtitleLine>[],
    int nearbyRadius = 3,
  }) {
    final String en = line.english.trim();
    final String zh = line.chinese.trim();
    final String nearby = buildNearbySubtitlePassage(
      allLines: allLines,
      focus: line,
      radius: nearbyRadius,
    );
    final String passage = nearby.isNotEmpty
        ? nearby
        : (passageExtra.trim().isNotEmpty
            ? passageExtra.trim()
            : (zh.isEmpty ? en : '$en\n$zh'));
    final String episodeKey =
        episodeId.trim().isEmpty ? 'subtitle' : episodeId.trim();
    // Drama highlights use `dh-hl-{clipId}` as the player episode id; Focus
    // material_id is the bare clip id so KP sidecars resolve (contract C).
    final String clipId = VideoKpSidecar.clipIdFromEpisodeId(episodeKey);
    return ImmersiveTutorLaunchContext(
      contextExcerpt: en,
      contextPassage: passage,
      timedMediaId: episodeKey,
      timeSeconds: line.startMs / 1000.0,
      materialId: clipId,
      materialType: 'episode',
      chinese: zh,
    );
  }

  factory ImmersiveTutorLaunchContext.fromReading({
    required String docId,
    required String focusedSentence,
    required String pageOrDocPassage,
    String chinese = '',
  }) {
    final String focus = focusedSentence.trim();
    final String passage = pageOrDocPassage.trim();
    final String excerpt = focus.isNotEmpty
        ? focus
        : (passage.length > 280 ? '${passage.substring(0, 280)}…' : passage);
    final String mid = docId.trim().isEmpty ? 'reading' : docId.trim();
    return ImmersiveTutorLaunchContext(
      contextExcerpt: excerpt,
      contextPassage: passage.isNotEmpty ? passage : excerpt,
      materialId: mid,
      materialType: 'reading',
      chinese: chinese.trim(),
    );
  }

  /// Interactive TapBook / 绘本 pages. Wire type is always `tapbook`.
  factory ImmersiveTutorLaunchContext.fromTapBook({
    required String bookId,
    required String excerpt,
    required String passage,
    String chinese = '',
    int? pageIndex,
  }) {
    final String mid = bookId.trim().isEmpty ? 'tapbook' : bookId.trim();
    final String ex = excerpt.trim();
    final String pass = passage.trim().isNotEmpty ? passage.trim() : ex;
    return ImmersiveTutorLaunchContext(
      contextExcerpt: ex,
      contextPassage: pass,
      materialId: mid,
      materialType: 'tapbook',
      chinese: chinese.trim(),
      timeSeconds: pageIndex?.toDouble(),
    );
  }

  /// Default nearby-subtitle window (±N lines around the active cue).
  static const int defaultNearbyRadius = 3;

  /// Deep-link into ask session. Does **not** set `auto=explain` —
  /// teach packs open only after the user taps「我不懂」(contract A).
  String get askRouteQuery {
    final Map<String, String> q = <String, String>{
      'mode': 'ask',
      'companion': 'ask_anytime',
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

/// Build a bilingual passage from ±[radius] cues around [focus].
String buildNearbySubtitlePassage({
  required List<PlayerSubtitleLine> allLines,
  required PlayerSubtitleLine focus,
  int radius = 3,
}) {
  if (allLines.isEmpty) {
    final String en = focus.english.trim();
    final String zh = focus.chinese.trim();
    if (en.isEmpty && zh.isEmpty) return '';
    return zh.isEmpty ? en : '$en\n$zh';
  }
  int index = allLines.indexOf(focus);
  if (index < 0) {
    index = allLines.indexWhere(
      (PlayerSubtitleLine l) =>
          l.startMs == focus.startMs && l.english == focus.english,
    );
  }
  if (index < 0) index = 0;
  final int start = (index - radius).clamp(0, allLines.length - 1);
  final int end = (index + radius).clamp(0, allLines.length - 1);
  final StringBuffer buf = StringBuffer();
  for (int i = start; i <= end; i++) {
    final PlayerSubtitleLine line = allLines[i];
    final String en = line.english.trim();
    final String zh = line.chinese.trim();
    if (en.isEmpty && zh.isEmpty) continue;
    if (buf.isNotEmpty) buf.writeln();
    if (i == index) buf.write('>> ');
    if (en.isNotEmpty) {
      buf.write(en);
      if (zh.isNotEmpty) buf.write('\n$zh');
    } else {
      buf.write(zh);
    }
  }
  return buf.toString().trim();
}

/// Logged-in learners → 随时问伴读; otherwise grammar sheet fallback.
///
/// Prefer [asSheet] from in-player / in-reader so the material stays underneath
/// (「返回素材」closes the sheet). Hub / deep-links keep [preferPush].
Future<void> openImmersiveTutorOrGrammar(
  BuildContext context,
  WidgetRef ref, {
  required ImmersiveTutorLaunchContext launch,
  String episodeId = '',
  bool preferPush = true,
  bool asSheet = false,
}) async {
  final bool loggedIn = ref.read(authSessionProvider).isLoggedIn;
  if (loggedIn && launch.contextExcerpt.trim().isNotEmpty) {
    if (asSheet) {
      await showImmersiveTutorSheet(context, launch: launch);
      return;
    }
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

/// Modal 伴读 session over the current player/reader (keeps material underneath).
///
/// [proactiveTeach]: 伴学 honor 懂了 / 停止讲解.
/// Auto-explain runs only when [autoExplain] is true **and** the cue looks
/// teachable — filler lines open the sheet without calling ECS.
///
/// Default: auto-explain only for proactive 伴学. Plain「随时问」opens ready
/// to chat (no surprise token burn).
Future<CompanionTeachSessionResult?> showImmersiveTutorSheet(
  BuildContext context, {
  required ImmersiveTutorLaunchContext launch,
  bool proactiveTeach = false,
  bool? autoExplain,
  String explainPrompt = '',
}) {
  // Contract: never auto-dump a teach pack on open. User taps「我不懂」.
  final bool doAuto = autoExplain == true;
  final LineTeachability teach = assessLineTeachability(
    launch.contextExcerpt,
    chinese: launch.chinese,
  );
  String prompt = explainPrompt.trim();
  if (doAuto && prompt.isEmpty) {
    prompt = teach.preferLightPrompt
        ? kBanxueLightExplainPrompt
        : kBanxueExplainPrompt;
  } else if (doAuto &&
      teach.preferLightPrompt &&
      prompt == kBanxueExplainPrompt) {
    prompt = kBanxueLightExplainPrompt;
  }

  final double sheetHeight = MediaQuery.sizeOf(context).height * 0.88;
  return showModalBottomSheet<CompanionTeachSessionResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: AppDesignTokens.appWhite,
    builder: (BuildContext sheetContext) {
      return SizedBox(
        height: sheetHeight,
        child: AiTutorSessionScreen(
          materialId: launch.materialId,
          materialType: launch.materialType,
          initialMode: 'ask',
          companionModeRaw: 'ask_anytime',
          contextExcerpt: launch.contextExcerpt,
          contextPassage: launch.contextPassage,
          timedMediaId: launch.timedMediaId,
          timeSeconds: launch.timeSeconds,
          autoExplain: doAuto && teach.shouldAutoExplain,
          embedded: true,
          proactiveTeach: proactiveTeach,
          explainPrompt: prompt,
          skipAutoExplainHint: '',
          offerTeachPack: !doAuto,
          discussionQuestions: launch.discussionQuestions,
        ),
      );
    },
  );
}

/// Choice sheet: primary 随时问伴读, secondary 口语陪练.
Future<String?> showCompanionAskChoiceSheet(BuildContext context) {
  return showModalBottomSheet<String>(
    context: context,
    backgroundColor: AppDesignTokens.appWhite,
    showDragHandle: true,
    builder: (BuildContext ctx) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                '问我',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: AppDesignTokens.textPrimary,
                ),
              ),
              const SizedBox(height: 12),
              ListTile(
                leading: Icon(
                  Icons.psychology_alt_rounded,
                  color: AppDesignTokens.primaryBlue,
                ),
                title: Text(
                  '随时问伴读',
                  style: TextStyle(
                    color: AppDesignTokens.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                subtitle: Text(
                  '围绕当前素材答疑 · 走云端伴读',
                  style: TextStyle(color: AppDesignTokens.textSecondary),
                ),
                onTap: () => Navigator.pop(ctx, 'companion'),
              ),
              ListTile(
                leading: Icon(
                  Icons.mic_rounded,
                  color: AppDesignTokens.brandGreen,
                ),
                title: Text(
                  '口语陪练',
                  style: TextStyle(color: AppDesignTokens.textPrimary),
                ),
                subtitle: Text(
                  '按住开口 · 口语陪练课堂',
                  style: TextStyle(color: AppDesignTokens.textSecondary),
                ),
                onTap: () => Navigator.pop(ctx, 'oral'),
              ),
            ],
          ),
        ),
      );
    },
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
