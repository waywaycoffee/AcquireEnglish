import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'widgets/oral_session_colors.dart';
import 'widgets/coach_landscape.dart';
import '../domain/oral_round_summary.dart';
import '../domain/free_chat_topic.dart';
import 'study_oral_coach_tab.dart';
import '../../shared/presentation/coach_overlay_gate.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';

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
    this.freeChatTopic,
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
  final FreeChatTopic? freeChatTopic;

  OralSessionRequest withFreeChatTopic(FreeChatTopic topic) =>
      OralSessionRequest(
        title: title,
        subtitle: subtitle,
        scenarioId: scenarioId,
        material: material,
        hasTranscript: hasTranscript,
        courseTitle: courseTitle,
        episodeTitle: episodeTitle,
        episodeId: episodeId,
        duration: duration,
        guidedLesson: guidedLesson,
        showPrep: showPrep,
        freeChatTopic: topic,
      );
}

/// 准备页 → 聊天 → 报告页.
///
/// The report deliberately lives after the chat route instead of inside it: it
/// is where the learner leaves, not another bubble in the conversation.
Future<OralRoundSummary?> openOralSession(
  BuildContext context,
  OralSessionRequest request,
) async {
  OralSessionRequest sessionRequest = request;
  if (request.showPrep ||
      (request.scenarioId == 'freechat' && request.freeChatTopic == null)) {
    final OralSessionRequest? start = await Navigator.of(context)
        .push<OralSessionRequest>(
          MaterialPageRoute<OralSessionRequest>(
            builder: (_) => OralSessionPrepPage(request: request),
          ),
        );
    if (start == null || !context.mounted) return null;
    sessionRequest = start;
  }
  if (!context.mounted) return null;

  OralRoundSummary? summary;
  await Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => OralSessionChatPage(
        request: sessionRequest,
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

class OralSessionPrepPage extends StatefulWidget {
  const OralSessionPrepPage({required this.request, super.key});

  final OralSessionRequest request;

  @override
  State<OralSessionPrepPage> createState() => _OralSessionPrepPageState();
}

class _OralSessionPrepPageState extends State<OralSessionPrepPage> {
  late FreeChatTopic? _topic = widget.request.freeChatTopic;
  OralSessionRequest get request => widget.request;

  @override
  Widget build(BuildContext context) =>
      CoachSurface(child: _buildCoachScreen(context));

  Widget _buildCoachScreen(BuildContext context) {
    final int minutes = (request.duration ?? const Duration(minutes: 3))
        .inMinutes
        .clamp(1, 60);
    final c = OralSessionColors.of(context);
    final free = request.scenarioId == 'freechat';
    return Scaffold(
      backgroundColor: c.canvas,
      appBar: AppBar(
        leading: secondaryBackLeading(context),
        backgroundColor: c.canvas,
        elevation: 0,
        foregroundColor: c.ink,
        title: const Text('准备开始'),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 20),
              children: <Widget>[
                ClipRRect(
                  borderRadius: BorderRadius.circular(24),
                  child: Stack(
                    children: [
                      const Positioned.fill(child: CoachLandscape()),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.timer_outlined,
                                  size: 17,
                                  color: c.accent,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    '大约 $minutes 分钟',
                                    style: TextStyle(
                                      color: c.accent,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              request.title,
                              style: TextStyle(
                                color: c.ink,
                                fontSize: 23,
                                fontWeight: FontWeight.w800,
                                height: 1.3,
                              ),
                            ),
                            if (request.subtitle.trim().isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(
                                  request.subtitle,
                                  style: TextStyle(color: c.ink, height: 1.45),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (free) ...<Widget>[
                  const SizedBox(height: 22),
                  Text(
                    '今天想聊什么？',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: c.ink,
                    ),
                  ),
                  const SizedBox(height: 12),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final textWidth =
                          MediaQuery.textScalerOf(context).scale(13) * 5 + 22;
                      final count =
                          ((constraints.maxWidth + 8) / (textWidth + 8))
                              .floor()
                              .clamp(1, 3);
                      return Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final topic in FreeChatTopic.choices)
                            SizedBox(
                              width:
                                  (constraints.maxWidth - 8 * (count - 1)) /
                                  count,
                              child: _TopicChoice(
                                key: ValueKey<String>(
                                  'free-chat-topic-${topic.id}',
                                ),
                                topic: topic,
                                selected: _topic?.id == topic.id,
                                onTap: () => setState(() => _topic = topic),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                  if (_topic case final FreeChatTopic topic)
                    Container(
                      margin: const EdgeInsets.only(top: 16),
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: c.tint,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '第一问：${topic.question}',
                            style: TextStyle(
                              height: 1.4,
                              fontSize: 16,
                              color: c.ink,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '可以用这句话开头',
                            style: TextStyle(fontSize: 12, color: c.subtle),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            topic.starter,
                            style: TextStyle(
                              color: c.accent,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
                const SizedBox(height: 18),
                _PrepLine(
                  icon: Icons.chat_bubble_outline_rounded,
                  title: '外教先说，你跟着说',
                  detail: request.hasTranscript
                      ? '围绕这一集的台词和情节练习'
                      : '先听问题，再用自己的话回答',
                ),
                _PrepLine(
                  icon: Icons.mic_none_rounded,
                  title: '按住说话，松开结束',
                  detail: '说错没关系，外教会帮你换个更自然的说法',
                ),
                if (request.material.trim().isNotEmpty)
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: c.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: c.line),
                    ),
                    child: Text(
                      _firstLines(request.material),
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: c.subtle,
                        fontSize: 14,
                        height: 1.6,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Align(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Row(
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text('先不练', style: TextStyle(color: c.subtle)),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: OralSessionColors.primary,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(0, 52),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                      ),
                      icon: const Icon(Icons.mic_rounded),
                      onPressed: free && _topic == null
                          ? null
                          : () => Navigator.of(context).pop(
                              _topic == null
                                  ? request
                                  : request.withFreeChatTopic(_topic!),
                            ),
                      label: Text(
                        free ? '开始聊' : '开始',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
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

class _TopicChoice extends StatelessWidget {
  const _TopicChoice({
    required this.topic,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final FreeChatTopic topic;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = OralSessionColors.of(context);
    final (icon, hue) = switch (topic.id) {
      'today' => (Icons.wb_sunny_rounded, const Color(0xFFCF7817)),
      'food' => (Icons.ramen_dining_rounded, const Color(0xFFD95443)),
      'travel' => (Icons.flight_takeoff_rounded, const Color(0xFF237EB6)),
      'hobbies' => (Icons.sports_basketball_rounded, const Color(0xFFC25D27)),
      'work' => (Icons.auto_stories_rounded, const Color(0xFF087F73)),
      'movies' => (Icons.headphones_rounded, const Color(0xFF7858B8)),
      'friends' => (Icons.groups_rounded, const Color(0xFFBE4A75)),
      'dreams' => (Icons.rocket_launch_rounded, const Color(0xFF5575C3)),
      _ => (Icons.forum_rounded, const Color(0xFF147773)),
    };
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? OralSessionColors.primary : c.surface,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
            child: Column(
              children: [
                Icon(
                  selected ? Icons.check_circle_rounded : icon,
                  color: selected
                      ? const Color(0xFFFFDC79)
                      : (c.dark ? Color.lerp(hue, Colors.white, .42) : hue),
                  size: 25,
                ),
                const SizedBox(height: 6),
                Text(
                  topic.title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: selected ? Colors.white : c.ink,
                    fontSize: 13,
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
    final c = OralSessionColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: c.tint,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, size: 20, color: c.accent),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: TextStyle(
                    color: c.ink,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  detail,
                  style: TextStyle(color: c.subtle, fontSize: 13, height: 1.4),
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
    final c = OralSessionColors.of(context);
    return Scaffold(
      backgroundColor: c.sky,
      appBar: AppBar(
        leading: secondaryBackLeading(context),
        title: Text(
          request.freeChatTopic == null
              ? request.title
              : '${request.title} · ${request.freeChatTopic!.title}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
        foregroundColor: c.ink,
      ),
      body: SafeArea(
        child: Padding(
          padding: EdgeInsets.zero,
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
            initialFreeChatTopic: request.freeChatTopic,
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
  Widget build(BuildContext context) =>
      CoachSurface(child: _buildCoachScreen(context));

  Widget _buildCoachScreen(BuildContext context) {
    final c = OralSessionColors.of(context);
    final int? pron = summary.pronPercent;
    return Scaffold(
      backgroundColor: c.canvas,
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
                    color: c.ink,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  summary.topicLabel,
                  style: TextStyle(color: c.subtle, fontSize: 13),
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
                    color: c.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: c.line),
                  ),
                  child: Row(
                    children: <Widget>[
                      Icon(
                        summary.questComplete
                            ? Icons.check_circle_rounded
                            : Icons.flag_outlined,
                        color: summary.questComplete ? c.accent : c.subtle,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '今日目标 ${summary.questDone}/${summary.questTarget}'
                          '${summary.questComplete ? ' · 已达成' : ''}',
                          style: TextStyle(
                            color: c.ink,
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
                      color: c.ink,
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
                        color: c.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: c.line),
                      ),
                      child: SelectableText(
                        expression,
                        style: TextStyle(
                          color: c.ink,
                          fontSize: 14,
                          height: 1.45,
                        ),
                      ),
                    ),
                ],
                const SizedBox(height: 26),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: OralSessionColors.primary,
                    foregroundColor: Colors.white,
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
                  child: Text('去复习这几项', style: TextStyle(color: c.subtle)),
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
    final c = OralSessionColors.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: c.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            style: TextStyle(
              color: c.subtle,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          RichText(
            text: TextSpan(
              style: TextStyle(
                color: c.accent,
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
                      color: c.subtle,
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
