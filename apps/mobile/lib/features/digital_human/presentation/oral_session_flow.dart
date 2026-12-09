import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';
import '../domain/oral_round_summary.dart';
import 'study_oral_coach_tab.dart';

/// What one speaking session is about. Built by whoever opens the flow —
/// a plan day, the free-chat entry, or the episode finish page.
class OralSessionRequest {
  const OralSessionRequest({
    required this.title,
    this.subtitle = '',
    this.scenarioId = 'freechat',
    this.material = '',
    this.hasTranscript = false,
    this.courseTitle = '',
    this.episodeTitle = '',
    this.episodeId,
    this.duration,
    this.guidedLesson = false,
    this.showPrep = true,
  });

  final String title;
  final String subtitle;
  final String scenarioId;

  /// Coach material: subtitles for an episode, target sentences for a plan day.
  final String material;
  final bool hasTranscript;
  final String courseTitle;
  final String episodeTitle;
  final String? episodeId;

  /// Talking time. `null` keeps the coach's own default (3 minutes).
  final Duration? duration;
  final bool guidedLesson;

  /// Plan lessons and free chat both open on the prep page; in-player sheets
  /// keep the chat alone.
  final bool showPrep;
}

/// 准备页 → 聊天 → 报告页.
///
/// The report deliberately lives after the chat route instead of inside it: it
/// is where the learner leaves, not another bubble in the conversation.
Future<OralRoundSummary?> openOralSession(
  BuildContext context,
  OralSessionRequest request,
) async {
  if (request.showPrep) {
    final bool? start = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => OralSessionPrepPage(request: request),
      ),
    );
    if (start != true || !context.mounted) return null;
  }
  if (!context.mounted) return null;

  OralRoundSummary? summary;
  await Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => OralSessionChatPage(
        request: request,
        onFinished: (OralRoundSummary value) => summary = value,
      ),
    ),
  );
  final OralRoundSummary? finished = summary;
  if (finished == null || !context.mounted) return finished;
  await Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => OralSessionReportPage(summary: finished),
    ),
  );
  return finished;
}

class OralSessionPrepPage extends StatelessWidget {
  const OralSessionPrepPage({required this.request, super.key});

  final OralSessionRequest request;

