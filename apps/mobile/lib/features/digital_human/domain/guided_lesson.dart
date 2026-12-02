/// Guided digital-human lesson models (PRD: 引导式讲解 / 素材锚定).

enum DhLessonMode { simplex, duplex }

enum DhGuideState {
  pendingAnchor,
  loading,
  explaining,
  asking,
  feedback,
  paused,
  degraded,
  finished,
}

enum DuplexAction { ignore, repeat, pullback, handoffTutor, answer }

class DhQuestion {
  const DhQuestion({
    required this.prompt,
    required this.reference,
    this.scoreMode = 'pronunciation',
    this.passScore = 80,
    this.choices = const <String>[],
    this.correctIndex,
    this.quizType = '',
  });

  factory DhQuestion.fromJson(Map<String, dynamic> json) {
    final List<String> choices = <String>[];
    final Object? rawChoices = json['choices'] ?? json['options'];
    if (rawChoices is List) {
      for (final Object? row in rawChoices) {
        final String text = '$row'.trim();
        if (text.isNotEmpty) choices.add(text);
      }
    }
    final int? correct = (json['correct_index'] as num?)?.toInt() ??
        (json['answer_index'] as num?)?.toInt();
    final String mode = '${json['score_mode'] ?? ''}'.trim();
    final String quizType = '${json['quiz_type'] ?? json['type'] ?? ''}'.trim();
    String resolvedMode = mode;
    if (resolvedMode.isEmpty) {
      if (choices.length >= 2) {
        resolvedMode = 'choice';
      } else if (quizType.contains('translate') || quizType == 'cn_en') {
        resolvedMode = 'translate';
      } else {
        resolvedMode = 'pronunciation';
      }
    }
    return DhQuestion(
      prompt: '${json['prompt'] ?? ''}'.trim(),
      reference: '${json['reference'] ?? ''}'.trim(),
      scoreMode: resolvedMode,
      passScore: (json['pass_score'] as num?)?.toInt() ?? 80,
      choices: List<String>.unmodifiable(choices),
      correctIndex: correct,
      quizType: quizType,
    );
  }

  final String prompt;
  final String reference;
  final String scoreMode;
  final int passScore;
  final List<String> choices;
  final int? correctIndex;
  final String quizType;

  bool get isChoice =>
      scoreMode == 'choice' ||
      quizType == 'mcq' ||
      quizType == 'choice' ||
      choices.length >= 2;

  bool get isTranslate =>
      scoreMode == 'translate' ||
      quizType.contains('translate') ||
      quizType == 'cn_en';
}

class DhNextAction {
  const DhNextAction({
    required this.type,
    required this.label,
    this.materialId = '',
  });

  factory DhNextAction.fromJson(Map<String, dynamic>? json) {
    if (json == null) {
      return const DhNextAction(type: '', label: '');
    }
    return DhNextAction(
      type: '${json['type'] ?? ''}'.trim(),
      label: '${json['label'] ?? ''}'.trim(),
      materialId: '${json['material_id'] ?? ''}'.trim(),
    );
  }

  final String type;
  final String label;
  final String materialId;

  bool get isOpenTutor => type == 'open_tutor';
}

class DhSegment {
  const DhSegment({
    required this.nodeId,
    required this.kind,
    required this.title,
    required this.narration,
    this.board = const <String>[],
    this.demoText = '',
    this.demoAudioUrl = '',
    this.videoUrl = '',
    this.microphoneEnabled,
    this.question,
    this.nextAction,
  });

  factory DhSegment.fromJson(Map<String, dynamic> json) => DhSegment(
        nodeId: '${json['node_id'] ?? ''}'.trim(),
        kind: '${json['kind'] ?? 'explain'}'.trim(),
        title: '${json['title'] ?? ''}'.trim(),
        narration: '${json['narration'] ?? ''}'.trim(),
        board: (json['board'] is List)
            ? (json['board'] as List)
                .map((Object? e) => '$e'.trim())
                .where((String s) => s.isNotEmpty)
                .toList(growable: false)
            : const <String>[],
        demoText: '${json['demo_text'] ?? ''}'.trim(),
        demoAudioUrl: '${json['demo_audio_url'] ?? ''}'.trim(),
        videoUrl: '${json['video_url'] ?? ''}'.trim(),
        microphoneEnabled: switch (json['mic_state']) {
          'on' => true,
          'off' => false,
          _ => null,
        },
        question: json['question'] is Map
            ? DhQuestion.fromJson(
                Map<String, dynamic>.from(json['question'] as Map),
              )
            : null,
        nextAction: DhNextAction.fromJson(
          json['next_action'] is Map
              ? Map<String, dynamic>.from(json['next_action'] as Map)
              : null,
        ),
      );

  final String nodeId;
  final String kind;
  final String title;
  final String narration;
  final List<String> board;
  final String demoText;
  final String demoAudioUrl;
  final String videoUrl;
  final bool? microphoneEnabled;
  final DhQuestion? question;
  final DhNextAction? nextAction;

