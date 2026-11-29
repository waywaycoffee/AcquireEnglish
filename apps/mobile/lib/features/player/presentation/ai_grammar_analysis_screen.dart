import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';
import 'widgets/ai_grammar_analysis_sheet.dart';

/// Full-screen AI 语法解析（exports/ai-grammar），sheet 仍作快捷入口。
class AiGrammarAnalysisScreen extends ConsumerWidget {
  const AiGrammarAnalysisScreen({
    required this.english,
    this.chinese = '',
    this.episodeId = '',
    super.key,
  });

  static const String route = '/grammar/analyze';

  final String english;
  final String chinese;
  final String episodeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      backgroundColor: AppDesignTokens.softWhite,
      appBar: AppBar(
        backgroundColor: AppDesignTokens.softWhite,
        foregroundColor: AppDesignTokens.textPrimary,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        title: Text(
          'AI 语法解析',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            color: AppDesignTokens.textPrimary,
          ),
        ),
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          onPressed: () => context.canPop() ? context.pop() : context.go('/home'),
        ),
      ),
      body: AiGrammarAnalysisSheet(
        english: english,
        chinese: chinese,
        episodeId: episodeId,
        asFullScreen: true,
      ),
    );
  }
}

/// Open full-screen grammar analysis (preferred) with sheet fallback helper.
Future<void> openAiGrammarAnalysis(
  BuildContext context, {
  required String english,
  String chinese = '',
  String episodeId = '',
  bool preferFullScreen = true,
}) {
  if (preferFullScreen) {
    return context.push(
      '${AiGrammarAnalysisScreen.route}'
      '?en=${Uri.encodeComponent(english)}'
      '&zh=${Uri.encodeComponent(chinese)}'
      '&ep=${Uri.encodeComponent(episodeId)}',
    );
  }
  return showAiGrammarAnalysisSheet(
    context,
    english: english,
    chinese: chinese,
    episodeId: episodeId,
  );
}