  @override
  Widget build(BuildContext context) {
    final int minutes = (request.duration ?? const Duration(minutes: 3))
        .inMinutes
        .clamp(1, 60);
    return Scaffold(
      backgroundColor: AppDesignTokens.softWhite,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        foregroundColor: AppDesignTokens.textPrimary,
        title: const Text('准备开始'),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              children: <Widget>[
                Text(
                  request.title,
                  style: TextStyle(
                    color: AppDesignTokens.textPrimary,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    height: 1.3,
                  ),
                ),
                if (request.subtitle.trim().isNotEmpty) ...<Widget>[
                  const SizedBox(height: 6),
                  Text(
                    request.subtitle,
                    style: TextStyle(
                      color: AppDesignTokens.textSecondary,
                      fontSize: 14,
                      height: 1.5,
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                _PrepLine(
                  icon: Icons.timer_outlined,
                  title: '大约 $minutes 分钟',
                  detail: '到时间自己会停，也可以随时点挂断',
                ),
                _PrepLine(
                  icon: Icons.chat_bubble_outline_rounded,
                  title: '外教先说，你跟着说',
                  detail: request.hasTranscript
                      ? '只用这一集的台词和情节，不会跑题'
                      : '只聊这个情景，不考语法填空',
                ),
                _PrepLine(
                  icon: Icons.mic_none_rounded,
                  title: '说错不要紧',
                  detail: '一次只说一个问题，纠正完继续往前走',
                ),
                if (request.material.trim().isNotEmpty) ...<Widget>[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppDesignTokens.appWhite,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppDesignTokens.borderGray),
                    ),
                    child: Text(
                      _firstLines(request.material),
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppDesignTokens.textSecondary,
                        fontSize: 13,
                        height: 1.6,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 28),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppDesignTokens.brandGreen,
                    foregroundColor: AppDesignTokens.onAccent,
                    minimumSize: const Size.fromHeight(52),
                  ),
                  onPressed: () => Navigator.of(context).pop(true),
                  child: const Text(
                    '开始',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: Text(
                    '先不练',
                    style: TextStyle(color: AppDesignTokens.textSecondary),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _firstLines(String material) {
    final List<String> parts = material
        .split(RegExp(r'(?<=[.!?])\s+'))
        .where((String s) => s.trim().isNotEmpty)
        .take(3)
        .toList(growable: false);
    return parts.join(' ');
  }
}

class _PrepLine extends StatelessWidget {
  const _PrepLine({
    required this.icon,
    required this.title,
    required this.detail,
  });

  final IconData icon;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: AppDesignTokens.brandGreen.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, size: 20, color: AppDesignTokens.brandGreenDark),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: TextStyle(
                    color: AppDesignTokens.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  detail,
                  style: TextStyle(
                    color: AppDesignTokens.textSecondary,
                    fontSize: 13,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class OralSessionChatPage extends StatelessWidget {
  const OralSessionChatPage({
    required this.request,
    required this.onFinished,
    super.key,
  });

  final OralSessionRequest request;
  final ValueChanged<OralRoundSummary> onFinished;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF14102A),
      appBar: AppBar(
        title: Text(request.title),
        backgroundColor: Colors.transparent,
        elevation: 0,
        foregroundColor: Colors.white,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: StudyOralCoachTab(
            topicSummary: request.subtitle.trim().isNotEmpty
                ? request.subtitle
                : request.title,
            articleExcerpt: request.material,
            courseTitle: request.courseTitle.trim().isNotEmpty
                ? request.courseTitle
                : request.title,
            episodeTitle: request.episodeTitle,
            hasTranscript: request.hasTranscript,
            episodeId: request.episodeId,
            initialScenarioId: request.scenarioId,
            sessionBudget: request.duration,
            guidedLesson: request.guidedLesson,
            standalone: true,
            onRoundFinished: (OralRoundSummary summary) {
              Navigator.of(context).pop();
              onFinished(summary);
            },
          ),
        ),
      ),
    );
  }
}

/// The exit the chat page never had: one place to see what this round produced.
class OralSessionReportPage extends StatelessWidget {
  const OralSessionReportPage({required this.summary, super.key});

  final OralRoundSummary summary;

  @override
  Widget build(BuildContext context) {
    final int? pron = summary.pronPercent;
    return Scaffold(
      backgroundColor: AppDesignTokens.softWhite,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              children: <Widget>[
                Text(
                  summary.isGuidedLesson ? '本轮小结' : '练习报告',
                  style: TextStyle(
                    color: AppDesignTokens.textPrimary,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  summary.topicLabel,
                  style: TextStyle(
                    color: AppDesignTokens.textSecondary,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: _MetricTile(
                        label: '开口',
                        value: '${summary.turns}',
                        unit: '次',
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _MetricTile(
                        label: '发音均分',
                        value: pron == null ? '—' : '$pron',
                        unit: pron == null ? '' : '%',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: _MetricTile(
                        label: '待复习',
                        value: '${summary.dueReview}',
                        unit: '项',
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _MetricTile(
                        label: '错题',
                        value: '${summary.wrongItems}',
                        unit: '项',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppDesignTokens.appWhite,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppDesignTokens.borderGray),
                  ),
                  child: Row(
                    children: <Widget>[
                      Icon(
                        summary.questComplete
                            ? Icons.check_circle_rounded
                            : Icons.flag_outlined,
                        color: summary.questComplete
                            ? AppDesignTokens.brandGreenDark
                            : AppDesignTokens.textSecondary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '今日目标 ${summary.questDone}/${summary.questTarget}'
                          '${summary.questComplete ? ' · 已达成' : ''}',
                          style: TextStyle(
                            color: AppDesignTokens.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (summary.expressions.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 20),
                  Text(
                    '明天可以复习的表达',
                    style: TextStyle(
                      color: AppDesignTokens.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (final String expression in summary.expressions)
                    Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                      decoration: BoxDecoration(
                        color: AppDesignTokens.appWhite,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppDesignTokens.borderGray),
                      ),
                      child: SelectableText(
                        expression,
                        style: TextStyle(
                          color: AppDesignTokens.textPrimary,
                          fontSize: 14,
                          height: 1.45,
                        ),
                      ),
                    ),
                ],
                const SizedBox(height: 26),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppDesignTokens.brandGreen,
                    foregroundColor: AppDesignTokens.onAccent,
                    minimumSize: const Size.fromHeight(50),
                  ),
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text(
                    '完成',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                ),
                TextButton(
                  onPressed: () {
                    Navigator.of(context).pop();
                    context.push('/review/learning');
                  },
                  child: Text(
                    '去复习这几项',
                    style: TextStyle(color: AppDesignTokens.textSecondary),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.label,
    required this.value,
    required this.unit,
  });

  final String label;
  final String value;
  final String unit;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            style: TextStyle(
              color: AppDesignTokens.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          RichText(
            text: TextSpan(
              style: TextStyle(
                color: AppDesignTokens.textPrimary,
                fontSize: 24,
                fontWeight: FontWeight.w800,
              ),
              children: <TextSpan>[
                TextSpan(text: value),
                if (unit.isNotEmpty)
                  TextSpan(
                    text: ' $unit',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppDesignTokens.textSecondary,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}