  bool get needsResponse {
    // Choice / translate quizzes keep mic_state off but still need a learner turn.
    if (kind == 'shadow' || kind == 'quiz') return true;
    if (question != null &&
        (question!.isChoice || question!.isTranslate || question!.reference.isNotEmpty)) {
      return true;
    }
    return microphoneEnabled ?? false;
  }
}

class DhScript {
  const DhScript({
    required this.scriptId,
    required this.title,
    required this.materialType,
    required this.materialId,
    required this.segments,
    this.version = 1,
  });

  factory DhScript.fromJson(Map<String, dynamic> json) {
    final List<DhSegment> segments = <DhSegment>[];
    final Object? raw = json['segments'];
    if (raw is List) {
      for (final Object? row in raw) {
        if (row is Map) {
          segments.add(
            DhSegment.fromJson(Map<String, dynamic>.from(row)),
          );
        }
      }
    }
    return DhScript(
      scriptId: '${json['script_id'] ?? ''}'.trim(),
      title: '${json['title'] ?? ''}'.trim(),
      materialType: '${json['material_type'] ?? ''}'.trim(),
      materialId: '${json['material_id'] ?? ''}'.trim(),
      version: (json['version'] as num?)?.toInt() ?? 1,
      segments: List<DhSegment>.unmodifiable(segments),
    );
  }

  final String scriptId;
  final String title;
  final String materialType;
  final String materialId;
  final int version;
  final List<DhSegment> segments;
}

class DhSession {
  const DhSession({
    required this.sessionId,
    required this.scriptId,
    required this.mode,
    this.nodeIndex = 0,
    this.completedNodes = const <String>[],
  });

  factory DhSession.fromJson(Map<String, dynamic> json) => DhSession(
        sessionId: '${json['session_id'] ?? ''}'.trim(),
        scriptId: '${json['script_id'] ?? ''}'.trim(),
        mode: '${json['mode'] ?? 'simplex'}'.trim(),
        nodeIndex: (json['node_index'] as num?)?.toInt() ?? 0,
        completedNodes: (json['completed_nodes'] is List)
            ? (json['completed_nodes'] as List)
                .map((Object? e) => '$e')
                .toList(growable: false)
            : const <String>[],
      );

  final String sessionId;
  final String scriptId;
  final String mode;
  final int nodeIndex;
  final List<String> completedNodes;
}

/// Short on-screen teacher hook (emphasis only — not long filler).
String shortCompanionHook(String raw, {String fallback = ''}) {
  String text = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (text.isEmpty) {
    return fallback.trim();
  }
  for (final String sep in <String>[':', '：', ' - ', ' — ', '·']) {
    if (!text.contains(sep)) continue;
    final List<String> parts = text.split(sep);
    if (parts.length < 2) continue;
    final String left = parts.first.trim();
    final String right = parts.sublist(1).join(sep).trim();
    if (right.isEmpty) break;
    if (RegExp(r'[\u4e00-\u9fff]').hasMatch(right)) {
      text = right;
    } else if (left.runes.length <= 12 &&
        left.isNotEmpty &&
        right.runes.length <= 24) {
      text = '$left$sep$right';
    } else {
      text = right;
    }
    break;
  }
  text = text
      .replaceAll('从眼前', '从')
      .replaceFirst(RegExp(r'^(让我们|今天我们|接下来|首先来看|现在来看)+'), '')
      .replaceAll(RegExp(r'^[，,。\s]+|[，,。\s]+$'), '');
  final bool hasZh = RegExp(r'[\u4e00-\u9fff]').hasMatch(text);
  final bool mostlyEn = RegExp(r'[A-Za-z]').hasMatch(text) && !hasZh;
  if (mostlyEn) {
    final List<String> words = text.split(RegExp(r'\s+'));
    if (words.length > 8) {
      text = words.take(8).join(' ');
    }
  } else if (text.runes.length > 24) {
    text = String.fromCharCodes(text.runes.take(24)).trimRight();
  }
  return text.isEmpty ? fallback.trim() : text;
}

/// Local topic-lock classifier (mirrors server table 5 for offline UX).
DuplexAction classifyDuplexLocal(String text) {
  final String raw = text.trim();
  final String lower = raw.toLowerCase();
  if (raw.isEmpty) return DuplexAction.ignore;
  if (raw.contains('再读') ||
      raw.contains('慢一点') ||
      raw.contains('慢点') ||
      lower.contains('again') ||
      lower.contains('slower') ||
      lower.contains('repeat')) {
    return DuplexAction.repeat;
  }
  if (raw.contains('作文') ||
      raw.contains('写一篇') ||
      raw.contains('学习计划') ||
      raw.contains('规划') ||
      raw.contains('批改全文')) {
    return DuplexAction.handoffTutor;
  }
  if (raw.contains('天气') ||
      raw.contains('笑话') ||
      raw.contains('吃什么') ||
      raw.contains('无聊') ||
      raw.contains('聊天') ||
      lower.contains('weather') ||
      lower.contains('joke')) {
    return DuplexAction.pullback;
  }
  return DuplexAction.answer;
}
