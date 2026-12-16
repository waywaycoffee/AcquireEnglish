import '../../phrases/presentation/chunk_studio.dart';
import 'package:flutter/material.dart';

import 'study_oral_coach_tab.dart';
import 'widgets/oral_session_colors.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';

/// Digital human conversation, with a guided lesson when material is supplied.
class DigitalHumanCoachScreen extends StatelessWidget {
  const DigitalHumanCoachScreen({
    super.key,
    this.initialScenarioId,
    this.lessonTitle,
    this.guidedLesson = false,
    this.openSceneMenu = false,
    this.lessonText,
    this.practiceRole,
    this.onConfirmedLearnerTurn,
  });

  final String? initialScenarioId;
  final bool guidedLesson;
  final bool openSceneMenu;
  final String? lessonTitle, lessonText, practiceRole;
  final ValueChanged<String>? onConfirmedLearnerTurn;

  @override
  Widget build(BuildContext context) {
    final String title = lessonTitle?.trim() ?? '';
    final bool hasMaterial = lessonText?.trim().isNotEmpty == true;
    final String scenarioId = (initialScenarioId ?? '').trim();
    final bool tutorQa = scenarioId == 'tutor_qa';
    final String displayTitle = title.isNotEmpty
        ? title
        : (tutorQa
              ? '语音答疑'
              : (guidedLesson && hasMaterial ? 'AI 外教课' : '数字人口语'));
    final c = OralSessionColors.of(context);
    return Scaffold(
      backgroundColor: c.sky,
      appBar: AppBar(
        actions: [IconButton(tooltip: '语块情景课', icon: const Icon(Icons.extension_outlined), onPressed: () => openChunkStudio(context, sentence: lessonText ?? ''))],
        leading: secondaryBackLeading(context),
        title: Text(displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
        backgroundColor: Colors.transparent,
        elevation: 0,
        foregroundColor: c.ink,
      ),
      body: SafeArea(
        child: Padding(
          padding: EdgeInsets.zero,
          child: StudyOralCoachTab(
            topicSummary: hasMaterial
                ? 'Practise the scenario: $displayTitle. The learner plays role ${practiceRole ?? 'learner'}. You play the other role. Use the example dialogue as context and provide helpful feedback.'
                : (tutorQa ? 'AI tutor voice Q&A' : '英语口语闲聊'),
            articleExcerpt: lessonText ?? '',
            courseTitle: displayTitle,
            hasTranscript: hasMaterial,
            standalone: true,
            guidedLesson: guidedLesson,
            openSceneMenu: openSceneMenu,
            onConfirmedLearnerTurn: onConfirmedLearnerTurn,
            initialScenarioId: hasMaterial
                ? 'video_line'
                : (scenarioId.isEmpty ? 'freechat' : scenarioId),
          ),
        ),
      ),
    );
  }
}
