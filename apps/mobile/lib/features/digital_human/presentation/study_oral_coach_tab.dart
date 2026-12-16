import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data' show Endian;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fsrs/fsrs.dart' as fsrs;
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:media_kit/media_kit.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../constants/feature_flags.dart';
import '../../authentication/presentation/account_storage.dart';
import '../../authentication/presentation/auth_session.dart';
import '../../daily_review/presentation/daily_review_provider.dart';
import '../../home/presentation/learning_dashboard_provider.dart';
import '../../learner_model/data/oral_line_store.dart';
import '../../learner_model/domain/learner_skill_profile.dart';
import '../../learner_model/domain/oral_line_memory.dart';
import '../../learner_model/presentation/learner_skill_profile_provider.dart';
import '../../membership/domain/oral_explore_entitlements.dart';
import '../../phrases/presentation/phrase_book_provider.dart';
import '../../player/data/pronunciation_providers.dart';
import '../../player/domain/pronunciation_assessment.dart';
import '../../reading/data/reading_gloss.dart';
import '../../reading/data/reading_vocab_lists.dart';
import '../../reading/domain/reading_voice.dart';
import '../../reading/presentation/reading_iplus1_provider.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../shared/data/word_pronunciation_service.dart';
import '../../shared/presentation/coach_overlay_gate.dart';
import '../../shared/presentation/grammar_split_button.dart';
import '../../learn_loop/data/learn_loop_client.dart';
import '../../sync/data/acquire_api_client.dart';
import '../../sync/data/user_assets_service.dart';
import '../../words/presentation/learned_vocabulary_provider.dart';
import '../../words/presentation/word_book_provider.dart';
import '../data/coach_english_voices.dart';
import '../data/companion_voice.dart';
import '../data/digital_human_catalog.dart';
import '../data/live_scene_camera.dart';
import '../data/live_scene_sampler.dart';
import '../data/livekit_oral_client.dart';
import '../data/oral_coach_pipeline_client.dart';
import '../data/scene_word_recognizer.dart';
import '../domain/coach_animation_timeline.dart';
import '../domain/coach_speech_chunks.dart';
import '../domain/coach_explain_style.dart';
import '../domain/face_grid_expression.dart';
import '../domain/learning_scenario.dart';
import '../domain/mia_speech.dart';
import '../domain/free_chat_guidance.dart';
import '../domain/free_chat_topic.dart';
import '../domain/silent_idle_reminder.dart';
import '../domain/oral_round_summary.dart';
import '../domain/oral_expression_diagnosis.dart';
import '../domain/scene_word_label.dart';
import '../domain/tutor_lesson_steps.dart';
import 'coach_explain_style_provider.dart';
import 'coach_explain_style_switch.dart';
import 'digital_human_picker.dart';
import 'widgets/coach_avatar_stage.dart';
import 'widgets/mia_call_stage.dart';
import 'widgets/oral_diagnosis_card.dart';
import 'widgets/oral_session_colors.dart';
import 'widgets/scene_photo_sheet.dart';

final Provider<OralCoachPipelineClient> oralConversationClientProvider =
    Provider<OralCoachPipelineClient>((Ref ref) => OralCoachPipelineClient());

final RegExp _hanChars = RegExp(r'[\u4e00-\u9fff]');

// Keep the 16 kHz PCM contract used by the pronunciation pipeline. Scope the
// speech capture profile to this tab, leaving exam and shadowing mics alone.
class _OralRecorder extends AudioRecorder {
  @override
  Future<Stream<Uint8List>> startStream(RecordConfig config) async {
    try {
      return await super.startStream(
        config.copyWith(
          noiseSuppress: true,
          echoCancel: true,
          autoGain: false,
          androidConfig: const AndroidRecordConfig(
            audioSource: AndroidAudioSource.voiceRecognition,
          ),
        ),
      );
    } catch (_) {
      // Some OEM audio stacks do not expose the recognition source.
      return super.startStream(config);
    }
  }
}

/// Match the companion's 80 ms peak meter before trimming quiet frames.
VoiceQuality oralRecordingQuality(Pcm16MonoAudio audio) {
  final ReadingVoiceLevels levels = ReadingVoiceLevels();
  final ByteData data = ByteData.sublistView(audio.bytes);
  final int frameBytes = max(1, audio.sampleRate * 80 ~/ 1000) * 2;
  for (int start = 0; start + frameBytes <= data.lengthInBytes;
      start += frameBytes) {
    int peak = 0;
    for (int i = start; i < start + frameBytes; i += 2) {
      peak = max(peak, data.getInt16(i, Endian.little).abs());
    }
    levels.add(peak == 0 ? -100 : 20 * log(peak / 32768) / ln10);
  }
  return levels.quality;
}

String? oralVoiceReview({
  required String transcript,
  required VoiceQuality quality,
  required String lastTeacher,
  required bool allowChinese,
  required bool alwaysConfirm,
  bool repeating = false,
}) {
  final text = transcript.trim();
  final chinese = _hanChars.hasMatch(text);
  final canUseChinese = allowChinese ||
      learnerRequestsChineseReply(text) ||
      learnerRequestsEnglishReply(text);
  // Chinese explanations and code switching are normal in bilingual practice.
  // The shared reading policy assumes the pupil answers an English book.
  final bilingual = chinese && canUseChinese;
  final reason = readingVoiceReview(
    transcript: text,
    expectChinese: bilingual,
    quality: quality,
    lastTeacher: repeating ? '' : lastTeacher,
    alwaysConfirm: alwaysConfirm,
  );
  if (reason != null) return reason;
  if (!RegExp('[a-zA-Z一-龥0-9]').hasMatch(text)) return '我听对了吗？';
  if (bilingual && RegExp(r'(?:嗯|啊|呃|然后|那个|就是)[。！…，,.!]*$').hasMatch(text)) {
    return '可能没听完整，请确认';
  }
  if (!repeating && lastTeacher.isNotEmpty) {
    String normalize(String s) =>
        s.toLowerCase().replaceAll(RegExp('[^a-z0-9一-龥]'), '');
    final answer = normalize(text);
    final teacher = normalize(lastTeacher);
    if (answer.length >= (chinese ? 8 : 14) &&
        (teacher == answer || teacher.endsWith(answer))) {
      return '像是老师的回声，请确认';
    }
  }
  return null;
}

/// An unconfirmed draft stays local to this route, outside the chat history.
class OralTranscriptDialog extends StatefulWidget {
  const OralTranscriptDialog({
    required this.transcript,
    required this.reason,
    super.key,
  });

  final String transcript;
  final String reason;

  @override
  State<OralTranscriptDialog> createState() => _OralTranscriptDialogState();
}

class _OralTranscriptDialogState extends State<OralTranscriptDialog> {
  late final _text = TextEditingController(text: widget.transcript);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = OralSessionColors.of(context);
    return PopScope(
      canPop: false,
      child: AlertDialog(
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        backgroundColor: colors.surface,
        titlePadding: const EdgeInsets.fromLTRB(18, 18, 18, 8),
        title: Row(
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: colors.tint,
              child: Icon(Icons.hearing_rounded, color: colors.accent, size: 21),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '确认这句话',
                style: TextStyle(color: colors.ink, fontSize: 18, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        contentPadding: const EdgeInsets.fromLTRB(18, 4, 18, 4),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.reason, style: TextStyle(color: colors.subtle, fontSize: 14)),
            const SizedBox(height: 12),
            TextField(
              controller: _text,
              minLines: 2,
              maxLines: 4,
              style: TextStyle(color: colors.ink, height: 1.4),
              decoration: InputDecoration(
                hintText: '可修改听错的地方',
                filled: true,
                fillColor: colors.canvas,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text('取消', style: TextStyle(color: colors.subtle)),
          ),
          TextButton.icon(
            onPressed: () => Navigator.of(context).pop(''),
            icon: const Icon(Icons.replay_rounded, size: 18),
            label: const Text('重说'),
            style: TextButton.styleFrom(foregroundColor: colors.accent),
          ),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: _text,
            builder: (context, value, child) {
              final line = value.text.trim();
              return FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: OralSessionColors.primary,
                  foregroundColor: Colors.white,
                ),
                onPressed: line.isEmpty ? null : () => Navigator.of(context).pop(line),
                child: const Text('发送'),
              );
            },
          ),
        ],
      ),
    );
  }
}

String preferEnglishCoachReply(
  String raw, {
  required bool allowChinese,
  required String topic,
}) {
  final String text = raw.trim();
  if (allowChinese) {
    return text;
  }
  if (text.isEmpty) {
    return 'What stood out to you most in this video?';
  }
  if (!_hanChars.hasMatch(text)) {
    return text;
  }
  final List<String> englishBits = text
      .split(RegExp(r'[。！？\n]+'))
      .map((String part) => part.trim())
      .where((String part) => part.length >= 8 && !_hanChars.hasMatch(part))
      .toList(growable: false);
  if (englishBits.isNotEmpty) {
    return englishBits.join(' ');
  }
  final String safeTopic = topic.trim().isEmpty ? 'this video' : topic.trim();
  return 'Thanks for sharing about “$safeTopic”. '
      'What happened next in the video, and can you retell it in one sentence?';
}

bool _learnerSeemsStuck(String raw) {
  final String text = raw.trim().toLowerCase();
  if (text.length < 3) {
    return true;
  }
  const List<String> cues = <String>[
    "i don't know",
    'i dont know',
    'no idea',
    'nothing',
    'idk',
    'pass',
    'skip',
    '不知道',
    '不清楚',
    '没想好',
    '没什么',
    '不会',
  ];
  for (final String cue in cues) {
    if (text == cue || text.startsWith('$cue.') || text.startsWith('$cue!')) {
      return true;
    }
  }
  final List<String> words = RegExp(
    r"[A-Za-z']+",
  ).allMatches(text).map((Match m) => m.group(0)!).toList(growable: false);
  return words.length <= 2 && !_hanChars.hasMatch(text);
}

String _guidedCoachFallback({
  required String topic,
  required String excerpt,
  required String learner,
}) {
  final String safeTopic = topic.trim().isEmpty ? 'this video' : topic.trim();
  final String source = excerpt.trim().isNotEmpty ? excerpt : safeTopic;
  final List<String> words = RegExp(r"[A-Za-z][A-Za-z'-]{3,}")
      .allMatches(source)
      .map((Match m) => m.group(0)!)
      .where(
        (String w) => !const <String>{
          'this',
          'that',
          'with',
          'from',
          'have',
          'been',
          'were',
          'what',
          'when',
          'where',
          'which',
          'there',
          'their',
          'about',
          'would',
          'could',
          'should',
        }.contains(w.toLowerCase()),
      )
      .toList(growable: false);
  final String vocab = words.isEmpty
      ? 'detail'
      : words[words.length > 4 ? 4 : words.length - 1];
  if (_learnerSeemsStuck(learner)) {
    return 'No worries — let\'s recall “$safeTopic”. '
        'Try the word “$vocab”, and retell one moment in a full sentence. '
        'What happened around that idea in the video?';
  }
  return 'Nice try. If anything sounded off, reshape it into a clear sentence. '
      'Can you use “$vocab” to explain one part of “$safeTopic”?';
}

class _ChatBubble {
  const _ChatBubble({
    required this.role,
    required this.text,
    this.hint = false,
    this.zh = '',
    this.diagnosis,
  });

  final String role; // user | coach | diagnosis
  final String text;
  final bool hint;
  final String zh;
  final OralExpressionDiagnosis? diagnosis;
}

/// Midoo-style digital-human coach: free talk on the whole video/article theme.
///
/// Not sentence shadowing — that lives in the 跟读 tab.
class StudyOralCoachTab extends ConsumerStatefulWidget {
  const StudyOralCoachTab({
    required this.topicSummary,
    required this.articleExcerpt,
    this.courseTitle = '',
    this.episodeTitle = '',
    this.hasTranscript = false,
    this.episodeId,
    this.initialScenarioId,
    this.initialFreeChatTopic,
    this.standalone = false,
    this.guidedLesson = false,
    this.openSceneMenu = false,
    this.hintEnable = true,
    this.embedded = false,
    this.sessionBudget,
    this.onRoundFinished,
    this.onConfirmedLearnerTurn,
    super.key,
  });

  /// Short theme (course / episode / first-line hint).
  final String topicSummary;

  /// Condensed English from the full transcript / article.
  final String articleExcerpt;
  final String courseTitle;
  final String episodeTitle;
  final bool hasTranscript;
  final String? episodeId;

  /// Prefers a scenario-dialogue task (e.g. restaurant / hotel).
  final String? initialScenarioId;
  final FreeChatTopic? initialFreeChatTopic;

  /// Opened outside the video player (module entry).
  final bool standalone;
  final bool guidedLesson;
  final bool openSceneMenu;

  /// 卡壳脚手架：给参考句式，不替用户开口。
  final bool hintEnable;

  /// Opened as in-player sheet / float (compact chrome).
  final bool embedded;

  /// Overrides this entry's talking time. The default stays 3 minutes; the
  /// episode finish page asks for 5. `null` keeps the in-page default so the
  /// mid-video sheet and free chat are untouched.
  final Duration? sessionBudget;

  /// When set, the round report is handed to the caller instead of being shown
  /// as a dialog inside the chat page. Used by the prep → chat → report flow.
  final ValueChanged<OralRoundSummary>? onRoundFinished;
  final ValueChanged<String>? onConfirmedLearnerTurn;

  @override
  ConsumerState<StudyOralCoachTab> createState() => _StudyOralCoachTabState();
}

class _StudyOralCoachTabState extends ConsumerState<StudyOralCoachTab>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const int _maxRecordingBytes =
      Pcm16MonoAudio.expectedSampleRate * 2 * 60;
  static const Duration _sessionBudget = Duration(minutes: 3);

  /// This entry's talking time: caller override, else [_sessionBudget].
  Duration get _budget => widget.sessionBudget ?? _sessionBudget;
  static const int _questTargetUtterances = 10;

  late final OralCoachPipelineClient _pipelineClient =
      ref.read(oralConversationClientProvider);
  final LiveKitOralClient _liveKit = LiveKitOralClient();
  final List<_ChatBubble> _bubbles = <_ChatBubble>[];
  final Set<int> _showZhIndexes = <int>{};
  final ScrollController _chatScroll = ScrollController();
  PronunciationMicrophone? _microphone;
  final Uint8List _recordingBuffer = Uint8List(_maxRecordingBytes);
  int _recordingBytesWritten = 0;
  StreamSubscription<Uint8List>? _recordingSubscription;
  Timer? _recordingLimitTimer;
  Timer? _sessionTicker;
  late final SilentIdleReminder _idleReminder = SilentIdleReminder(
    isActive: () => mounted && _started && !_podcastPlaying && !_podcastPausedForQuestion,
    canRemind: () => !_openingPending && !_busy && !_recordingActive &&
        !_coachSpeaking && !_holdPressed && !_startingMic &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
        ModalRoute.of(context)?.isCurrent != false,
    onReminder: () {
      if (_freeChat && (!widget.hintEnable || _hintGiven)) return;
      setState(() {
        _status = _freeChat ? _guidance.starter : '慢慢想，准备好后按住麦克风回答；也可以点提示';
      });
    },
  );
  bool _openingPending = false;
  DateTime? _sessionStartedAt;
  Duration _sessionLeft = _sessionBudget;
  OralCoachSession? _session;
  Future<void>? _sessionPreparation;
  Future<bool>? _recordingConnection;
  bool _quotaConsumed = false;
  int? _coachMinutesLeft;
  late final String _historyAccount;
  String? _voicePlaybackLabel;
  int _roundStartBubble = 0;
  int _lastRoundTurns = 0;
  List<String> _lastRoundExpressions = const <String>[];
  bool _duplexLive = false;
  bool _duplexLearnerSpeaking = false;
  bool _duplexAgentSpeaking = false;
  bool _duplexThinking = false;
  bool _coachEncouraging = false;
  Timer? _coachGestureTimer;

  /// 对错反馈状态机：由评分/纠错/复述推出的一次性表情。
  FaceExpression? _coachReaction;
  Timer? _coachReactionTimer;
  /// TTS 文案意图表情（提问/赞许/规律），避免说话全程只有 demo。
  FaceExpression? _speechFaceHint;
  int _cleanTurnStreak = 0;
  bool _lastTurnHadCorrections = false;

  /// 上一轮建议的地道英文；学习者下一轮真的用上了 → aha。
  String _lastSuggestedEn = '';

  void _flashCoachReaction(FaceExpression expr, Duration hold) {
    if (!mounted) return;
    _coachReactionTimer?.cancel();
    setState(() => _coachReaction = expr);
    _coachReactionTimer = Timer(hold, () {
      if (!mounted) return;
      setState(() => _coachReaction = null);
    });
  }

  /// 一轮对话结束后决定表情。判据（先用尽量保守的规则）：
  ///
  /// - 用上了上一轮建议的地道表达 → `aha`（顿悟），优先级最高；
  /// - 无纠错：发音 ≥85 或连对 3 轮 → `praise`（强）；上一轮有错这轮修好了 →
  ///   `correct`（纠正后对）；其余 → `praise`（答对）；
  /// - 有纠错 → `empathy`（温和纠正，不是"骂人"，所以停留最短）。
  void _applyTurnReaction({
    required List<String> corrections,
    required double? pronunciation,
    required String learnerText,
  }) {
    if (!mounted) return;
    final String suggested = _lastSuggestedEn;
    _lastSuggestedEn = '';
    if (suggested.isNotEmpty && _usesSuggestedPhrase(learnerText, suggested)) {
      _cleanTurnStreak += 1;
      _lastTurnHadCorrections = false;
      _flashCoachReaction(FaceExpression.aha, const Duration(milliseconds: 800));
      return;
    }
    final bool clean = corrections.isEmpty;
    if (clean) {
      _cleanTurnStreak += 1;
      final bool strong = (pronunciation ?? 0) >= 85 || _cleanTurnStreak >= 3;
      if (strong) {
        _flashCoachReaction(
            FaceExpression.praise, const Duration(milliseconds: 1200));
      } else if (_lastTurnHadCorrections) {
        _flashCoachReaction(
            FaceExpression.correct, const Duration(milliseconds: 600));
      } else {
        _flashCoachReaction(
            FaceExpression.praise, const Duration(milliseconds: 700));
      }
    } else {
      _cleanTurnStreak = 0;
      _flashCoachReaction(
          FaceExpression.empathy, const Duration(milliseconds: 900));
    }
    _lastTurnHadCorrections = !clean;
  }

  /// 学习者这句话里是否真的出现了建议表达（忽略大小写与标点）。
  bool _usesSuggestedPhrase(String learnerText, String suggested) {
    String norm(String v) => v
        .toLowerCase()
        .replaceAll(RegExp('[^a-z0-9 ]+'), ' ')
        .replaceAll(RegExp(' +'), ' ')
        .trim();
    final String a = norm(learnerText);
    final String b = norm(suggested);
    if (a.isEmpty || b.isEmpty) return false;
    // 少于 3 个词的表达太容易碰巧命中，不认。
    if (b.split(' ').length < 3) return false;
    return a.contains(b);
  }

  Timer? _duplexMeterTimer;
  DateTime? _duplexMeterStartedAt;
  int _duplexSecondsAccrued = 0;
  int? _duplexMinutesLeftToday;

  /// Show atlas frame 8 (thumbs-up / smile) — last night's gesture sheet.
  void _encourageLearner() {
    if (!mounted || !_started) return;
    _coachGestureTimer?.cancel();
    setState(() => _coachEncouraging = true);
    _coachGestureTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _coachEncouraging = false);
    });
  }

  bool _podcastPlaying = false;
  bool _podcastSingleHost = true;
  bool _podcastPausedForQuestion = false;
  int _podcastGeneration = 0;
  int _podcastIndex = 0;
  int _podcastDisplayedThrough = -1;
  Duration _podcastOffset = Duration.zero;
  List<PodcastGuideSegment> _podcastLines = const <PodcastGuideSegment>[];

  String _liveKitStatus = '';
  int _questUtterances = 0;
  final List<double> _roundPronScores = <double>[];
  int _lastDueReviewCount = 0;
  int _lastWrongItemCount = 0;

  String? get _historyKey {
    final String? episodeId = widget.episodeId;
    if (episodeId != null && episodeId.isNotEmpty) {
      return 'oralCoachHistory:${jsonEncode(<String>[_historyAccount, episodeId])}';
    }
    if (!widget.standalone) return null;
    return 'oralCoachStandaloneHistory:${jsonEncode(<String>[_historyAccount, _activeScenario?.id ?? 'freechat', widget.courseTitle, widget.topicSummary, if (_activeScenario?.isFreeChat == true) widget.initialFreeChatTopic?.id ?? 'today'])}';
  }

  bool _historyLoading = true;
  Player? _speechPlayer;
  VoidCallback? _cancelPlayback;
  String? _learningSessionId;
  String? _tutorQaSessionId;
  bool _busy = false;
  bool _recordingActive = false;

  /// True while the finger is down on hold-to-talk (survives async mic start).
  bool _startingMic = false;
  bool _holdPressed = false;
  bool _confirmAll = false;
  bool _awaitingTranscript = false;
  int _oralGeneration = 0;
  String _lastSpoken = '';
  DialogRoute<String>? _reviewRoute;
  final _mia = MiaSpeech();
  bool _started = false;
  String _status = '你可以开始说';
  String? _error;
  String _difficulty = 'B1';
  late final AnimationController _orbPulse;
  bool _orbPulseWanted = false;
  bool _coachSpeaking = false;

  /// Bumped to cancel in-flight coach TTS when the learner barges in.
  int _speakGen = 0;

  /// Local cartoon atlas mouth cues (scheme 2).
  CoachViseme _coachMouth = CoachViseme.closed;
  CoachAnimationTimeline? _mouthTimeline;
  DateTime? _mouthClockStart;

  /// 当前这次朗读的原文。拿到真实音频时长后可据此重建时间轴。
  String? _mouthSpeechText;

  /// 远端音频是否已按真实时长重排过（每条语音只重排一次）。
  bool _mouthRebased = false;
  Timer? _mouthTicker;

  /// Default English. Flip only when the learner asks for Chinese.
  bool _preferChineseReply = false;
  // A retained tab may see a new coach before preferences finish loading.
  final Map<String, String?> _voiceOverrides = <String, String?>{};
  int _voiceRevision = 0;

  /// After content diagnosis: learner must hold-mic and re-say idiomatic EN.
  OralExpressionDiagnosis? _pendingResay;
  bool _pendingDiagnosisSaved = false;

  /// Live camera/photo scene shared with the digital human.
  String _sceneDescription = '';
  String? _sceneImagePath;
  List<SceneWordLabel> _sceneLabels = const <SceneWordLabel>[];
  final Set<String> _sceneSavedWords = <String>{};
  bool _sceneSharing = false;
  bool _liveSceneOn = false;
  bool _historyOpen = false;
  TutorLessonStep? _tutorStep;
  int _tutorShadowIndex = 0;
  int _tutorDialogueTurns = 0;
  final List<int> _tutorStepScores = <int>[];
  final List<String> _tutorCorrections = <String>[];
  String _tutorFocusLine = '';
  String _tutorCoachQuestion = '';
  int? _tutorOverallScore;
  bool _tutorFsrsWritten = false;
  final LiveSceneCamera _liveSceneCamera = LiveSceneCamera();

  bool get _hasTutorMaterial =>
      widget.guidedLesson && widget.articleExcerpt.trim().isNotEmpty;

  bool get _isGuidedTutorLesson =>
      _hasTutorMaterial && !_podcastPausedForQuestion && !_podcastPlaying;

  bool get _isTutorQaMode => _activeScenario?.isTutorQa ?? false;

  String get _holdMicStatus =>
      _isTutorQaMode ? '按住麦克风提问' : '按住麦克风说话';

  String get _readyStatus =>
      _isTutorQaMode ? '按住麦克风继续提问' : '你可以开始说';

  List<String> get _tutorLines => tutorSourceLines(widget.articleExcerpt);
  LiveSceneSampler? _sceneSampler;
  int _cameraRun = 0;
  bool _switchingCamera = false;
  bool _endingCall = false;
  Future<void> _sceneWrites = Future<void>.value();

  /// Pre-generated oral Q&A topics from the episode transcript.
  List<String> _talkTopics = const <String>[];
  int _topicCursor = 0;

  List<LearningScenario> _scenarios = LearningScenario.seeds;
  LearningScenario? _activeScenario;

  @override
  void initState() {
    super.initState();
    _sessionLeft = _budget;
    // Do not `.repeat()` until speaking/listening — idle atlas is still, and a
    // forever ticker rebuilt the 3×3 sprite every frame (jank).
    _orbPulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
    WidgetsBinding.instance.addObserver(this);
    unawaited(MiaDictionary.warm());
    final factory = ref.read(pronunciationMicrophoneFactoryProvider);
    _microphone = factory == RecordPronunciationMicrophone.new
        ? RecordPronunciationMicrophone(recorder: _OralRecorder())
        : factory();
    _talkTopics = _localHeuristicTalkTopics();
    _activeScenario = _resolveScenario(
      widget.initialScenarioId,
      LearningScenario.seeds,
      preferVideo: !widget.standalone && widget.hasTranscript,
    );
    if (_activeScenario?.isFreeChat == true) {
      final FreeChatTopic topic = widget.initialFreeChatTopic ?? FreeChatTopic.choices.first;
      _talkTopics = <String>[topic.question, ...topic.followUps];
    }
    _historyAccount = ref.read(authSessionProvider).email.trim().toLowerCase();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_bootstrapScenariosAndStart());
    });
  }

  LearningScenario? _resolveScenario(
    String? preferredId,
    List<LearningScenario> pool, {
    required bool preferVideo,
  }) {
    if (pool.isEmpty) return null;
    final String want = (preferredId ?? '').trim();
    if (want == 'freechat') {
      final FreeChatTopic topic = widget.initialFreeChatTopic ?? FreeChatTopic.choices.first;
      return LearningScenario(id: 'freechat', title: topic.title,
        goal: '围绕${topic.title}自然聊天，一次只问一个问题',
        prompt: topic.conversationPrompt);
    }
    if (want.isNotEmpty) {
      for (final LearningScenario item in pool) {
        if (item.id == want) return item;
      }
      // Remote task lists do not carry our local seeds (e.g. `episode_story`);
      // keep the requested scenario instead of silently swapping the topic.
      for (final LearningScenario item in LearningScenario.seeds) {
        if (item.id == want) return item;
      }
    }
    if (preferVideo) {
      for (final LearningScenario item in pool) {
        if (item.isVideoGrounded) return item;
      }
    }
    final List<LearningScenario> nonVideo = pool
        .where((LearningScenario item) => !item.isVideoGrounded)
        .toList();
    if (nonVideo.isEmpty) return pool.first;
    return _pickScenarioForLevel(nonVideo);
  }

  Future<void> _refreshScenarios() async {
    try {
      final List<LearningScenario> remote = await ref
          .read(acquireApiClientProvider)
          .fetchLearningTasks();
      if (mounted && remote.isNotEmpty) {
        setState(() {
          _scenarios = remote;
          if (_started || _activeScenario?.isFreeChat == true) return;
          _activeScenario = _resolveScenario(
            _activeScenario?.id ?? widget.initialScenarioId,
            remote,
            preferVideo: !widget.standalone && widget.hasTranscript,
          );
        });
      }
    } catch (_) {}
  }

  Future<void> _bootstrapScenariosAndStart() async {
    // A chosen topic is local. The scenario picker can fill in later.
    if (_activeScenario?.isFreeChat == true) {
      unawaited(_refreshScenarios());
    } else {
      await _refreshScenarios();
    }
    if (!mounted) return;
    final DigitalHumanPersona persona = ref
        .read(learningSettingsProvider)
        .selectedDigitalHuman;
    await _loadVoiceFor(persona);
    if (mounted && widget.standalone) {
      await _maybeShowColdStartQuest();
    }
    if (mounted) await _restoreHistoryAndStart();
    if (mounted && widget.openSceneMenu) await _openSceneCapture();
  }

  Future<void> _maybeShowColdStartQuest() async {
    // Guided material lessons and empty standalone (need material first)
    // do not use the free-chat scenario quest.
    if (_isGuidedTutorLesson) return;
    if (widget.standalone && widget.articleExcerpt.trim().isEmpty) return;
    if (_scenarios.isEmpty) return;
    final LearningScenario? picked =
        await showModalBottomSheet<LearningScenario>(
          context: context,
          backgroundColor: const Color(0xFF1B1530),
          isScrollControlled: true,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          ),
          builder: (BuildContext context) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Text(
                      '3 分钟开口挑战',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      '选 1 个情景，开口 $_questTargetUtterances 句即可完成本日目标。',
                      style: TextStyle(color: Colors.white70, fontSize: 13),
                    ),
                    const SizedBox(height: 14),
                    for (final LearningScenario scenario in _scenarios.take(6))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: const BorderSide(color: Colors.white24),
                          ),
                          tileColor: Colors.white.withValues(alpha: 0.06),
                          title: Text(
                            scenario.title,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          subtitle: Text(
                            scenario.goal,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white60,
                              fontSize: 12,
                            ),
                          ),
                          trailing: Text(
                            scenario.difficulty,
                            style: const TextStyle(color: Colors.white54),
                          ),
                          onTap: () => Navigator.pop(context, scenario),
                        ),
                      ),
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text(
                        '跳过，稍后选',
                        style: TextStyle(color: Colors.white54),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
    if (picked != null && mounted) {
      setState(() {
        _activeScenario = picked;
        _difficulty = picked.difficulty;
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _oralGeneration++;
    _speakGen++;
    _holdPressed = false;
    _mia.stop();
    _mouthTicker?.cancel();
    _coachGestureTimer?.cancel();
    _coachReactionTimer?.cancel();
    _duplexMeterTimer?.cancel();
    _idleReminder.cancel();
    _cameraRun++;
    _sceneSampler?.stop();
    if (_liveSceneOn && _session != null) _clearLiveContext();
    unawaited(_liveSceneCamera.stop());
    _cancelPlayback?.call();
    unawaited(_speechPlayer?.stop());
    _liveKit.onSpeakingChanged = null;
    unawaited(_liveKit.disconnect());
    _orbPulse.dispose();
    _sessionTicker?.cancel();
    _chatScroll.dispose();
    unawaited(_releaseMic());
    super.dispose();
  }

  /// Soft breath pulse only while the coach is actively speaking/listening.
  void _syncOrbPulse({required bool active}) {
    if (active) {
      if (!_orbPulse.isAnimating) {
        _orbPulse.repeat(reverse: true);
      }
      return;
    }
    if (_orbPulse.isAnimating) {
      _orbPulse.stop();
      _orbPulse.value = 0;
    }
  }

  /// Drive open/wide/rounded mouth beats while speaking (~5 fps GIF).
  void _beginDigitalMouth(String text, {Duration? estimated}) {
    final String speak = text.trim();
    if (speak.isEmpty) return;
    final Duration dur =
        estimated ??
        Duration(milliseconds: (speak.length * 55).clamp(800, 12000));
    _lastSpoken = speak;
    _mia.prepare(speak);
    _mia.duration(dur);
    _mia.position(const Duration(milliseconds: 1));
    _mouthTimeline = CoachAnimationTimeline.estimate(speak, dur);
    _mouthSpeechText = speak;
    _mouthRebased = false;
    _mouthClockStart = DateTime.now();
    _mouthTicker?.cancel();
    final FaceExpression? hint =
        _coachReaction == null ? speakingFaceHint(speak) : null;
    setState(() {
      _coachMouth = CoachViseme.open;
      _speechFaceHint = hint;
    });
    // 120ms 一拍：够读出口型，又少拖整页 coach setState。
    _mouthTicker = Timer.periodic(const Duration(milliseconds: 120), (_) {
      if (!mounted || _mouthTimeline == null || _mouthClockStart == null) {
        return;
      }
      final CoachViseme next = _mouthTimeline!.mouthAt(
        DateTime.now().difference(_mouthClockStart!),
        playing: true,
      );
      // 词尾的短闭口是断句的自然 cue，照原样给出去；端上再做 100ms 最短停留。
      if (next != _coachMouth) {
        setState(() => _coachMouth = next);
      }
    });
  }

  /// 远端 TTS 拿到真实音频时长后重排一次时间轴。
  ///
  /// 按 55ms/字估出来的总时长和真实音频经常差 20–40%，轴一长就会整体跑偏；
  /// 有真实时长时直接用它做总长，再配合播放位置纠偏，误差就只剩词内相位。
  void _rebaseDigitalMouthToDuration(Duration audioDuration) {
    final String? text = _mouthSpeechText;
    if (text == null || audioDuration <= Duration.zero || _mouthRebased) {
      return;
    }
    _mouthRebased = true;
    _mia.duration(audioDuration);
    _mouthTimeline = CoachAnimationTimeline.estimate(text, audioDuration);
    _mouthClockStart = DateTime.now();
  }

  void _endDigitalMouth() {
    _mia.stop();
    _mouthTicker?.cancel();
    _mouthTicker = null;
    _mouthTimeline = null;
    _mouthClockStart = null;
    _mouthSpeechText = null;
    _mouthRebased = false;
    if (!mounted) {
      _coachMouth = CoachViseme.closed;
      _speechFaceHint = null;
      return;
    }
    setState(() {
      _coachMouth = CoachViseme.closed;
      _speechFaceHint = null;
    });
  }

  Future<void> _restoreHistoryAndStart() async {
    final String? key = _historyKey;
    if (key != null) {
      try {
        await _historyWrite;
        final String? raw = await SharedPreferencesAsync().getString(key);
        if (!mounted) return;
        if (raw != null) {
          final List<dynamic> rows = jsonDecode(raw) as List<dynamic>;
          _bubbles.addAll(
            rows.whereType<Map<String, dynamic>>().map((
              Map<String, dynamic> row,
            ) {
              OralExpressionDiagnosis? diagnosis;
              final Object? rawDiag = row['diagnosis'];
              if (rawDiag is Map) {
                diagnosis = OralExpressionDiagnosis.fromJson(
                  Map<String, dynamic>.from(rawDiag),
                );
              }
              return _ChatBubble(
                role: row['role'] as String? ?? 'coach',
                text: row['text'] as String? ?? '',
                hint: row['hint'] == true,
                zh: row['zh'] as String? ?? '',
                diagnosis: diagnosis,
              );
            }),
          );
        }
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() => _historyLoading = false);
    _startTopicConversation();
  }

  Future<void> _historyWrite = Future<void>.value();

  void _saveHistory() {
    final String? key = _historyKey;
    if (key == null) return;
    final String snapshot = jsonEncode(
      _bubbles
          .skip(_bubbles.length > 80 ? _bubbles.length - 80 : 0)
          .map(
            (_ChatBubble bubble) => <String, Object?>{
              'role': bubble.role,
              'text': bubble.text,
              'hint': bubble.hint,
              'zh': bubble.zh,
              if (bubble.diagnosis != null)
                'diagnosis': bubble.diagnosis!.toJson(),
            },
          )
          .toList(),
    );
    _historyWrite = _historyWrite.then((_) async {
      try {
        await SharedPreferencesAsync().setString(key, snapshot);
      } catch (_) {}
    });
  }

  String _openingCoachPrompt(String coachName) {
    final LearningScenario? scenario = _activeScenario;
    if (scenario?.isFreeChat == true) {
      final FreeChatTopic topic = widget.initialFreeChatTopic ?? FreeChatTopic.choices.first;
      return topic.question;
    }
    final LearnerSkillProfile profile = ref.read(learnerSkillProfileProvider);
    final SkillEstimate speaking = profile.recommendationEstimate(
      LearnerSkill.speaking,
    );
    final OralLineStore lineStore = OralLineStore(
      ref.read(studyAccountProvider),
    );
    final Set<String> used = lineStore.usedKeys();
    final List<String> frontier = ref
        .read(wordBookProvider)
        .where((entry) => entry.isDue)
        .map((entry) => entry.word)
        .where((String word) => word.trim().isNotEmpty)
        .take(2)
        .toList();

    if (scenario != null && !scenario.isVideoGrounded) {
      final OralScenarioPick pick = OralScenarioPick(
        id: scenario.id,
        title: scenario.title,
        goal: scenario.goal,
        prompt: scenario.prompt,
        difficulty: scenario.difficulty,
      );
      final String opening = buildOralOpening(
        coachName: coachName,
        scenario: pick,
        skill: speaking,
        frontierChunks: frontier,
        usedLineKeys: used,
      );
      unawaited(lineStore.remember(oralLineKey(pick)));
      unawaited(lineStore.remember(opening.trim().toLowerCase()));
      return _frameOpening(opening);
    }
    final String firstTopic = _talkTopics.isNotEmpty
        ? _talkTopics.first
        : (scenario?.prompt.isNotEmpty == true
              ? scenario!.prompt
              : 'What happened in the video?');
    final bool lowBand =
        learnerBandIndex(speaking.band) <= learnerBandIndex('A2');
    final bool zh = ref.read(coachExplainStyleProvider).speaksChinese;
    final String opening = zh
        ? '我是$coachName。我们练「$_topicLabel」。我用中文讲，你用英文回答。第一问：$firstTopic'
        : (lowBand
            ? 'Hi, I\'m $coachName. Short question about “$_topicLabel”: $firstTopic '
                'Stay near ${speaking.band}.'
            : 'Hi, I\'m $coachName! I already read the subtitles for “$_topicLabel” '
                'and prepared ${_talkTopics.isEmpty ? 'some' : '${_talkTopics.length}'} '
                'oral practice questions. '
                'I\'ll correct grammar as we go. First: $firstTopic '
                'Stay near ${speaking.band}.');
    unawaited(lineStore.remember(opening.trim().toLowerCase()));
    return opening;
  }

  String _frameOpening(String opening) {
    if (!ref.read(coachExplainStyleProvider).speaksChinese) return opening;
    return '我用中文讲，你用英文回答。$opening';
  }

  LearningScenario _pickScenarioForLevel(List<LearningScenario> pool) {
    final LearnerSkillProfile profile = ref.read(learnerSkillProfileProvider);
    final OralLineStore lineStore = OralLineStore(
      ref.read(studyAccountProvider),
    );
    final Set<String> used = lineStore.usedKeys();
    final List<OralScenarioPick> filtered = filterOralScenarios(
      pool: <OralScenarioPick>[
        for (final LearningScenario item in pool)
          OralScenarioPick(
            id: item.id,
            title: item.title,
            goal: item.goal,
            prompt: item.prompt,
            difficulty: item.difficulty,
          ),
      ],
      profile: profile,
      usedLineKeys: used,
    );
    if (filtered.isEmpty) return pool.first;
    final OralScenarioPick top = filtered.first;
    return pool.firstWhere(
      (LearningScenario item) => item.id == top.id,
      orElse: () => pool.first,
    );
  }

  List<String> _localHeuristicTalkTopics() {
    final String excerpt = widget.articleExcerpt.trim();
    final String topic = _topicLabel;
    if (excerpt.isEmpty && !widget.hasTranscript) {
      return const <String>[
        'How was your day?',
        'What do you enjoy doing in your free time?',
        'What are your plans for this weekend?',
      ];
    }
    if (excerpt.isEmpty) {
      return <String>[
        'What is the main idea of “$topic”?',
        'Can you retell one moment from the video in a full sentence?',
        'Which word from the video do you want to practice?',
        'What happened first, and what happened next?',
      ];
    }
    final List<String> sentences = excerpt
        .split(RegExp(r'(?<=[.!?])\s+|\n+'))
        .map((String s) => s.trim())
        .where((String s) => RegExp('[A-Za-z]').hasMatch(s) && s.length >= 12)
        .toList(growable: false);
    final List<String> topics = <String>[];
    for (int i = 0; i < sentences.length && topics.length < 6; i += 1) {
      final String clip = sentences[i].length <= 100
          ? sentences[i]
          : '${sentences[i].substring(0, 97)}…';
      if (i % 3 == 0) {
        topics.add('In the video, what happens here: $clip?');
      } else if (i % 3 == 1) {
        topics.add('Can you retell this part in your own words: $clip?');
      } else {
        topics.add('Why is this moment important: $clip?');
      }
    }
    topics.addAll(<String>[
      'What is the main idea of “$topic”?',
      'Which key vocabulary from the video can you use in a sentence?',
      'Try past tense: what happened first in the video?',
    ]);
    final Set<String> seen = <String>{};
    return topics
        .map((String t) => t.trim())
        .where((String t) => t.isNotEmpty && seen.add(t.toLowerCase()))
        .take(8)
        .toList(growable: false);
  }

  String get _topicLabel {
    final String summary = widget.topicSummary.trim();
    if (summary.isNotEmpty) {
      return summary;
    }
    final String episode = widget.episodeTitle.trim();
    if (episode.isNotEmpty) {
      return episode;
    }
    final String course = widget.courseTitle.trim();
    if (course.isNotEmpty) {
      return course;
    }
    return '本集视频主题';
  }

  OralCoachVideoContext _videoContext({LearningSettingsState? settings}) {
    final LearningSettingsState resolved =
        settings ?? ref.read(learningSettingsProvider);
    final DigitalHumanPersona persona = resolved.selectedDigitalHuman;
    final LearningScenario? scenario = _activeScenario;
    return OralCoachVideoContext(
      courseTitle: widget.courseTitle,
      episodeTitle: widget.episodeTitle,
      topicSummary: scenario != null && scenario.isTutorQa
          ? 'AI tutor voice Q&A'
          : (scenario != null && scenario.isFreeChat
                ? 'Free casual English chat: ${scenario.title}'
                : (scenario != null && !scenario.isVideoGrounded
                      ? scenario.title
                      : _topicLabel)),
      articleExcerpt: scenario != null && scenario.isOpenChat
          ? ''
          : widget.articleExcerpt,
      talkTopics: _talkTopics,
      difficulty: scenario?.difficulty ?? _difficulty,
      digitalHumanId: persona.id,
      ttsVoice: _coachVoice(persona),
      replyLanguage: _preferChineseReply ? 'zh' : 'en',
      explainStyle: ref.read(coachExplainStyleProvider).storageValue,
      scenarioTaskId: scenario?.id ?? '',
      scenarioTitle: scenario?.title ?? '',
      scenarioGoal: scenario?.goal ?? '',
      scenarioPrompt: scenario?.isFreeChat == true
          ? _freeChatTopic.conversationPrompt
          : scenario?.prompt ?? '',
      sceneDescription: _sceneDescription,
      hintEnable: widget.hintEnable,
    );
  }

  bool get _freeChat => _activeScenario?.isFreeChat == true &&
      !_isGuidedTutorLesson && !_podcastPausedForQuestion && !_podcastPlaying;
  FreeChatTopic get _freeChatTopic =>
      widget.initialFreeChatTopic ?? FreeChatTopic.choices.first;
  FreeChatGuidance get _guidance {
    final _ChatBubble? previous = _bubbles.skip(_roundStartBubble).where(
      (_ChatBubble entry) => entry.role == 'coach' && !entry.hint,
    ).lastOrNull;
    return FreeChatGuidance(
      topic: _freeChatTopic,
      previous: previous?.text ?? _freeChatTopic.question,
      chinese: _preferChineseReply,
    );
  }

  bool _hintGiven = false;

  void _giveFreeChatHint(LearningSettingsState settings) {
    final String hint = _guidance.hint(more: _hintGiven);
    _idleReminder.cancel();
    setState(() {
      _hintGiven = true;
      _busy = false;
      _status = '可以先说一个词';
      if (_bubbles.lastOrNull?.text != hint) {
        _bubbles.add(_ChatBubble(role: 'coach', text: hint, hint: true));
      }
    });
    _scrollChatToEnd();
    unawaited(_speakCoach(hint, settings));
  }

  Future<void> _requestStuckHint() async {
    if (!widget.hintEnable || _busy || _recordingActive) return;
    final LearningSettingsState settings = ref.read(learningSettingsProvider);
    if (_freeChat) {
      if (!_started || _coachSpeaking || _openingPending || _holdPressed) return;
      _giveFreeChatHint(settings);
      return;
    }
    setState(() {
      _busy = true;
      _status = '正在准备参考提示…';
    });
    try {
      await _ensurePipelineSession(settings);
      final OralCoachSession? session = _session;
      if (!mounted || session == null) {
        _clearBusy('点麦克风继续说');
        return;
      }
      final DigitalHumanPersona persona = settings.selectedDigitalHuman;
      final OralCoachTurnResult turn = await _pipelineClient.requestHint(
        session: session,
        digitalHumanId: persona.id,
        ttsVoice: _coachVoice(persona),
        replyLanguage: _preferChineseReply ? 'zh' : 'en',
        textOnly: true,
      );
      if (!mounted) return;
      final List<String> hints = turn.scaffoldHints
          .map((String s) => s.trim())
          .where((String s) => s.isNotEmpty)
          .take(3)
          .toList(growable: false);
      String reference = turn.referenceAnswer.trim();
      if (reference.isEmpty) {
        final String focus = _tutorFocusLine.trim().isNotEmpty
            ? _tutorFocusLine.trim()
            : widget.topicSummary.trim();
        reference = focus;
      }
      final String coach = preferEnglishCoachReply(
        turn.coachText.trim().isNotEmpty
            ? turn.coachText.trim()
            : "No worries — here's a scaffold. Try one short sentence yourself.",
        allowChinese: _preferChineseReply,
        topic: _topicLabel,
      );
      setState(() {
        _busy = false;
        _status = '先看提示，再按住麦克风试说';
        if (coach.isNotEmpty) {
          _bubbles.add(_ChatBubble(role: 'coach', text: coach, hint: true));
        }
        for (final String hint in hints) {
          _bubbles.add(
            _ChatBubble(role: 'coach', text: '提示：$hint', hint: true),
          );
        }
        if (reference.isNotEmpty) {
          _bubbles.add(
            _ChatBubble(
              role: 'coach',
              text: '参考句（请自己说）：$reference',
              hint: true,
            ),
          );
        }
      });
      _scrollChatToEnd();
      if (coach.isNotEmpty) {
        unawaited(_speakCoach(coach, settings));
      }
    } catch (error) {
      if (!mounted) return;
      // Offline / API fail: still give a local scaffold from current focus.
      final String focus = _tutorFocusLine.trim().isNotEmpty
          ? _tutorFocusLine.trim()
          : (widget.articleExcerpt
                .trim()
                .split('\n')
                .firstWhere(
                  (String s) => s.trim().isNotEmpty,
                  orElse: () => widget.topicSummary,
                ));
      setState(() {
        _busy = false;
        _status = '本地提示已就绪';
        _bubbles.add(
          const _ChatBubble(
            role: 'coach',
            text: '卡壳很正常。先用提示开口，不要背整段。',
            hint: true,
          ),
        );
        if (focus.trim().isNotEmpty) {
          _bubbles.add(
            _ChatBubble(
              role: 'coach',
              text: '参考句（请自己说）：${focus.trim()}',
              hint: true,
            ),
          );
        }
      });
      _scrollChatToEnd();
    }
  }

  Future<void> _releaseMic() async {
    _recordingLimitTimer?.cancel();
    await _recordingSubscription?.cancel();
    _recordingSubscription = null;
    try {
      await _microphone?.stop();
    } catch (_) {}
    try {
      await _microphone?.dispose();
    } catch (_) {}
    _microphone = null;
  }

  String _pretty(Object error) {
    return error
        .toString()
        .replaceFirst(RegExp(r'^Bad state:\s*'), '')
        .replaceFirst(RegExp(r'^Exception:\s*'), '');
  }

  // Both digital-human modes need an actual transcript. Avatar selection
  // controls presentation and must never replace a recording with a placeholder.
  bool _usesVoicePipeline(LearningSettingsState settings) =>
      settings.wantsDigitalHumanAvatar &&
      settings.oralCoachPipelineUrl.trim().isNotEmpty;

  Future<void> _ensurePipelineSession(LearningSettingsState settings) async {
    final String base = OralCoachPipelineClient.normalizeBaseUrl(
      settings.oralCoachPipelineUrl,
    );
    if (_session?.baseUrl == base) return;
    _session = null;
    final Future<void> preparation = _sessionPreparation ??=
        _createPipelineSession(settings, _sessionStartedAt);
    try {
      await preparation;
    } finally {
      if (identical(_sessionPreparation, preparation))
        _sessionPreparation = null;
    }
  }

  Future<void> _consumeCoachQuotaIfNeeded() async {
    if (_quotaConsumed || !ref.read(authSessionProvider).isLoggedIn) {
      return;
    }
    _quotaConsumed = true;
    try {
      final int left = await ref
          .read(userAssetsServiceProvider)
          .consumeCoachMinutes(minutes: 1, reason: 'oral_coach_session');
      if (!mounted) {
        return;
      }
      setState(() => _coachMinutesLeft = left);
    } catch (_) {
      // Trial/quota may be exhausted — still allow local TTS fallback.
      if (mounted) {
        setState(() => _coachMinutesLeft = 0);
      }
    }
  }

  Future<bool> _duplexQuotaAllowsConnect() async {
    if (!ref.read(authSessionProvider).isLoggedIn) return true;
    try {
      final OralExploreSnapshot snap = await ref.read(
        oralExploreSnapshotProvider.future,
      );
      _duplexMinutesLeftToday = snap.duplexRemaining;
      if (snap.duplexExhausted) {
        if (mounted) {
          setState(() {
            _status = '今日全双工时长已用完，可按住麦克风继续半双工';
            _liveKitStatus = '全双工日配额已用尽';
          });
        }
        return false;
      }
      return true;
    } catch (_) {
      return true;
    }
  }

  void _startDuplexMeter() {
    _duplexMeterTimer?.cancel();
    _duplexMeterStartedAt = DateTime.now();
    _duplexSecondsAccrued = 0;
    _duplexMeterTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      unawaited(_tickDuplexMeter());
    });
  }

  Future<void> _tickDuplexMeter({bool flush = false}) async {
    if (!_duplexLive || !ref.read(authSessionProvider).isLoggedIn) return;
    final DateTime? started = _duplexMeterStartedAt;
    if (started == null) return;
    final int elapsed = DateTime.now().difference(started).inSeconds;
    final int wholeMinutes = elapsed ~/ 60;
    final int already = _duplexSecondsAccrued ~/ 60;
    int due = wholeMinutes - already;
    if (flush) {
      // Charge a partial minute on hang-up if any time was used.
      final int remSeconds = elapsed - already * 60;
      if (remSeconds > 0) due = max(due, 1);
    }
    if (due <= 0) return;
    try {
      final int left = await ref
          .read(userAssetsServiceProvider)
          .consumeDuplexMinutes(minutes: due);
      _duplexSecondsAccrued = wholeMinutes * 60;
      if (!mounted) return;
      setState(() {
        _duplexMinutesLeftToday = left;
        if (left <= 3) {
          _status = '全双工剩余约 $left 分钟';
        }
      });
      if (left <= 0) {
        await _stopDuplexForQuota();
      }
    } catch (_) {
      await _stopDuplexForQuota();
    }
  }

  Future<void> _stopDuplexForQuota() async {
    _duplexMeterTimer?.cancel();
    _duplexMeterTimer = null;
    _duplexMeterStartedAt = null;
    if (!_duplexLive) return;
    await _liveKit.disconnect();
    if (!mounted) return;
    setState(() {
      _duplexLive = false;
      _duplexMinutesLeftToday = 0;
      _status = '今日全双工已用尽，可按住麦克风继续';
      _liveKitStatus = '全双工日配额已用尽';
    });
  }

  Future<void> _stopDuplexMeter({bool flush = true}) async {
    _duplexMeterTimer?.cancel();
    _duplexMeterTimer = null;
    if (flush) {
      await _tickDuplexMeter(flush: true);
    }
    _duplexMeterStartedAt = null;
  }

  Future<void> _createPipelineSession(
    LearningSettingsState settings,
    DateTime? startedAt,
  ) async {
    final OralCoachSession session = await _pipelineClient.createSession(
      rawBaseUrl: settings.oralCoachPipelineUrl,
      context: _videoContext(settings: settings),
      latencyBudget: const Duration(seconds: 8),
    );
    if (!mounted || !_started || startedAt != _sessionStartedAt) return;
    _session = session;
    _difficulty = session.difficulty;
  }

  String _coachVoice(DigitalHumanPersona persona) =>
      coachPreviewVoice(persona, _voiceOverrides[persona.id]);

  Future<void> _loadVoiceFor(DigitalHumanPersona persona) async {
    final int revision = ++_voiceRevision;
    String? selected;
    try {
      selected = await readCoachVoicePreference(
        SharedPreferencesAsync(),
        persona,
      );
    } catch (_) {
      // Use the default voice when preferences are unavailable.
    }
    if (mounted &&
        ref.read(learningSettingsProvider).selectedDigitalHuman.id ==
            persona.id) {
      if (revision != _voiceRevision) return;
      setState(() => _voiceOverrides[persona.id] = selected);
    }
  }

  Future<void> _chooseCoach() async {
    if (_busy || _recordingActive || _coachSpeaking) return;
    final DigitalHumanPersona? chosen =
        await showModalBottomSheet<DigitalHumanPersona>(
          context: context,
          isScrollControlled: true,
          showDragHandle: true,
          builder: (BuildContext sheetContext) => SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
              child: DigitalHumanPicker(
                onSelect: (DigitalHumanPersona persona) =>
                    Navigator.pop(sheetContext, persona),
              ),
            ),
          ),
        );
    if (!mounted ||
        chosen == null ||
        _busy ||
        _recordingActive ||
        _coachSpeaking) {
      return;
    }
    if (ref.read(learningSettingsProvider).selectedDigitalHuman.id ==
        chosen.id) {
      return;
    }
    setState(() {
      _busy = true;
      _voicePlaybackLabel = null;
    });
    try {
      ref.read(learningSettingsProvider.notifier).setDigitalHumanId(chosen.id);
      await _loadVoiceFor(chosen);
      final OralCoachSession? session = _session;
      if (mounted && session != null) {
        await _pipelineClient.updateContext(
          session: session,
          context: _videoContext(),
        );
      }
    } catch (_) {
      // Each submitted turn also passes the selected persona and voice.
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _chooseEnglishVoice() async {
    if (_busy || _recordingActive || _holdPressed) return;
    if (_coachSpeaking) await _interruptCoachSpeech();
    if (!mounted) return;
    final DigitalHumanPersona persona = ref
        .read(learningSettingsProvider)
        .selectedDigitalHuman;
    final String? chosen = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (BuildContext sheetContext) => SafeArea(
        child: FractionallySizedBox(
          heightFactor: 0.72,
          child: Column(
            children: <Widget>[
              Text('陪练音色', style: Theme.of(sheetContext).textTheme.titleLarge),
              Expanded(
                child: ListView(
                  children: <Widget>[
                    ListTile(
                      leading: const Icon(Icons.restore_rounded),
                      title: const Text('使用教练推荐音色'),
                      subtitle: Text(persona.voiceLabel),
                      selected: _voiceOverrides[persona.id] == null,
                      onTap: () => Navigator.pop(sheetContext, ''),
                    ),
                    for (final CoachEnglishVoice voice in coachVoicesForPersona(
                      persona,
                    ))
                      ListTile(
                        selected: voice.id == _voiceOverrides[persona.id],
                        title: Text(voice.name),
                        subtitle: Text(voice.description),
                        onTap: () => Navigator.pop(sheetContext, voice.id),
                        trailing: IconButton(
                          tooltip: '试听 ${voice.name}',
                          icon: const Icon(Icons.play_circle_outline),
                          onPressed: () =>
                              unawaited(_previewEnglishVoice(voice)),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    // The preview may still be waiting on its URL after closing the sheet.
    if (_coachSpeaking) await _interruptCoachSpeech();
    if (!mounted || chosen == null ||
        ref.read(learningSettingsProvider).selectedDigitalHuman.id != persona.id) {
      return;
    }
    setState(() {
      _voiceRevision++;
      _voiceOverrides[persona.id] = chosen.isEmpty ? null : chosen;
      _voicePlaybackLabel = null;
    });
    try {
      await SharedPreferencesAsync().setString(
        coachVoicePreferenceKey(persona),
        chosen,
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('已切换音色，但保存偏好失败。')));
      }
    }
  }

  Future<void> _previewEnglishVoice(CoachEnglishVoice voice) async {
    if (_coachSpeaking || _busy || _recordingActive) return;
    final int gen = ++_speakGen;
    setState(() => _coachSpeaking = true);
    try {
      final LearningSettingsState settings = ref.read(learningSettingsProvider);
      final String previewText = isBilingualCoachVoice(voice.id)
          ? '很好，我们慢一点再说一遍。 Nice try! Let’s say it again, a little more slowly.'
          : 'Nice try! Let’s say it again, a little more slowly.';
      final String? url = await _pipelineClient.synthesizeSpeech(
        rawBaseUrl: settings.oralCoachPipelineUrl,
        text: previewText,
        language: isBilingualCoachVoice(voice.id) ? 'zh' : 'en',
        digitalHumanId: settings.selectedDigitalHuman.id,
        ttsVoice: voice.id,
      );
      if (!mounted || gen != _speakGen) return;
      if (url == null ||
          !await _playRemoteTts(url, gen: gen, sourceText: previewText)) {
        throw StateError('无试听音频');
      }
    } catch (_) {
      if (mounted && gen == _speakGen) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('暂时无法试听，请稍后重试。')));
      }
    } finally {
      if (mounted && gen == _speakGen) {
        setState(() => _coachSpeaking = false);
      }
    }
  }

  Future<bool> _playRemoteTts(
    String url, {
    required int gen,
    Duration startAt = Duration.zero,
    String sourceText = '',
    bool lastClip = true,
  }) async {
    if (!mounted || gen != _speakGen) return false;
    final Player player = Player();
    _speechPlayer = player;
    bool started = false;
    final ready = Completer<void>();
    StreamSubscription<bool>? playingSub;
    // 兜底清理：catch/finally 分支不保证走到 await posSub.cancel()。
    final List<StreamSubscription<Duration>> posSubs =
        <StreamSubscription<Duration>>[];
    final Completer<bool> ended = Completer<bool>();
    StreamSubscription<bool>? completedSub;
    StreamSubscription<String>? errorSub;
    void finish(bool completed) {
      if (!ended.isCompleted) ended.complete(completed);
    }
    void cancel() {
      if (!ready.isCompleted) ready.complete();
      finish(false);
    }
    _cancelPlayback = cancel;
    try {
      // Fail fast on dead coach cache URLs (historically 404 → ~45s silence).
      errorSub = player.stream.error.listen((String _) {
        if (!ready.isCompleted) ready.complete();
        finish(false);
      });
      playingSub = player.stream.playing.listen((
        bool value,
      ) {
        if (value) { started = true; if (!ready.isCompleted) ready.complete(); }
      });
      completedSub = player.stream.completed.listen(
        (bool value) {
          if (value && started) finish(true);
        },
        onDone: () => finish(false),
        onError: (Object _) => finish(false),
      );
      await player.open(Media(url), play: startAt == Duration.zero).timeout(const Duration(seconds: 8));
      if (startAt != Duration.zero) {
        if (!mounted || gen != _speakGen) {
          await playingSub.cancel();
          return false;
        }
        await player.seek(startAt);
        await player.play();
      }
      // If nothing starts within a few seconds, treat as broken URL.
      if (!started) {
        await ready.future.timeout(const Duration(seconds: 3), onTimeout: () {});
      }
      if (!mounted || !started || gen != _speakGen) {
        await playingSub.cancel();
        return false;
      }
      // 真实音频已经出声：用真实时长重排一次口型轴，再按播放位置持续纠偏。
      // 这是"音素级对齐"的可用替代——只有整体相位，但对 3 档口型已经够用。
      _beginDigitalMouth(sourceText);
      final Uint8List? envelope = ref.read(companionVoiceProvider).envelopeFor(url);
      if (envelope != null) _mia.envelope(envelope);
      _rebaseDigitalMouthToDuration(player.state.duration);
      _mia.position(player.state.position);
      posSubs.add(player.stream.duration.listen((duration) {
        if (mounted && gen == _speakGen) _rebaseDigitalMouthToDuration(duration);
      }));
      final StreamSubscription<Duration> posSub = player.stream.position.listen((
        Duration pos,
      ) {
        if (!mounted || gen != _speakGen) return;
        _mia.position(pos);
        // A pause or buffering event is not EOS. Some Android decoders only
        // report reaching the full duration, without a completed event.
        final Duration duration = player.state.duration;
        if (duration > Duration.zero && pos >= duration) finish(true);
        final CoachAnimationTimeline? tl = _mouthTimeline;
        final DateTime? clock = _mouthClockStart;
        if (tl == null || clock == null || pos <= Duration.zero) {
          return;
        }
        final int elapsed = DateTime.now().difference(clock).inMilliseconds;
        if (elapsed < 200) {
          return;
        }
        tl.resync(actualMs: pos.inMilliseconds, elapsedMs: elapsed);
      });
      posSubs.add(posSub);
      final bool ok = await ended.future.timeout(
        const Duration(minutes: 2),
        onTimeout: () => false,
      );
      if (!ok || !mounted || gen != _speakGen) return false;
      if (lastClip) await Future<void>.delayed(teacherPlaybackGrace);
      return mounted && gen == _speakGen;
    } catch (_) {
      return false;
    } finally {
      if (_cancelPlayback == cancel) _cancelPlayback = null;
      await completedSub?.cancel();
      await errorSub?.cancel();
      await playingSub?.cancel();
      for (final StreamSubscription<Duration> sub in posSubs) {
        await sub.cancel();
      }
      if (identical(_speechPlayer, player)) {
        if (gen == _speakGen && _mouthTimeline != null) _endDigitalMouth();
        _speechPlayer = null;
      }
      try {
        await player.dispose();
      } catch (_) {}
    }
  }

  Future<void> _openArticlePodcast() async {
    if (_podcastPlaying) {
      await _pauseArticlePodcast();
      return;
    }
    if (_podcastIndex < _podcastLines.length) {
      await _playArticlePodcast();
      return;
    }
    final bool? single = await showModalBottomSheet<bool>(
      context: context,
      builder: (BuildContext sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              leading: const Icon(Icons.record_voice_over_outlined),
              title: const Text('单人口播'),
              subtitle: const Text('一位主持从头讲到尾，适合跟听'),
              onTap: () => Navigator.pop(sheetContext, true),
            ),
            ListTile(
              leading: const Icon(Icons.people_outline),
              title: const Text('双人口播'),
              subtitle: const Text('两位主持轮流讲解同一段材料'),
              onTap: () => Navigator.pop(sheetContext, false),
            ),
          ],
        ),
      ),
    );
    if (!mounted || single == null) return;
    if (_podcastSingleHost != single) {
      _podcastLines = const <PodcastGuideSegment>[];
      _podcastOffset = Duration.zero;
      _podcastIndex = 0;
      _podcastDisplayedThrough = -1;
      _podcastSingleHost = single;
    }
    await _playArticlePodcast();
  }

  Future<void> _playArticlePodcast() async {
    if (_podcastPlaying || _busy || _recordingActive) return;
    if (!_started) {
      setState(() {
        _started = true;
        _roundStartBubble = _bubbles.length;
        _lastRoundTurns = 0;
        _lastRoundExpressions = const <String>[];
        _questUtterances = 0;
        _roundPronScores.clear();
        _error = null;
      });
      _armSessionClock();
      unawaited(_consumeCoachQuotaIfNeeded());
    }
    final int generation = ++_podcastGeneration;
    setState(() {
      _podcastPlaying = true;
      _podcastPausedForQuestion = false;
      _duplexLive = false;
      _status = _podcastLines.isEmpty ? '正在生成口播稿…' : '口播播放中…';
    });
    _idleReminder.cancel();
    await _liveKit.disconnect();
    await _interruptCoachSpeech();
    if (!mounted || generation != _podcastGeneration) return;

    final LearningSettingsState settings = ref.read(learningSettingsProvider);
    try {
      if (_podcastLines.isEmpty) {
        final String excerpt = widget.articleExcerpt.trim();
        List<PodcastGuideSegment> generated = const <PodcastGuideSegment>[];
        try {
          generated = await ref
              .read(acquireApiClientProvider)
              .generatePodcastScript(
                excerpt.length > 6000 ? excerpt.substring(0, 6000) : excerpt,
                singleHost: _podcastSingleHost,
              );
        } catch (_) {}
        if (!mounted || generation != _podcastGeneration) return;
        _podcastLines = generated.isNotEmpty
            ? generated
            : <PodcastGuideSegment>[
                for (final String passage in tutorSourceLines(excerpt).take(5))
                  PodcastGuideSegment(text: passage),
              ];
        // Show full script immediately so learners can follow along.
        setState(() {});
      }
      if (_podcastIndex == _podcastLines.length) {
        _podcastIndex = 0;
        _podcastDisplayedThrough = -1;
      }
      setState(() => _status = '口播播放中 · 可对照右侧/下方稿件');
      while (mounted &&
          generation == _podcastGeneration &&
          _podcastIndex < _podcastLines.length) {
        final PodcastGuideSegment segment = _podcastLines[_podcastIndex];
        final String text = segment.text;
        final bool host = _podcastIndex.isEven;
        final DigitalHumanPersona persona = settings.selectedDigitalHuman;
        if (_podcastIndex > _podcastDisplayedThrough) {
          setState(() {
            _bubbles.add(
              _ChatBubble(
                role: 'coach',
                text:
                    '${_podcastSingleHost ? persona.displayName : (host ? '主持人' : '嘉宾')} · $text',
              ),
            );
            _podcastDisplayedThrough = _podcastIndex;
          });
          _scrollChatToEnd();
        } else {
          setState(() {});
        }
        final ({String url, String provider})? result =
            await _pipelineClient.synthesizeSpeechWithProvider(
          rawBaseUrl: settings.oralCoachPipelineUrl,
          text: text,
          digitalHumanId: settings.selectedDigitalHuman.id,
          ttsVoice: _podcastSingleHost
              ? _coachVoice(persona)
              : (host ? 'en-US-AriaNeural' : 'en-US-GuyNeural'),
        );
        if (!mounted || generation != _podcastGeneration) return;
        if (result == null) throw StateError('播客音频暂不可用');
        final bool played = await _playRemoteTts(
          result.url,
          gen: ++_speakGen,
          startAt: _podcastOffset,
          sourceText: text,
        );
        if (!mounted || generation != _podcastGeneration) return;
        if (!played) throw StateError('播客音频暂不可用');
        // Continuous 口播: never pause for learner turns.
        setState(() {
          _podcastIndex++;
          _podcastOffset = Duration.zero;
        });
      }
      if (mounted && generation == _podcastGeneration) {
        setState(() => _status = '口播已播完');
      }
    } catch (_) {
      if (mounted && generation == _podcastGeneration) {
        setState(() => _status = '口播音频暂不可用，可从当前段重试');
      }
    } finally {
      if (mounted &&
          generation == _podcastGeneration &&
          !_podcastPausedForQuestion) {
        setState(() => _podcastPlaying = false);
      }
    }
  }

  Future<void> _pauseArticlePodcast({bool forQuestion = false}) async {
    if (!_podcastPlaying) return;
    _podcastOffset = _speechPlayer?.state.position ?? _podcastOffset;
    _podcastGeneration++;
    setState(() {
      _podcastPlaying = false;
      _podcastPausedForQuestion = forQuestion;
      _status = '已暂停口播';
    });
    await _interruptCoachSpeech();
  }

  void _resumeArticlePodcast() {
    if (!mounted || _holdPressed || _recordingActive || _busy) return;
    if (_podcastPausedForQuestion) {
      _podcastPausedForQuestion = false;
    }
    unawaited(_playArticlePodcast());
  }

  Future<void> _interruptCoachSpeech() async {
    _speakGen++;
    _endDigitalMouth();
    _cancelPlayback?.call();
    final Player? player = _speechPlayer;
    _speechPlayer = null;
    try {
      await player?.stop();
    } catch (_) {}
    try {
      await player?.dispose();
    } catch (_) {}
    if (mounted && _coachSpeaking) {
      setState(() => _coachSpeaking = false);
    }
  }

  Future<void> _speakCoach(
    String text,
    LearningSettingsState settings, {
    bool splitReply = false,
  }) async {
    final speak = text.trim();
    if (!mounted ||
        !_started ||
        speak.isEmpty ||
        _holdPressed ||
        _recordingActive) {
      return;
    }
    final current = ref.read(learningSettingsProvider);
    final persona = current.selectedDigitalHuman;
    final speaker = _coachVoice(persona);
    final String voiceName =
        coachVoices
            .where((CoachEnglishVoice voice) => voice.id == speaker)
            .firstOrNull
            ?.name ??
        persona.voiceLabel;
    final gen = ++_speakGen;
    setState(() {
      _coachSpeaking = true;
      _voicePlaybackLabel = '正在准备老师语音…';
    });
    try {
      final CompanionVoice voice = ref.read(companionVoiceProvider);
      bool valid() =>
          mounted &&
          _started &&
          gen == _speakGen &&
          !_recordingActive &&
          !_holdPressed &&
          ref.read(learningSettingsProvider).selectedDigitalHuman.id ==
              persona.id &&
          _coachVoice(persona) == speaker;
      final bool completed = await playCoachSpeech(
        speak,
        splitReply: splitReply,
        current: valid,
        resolve: (String line) =>
            voice.resolve(current, line, selected: speaker),
        play: (String line, String url, bool last) {
          setState(() => _voicePlaybackLabel = voiceName);
          return _playRemoteTts(
            url,
            gen: gen,
            sourceText: line,
            lastClip: last,
          );
        },
      );
      if (!completed && valid()) throw StateError('Voice playback failed');
    } catch (_) {
      if (!mounted || !_started || gen != _speakGen) return;
      setState(() => _voicePlaybackLabel = '所选音色暂不可用，点消息喇叭重试');
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: const Text('老师语音暂时无法播放'),
          action: SnackBarAction(label: '重试', onPressed: () {
            if (!mounted || gen != _speakGen || !_started || _busy) return;
            final latest = ref.read(learningSettingsProvider);
            if (latest.selectedDigitalHuman.id == persona.id) {
              unawaited(_speakCoach(speak, latest));
            }
          }),
        ),
      );
    } finally {
      if (gen == _speakGen && _mouthTimeline != null) {
        _endDigitalMouth();
      }
      if (mounted && gen == _speakGen) {
        setState(() => _coachSpeaking = false);
        if (_freeChat) {
          if (!_hintGiven && !_openingPending) _scheduleIdlePrompt();
        } else {
          _encourageLearner();
        }
      }
    }
  }

  Future<void> _askPreparedTopic(int index) async {
    if (_busy ||
        _recordingActive ||
        _coachSpeaking ||
        index < 0 ||
        index >= _talkTopics.length) {
      return;
    }
    final LearningSettingsState settings = ref.read(learningSettingsProvider);
    final String question = _talkTopics[index];
    setState(() {
      _topicCursor = index;
      _hintGiven = false;
      _busy = true;
      _bubbles.add(_ChatBubble(role: 'coach', text: question));
      _status = '请围绕这个话题回答';
    });
    _scrollChatToEnd();
    try {
      await _speakCoach(question, settings);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _status = '你可以开始说';
        });
      }
    }
  }

  void _startTopicConversation() {
    if (_busy || _historyLoading || _started) return;
    final LearningSettingsState settings = ref.read(learningSettingsProvider);
    _preferChineseReply = ref.read(coachExplainStyleProvider).speaksChinese;
    if (_isGuidedTutorLesson &&
        !_podcastPausedForQuestion &&
        !_podcastPlaying) {
      setState(() {
        _started = true;
        _roundStartBubble = _bubbles.length;
        _lastRoundTurns = 0;
        _lastRoundExpressions = const <String>[];
        _questUtterances = 0;
        _roundPronScores.clear();
        _error = null;
        _tutorStep = TutorLessonStep.intro;
        _tutorShadowIndex = 0;
        _tutorDialogueTurns = 0;
        _tutorStepScores.clear();
        _tutorCorrections.clear();
        _tutorFocusLine = '';
        _tutorCoachQuestion = '';
        _tutorOverallScore = null;
        _tutorFsrsWritten = false;
        _status = '六步外教课 · 开场';
      });
      _armSessionClock();
      _idleReminder.reset();
      _scrollChatToEnd();
      unawaited(_consumeCoachQuotaIfNeeded());
      if (_usesVoicePipeline(settings)) {
        unawaited(_ensurePipelineSession(settings).catchError((Object _) {}));
      }
      unawaited(_runTutorStep());
      return;
    }
    setState(() {
      _started = true;
      _roundStartBubble = _bubbles.length;
      _lastRoundTurns = 0;
      _lastRoundExpressions = const <String>[];
      _questUtterances = 0;
      _roundPronScores.clear();
      _error = null;
      // Digital-human oral coach is half-duplex hold-to-talk only (no open-mic).
      _status = _podcastPausedForQuestion || _podcastPlaying
          ? _holdMicStatus
          : '正在连接伴学开场…';
    });
    _armSessionClock();
    _idleReminder.reset();
    _hintGiven = false;
    _openingPending = !_podcastPausedForQuestion && !_podcastPlaying;
    _scrollChatToEnd();
    unawaited(_consumeCoachQuotaIfNeeded());
    if (_usesVoicePipeline(settings)) {
      unawaited(_ensurePipelineSession(settings).catchError((Object _) {}));
    }
    // Prefer simplex: never auto-join LiveKit full-duplex for this tab.
    if (_duplexLive || _liveKit.room != null) {
      unawaited(_stopDuplexMeter(flush: true));
      unawaited(_liveKit.disconnect());
      _duplexLive = false;
    }
    if (_podcastPausedForQuestion || _podcastPlaying) {
      return;
    }
    unawaited(_deliverFreechatOpening(settings));
  }

  /// Prefer ECS tutor/ask (DeepTutor when configured) so freechat is not the
  /// same local template every time; fall back to [_openingCoachPrompt].
  Future<void> _deliverFreechatOpening(LearningSettingsState settings) async {
    final DateTime? startedAt = _sessionStartedAt;
    final String coachName = settings.selectedDigitalHuman.displayName;
    String opening = _openingCoachPrompt(coachName);
    final bool loggedIn = ref.read(authSessionProvider).isLoggedIn;
    // A chosen topic already supplies a real opening question: no generic
    // tutor request, welcome boilerplate, or network wait before speaking.
    if (loggedIn && _activeScenario?.isFreeChat != true) {
      try {
        final Map<String, dynamic> res = await LearnLoopClient(
          apiBaseUrl: settings.resolvedCloudApiBaseUrl,
          authToken: ref.read(authSessionProvider).accessToken,
        ).askTutor(
          message:
              '请为数字人口语陪练写一句新鲜开场（中英夹杂均可）。 '
              '点名教练 $coachName，邀请学员按住麦克风开口，并给一个具体小问题。 '
              '不要每次都用同一句 Hi / Let’s practise English together 套话。',
          materialId: _activeScenario?.id ?? 'freechat',
          materialType: 'oral_coach',
          withTts: false,
        );
        final String reply = '${res['reply'] ?? ''}'.trim();
        if (reply.isNotEmpty) {
          opening = reply;
        }
      } catch (_) {
        // Keep local template.
      }
    }
    if (!mounted || !_started || startedAt != _sessionStartedAt) return;
    setState(() {
      _bubbles.add(_ChatBubble(role: 'coach', text: opening));
      _status = _holdMicStatus;
    });
    _scrollChatToEnd();
    try {
      await _speakCoach(opening, settings);
    } finally {
      if (mounted && startedAt == _sessionStartedAt) {
        _openingPending = false;
        _scheduleIdlePrompt();
      }
    }
  }

  Map<String, dynamic> _liveKitContextPayload() {
    final LearningScenario? scenario = _activeScenario;
    final String email = ref.read(authSessionProvider).email.trim();
    return <String, dynamic>{
      'task_id':
          scenario?.id ?? (widget.hasTranscript ? 'video_line' : 'freechat'),
      'scenario_title': scenario?.title ?? '',
      'scenario_prompt': scenario?.prompt ?? '',
      'current_english': widget.articleExcerpt.isNotEmpty
          ? widget.articleExcerpt
          : widget.topicSummary,
      'excerpt': widget.articleExcerpt,
      'course_title': widget.courseTitle,
      'difficulty': _difficulty,
      if (email.isNotEmpty) 'user_email': email,
    };
  }

  Future<void> _ensureLiveKitDuplex(
    LearningSettingsState settings, {
    String? openingToSpeak,
  }) async {
    // Product policy: digital-human sessions stay press-and-hold simplex.
    // Keep this method for optional re-enable behind the feature flag.
    if (!digitalHumanFullDuplexEnabled) {
      if (_duplexLive || _liveKit.room != null) {
        await _stopDuplexMeter(flush: true);
        await _liveKit.disconnect();
        if (mounted) {
          setState(() {
            _duplexLive = false;
            _duplexLearnerSpeaking = false;
            _duplexAgentSpeaking = false;
            _duplexThinking = false;
            _status = _holdMicStatus;
            _liveKitStatus = '';
          });
        }
      }
      if (openingToSpeak != null && openingToSpeak.trim().isNotEmpty) {
        unawaited(_speakCoach(openingToSpeak, settings));
      }
      return;
    }
    if (!await _duplexQuotaAllowsConnect()) {
      if (openingToSpeak != null && openingToSpeak.trim().isNotEmpty) {
        unawaited(_speakCoach(openingToSpeak, settings));
      }
      return;
    }
    _liveKit
      ..onSpeakingChanged = (bool learner, bool agent) {
        if (!mounted) return;
        setState(() {
          _duplexLearnerSpeaking = learner;
          _duplexAgentSpeaking = agent;
          if (agent || learner) _duplexThinking = false;
        });
      }
      ..onUnavailable = () {
        if (!mounted || !_duplexLive) return;
        unawaited(_stopDuplexMeter(flush: true));
        setState(() {
          _duplexLive = false;
          _liveKitStatus = '语音连接已中断';
          _duplexThinking = false;
          _status = '实时语音暂无回应，请按住麦克风继续';
        });
        unawaited(_liveKit.disconnect());
      }
      ..onUserText = (String text) {
        if (!mounted) return;
        setState(() {
          _bubbles.add(_ChatBubble(role: 'user', text: text));
          _status = '外教正在回答…';
          _duplexThinking = true;
        });
        _encourageLearner();
        _scrollChatToEnd();
      }
      ..onStatus = (String status) {
        if (!mounted) return;
        setState(() {
          _liveKitStatus = status;
          if (_duplexLive) _status = status;
        });
      }
      ..onScore = (Map<String, dynamic> score) {
        unawaited(_onLiveKitScore(score));
      }
      ..onAgentText = (String text) {
        if (!mounted || text.trim().isEmpty) return;
        setState(() {
          _bubbles.add(_ChatBubble(role: 'coach', text: text.trim()));
          _status = '外教实时回复中';
          _duplexThinking = false;
        });
        _scrollChatToEnd();
      };
    try {
      await _liveKit.connect(
        api: ref.read(acquireApiClientProvider),
        preferredUrl: settings.liveKitUrl,
        enableMicrophone: true,
        context: _liveKitContextPayload(),
      );
      if (!mounted) return;
      // Room join alone is not enough — without the GPU oral agent, duplex
      // would mute hold-to-talk and leave the learner unable to converse.
      final bool agentPresent = await _liveKit.awaitAgentReady(
        _liveKitContextPayload(),
      );
      if (!mounted) return;
      if (!agentPresent) {
        await _liveKit.disconnect();
        if (!mounted) return;
        setState(() {
          _duplexLive = false;
          _liveKitStatus = '外教语音服务未就绪';
          _status = '全双工暂不可用，请按住麦克风说话';
        });
        if (openingToSpeak != null && openingToSpeak.trim().isNotEmpty) {
          unawaited(_speakCoach(openingToSpeak, settings));
        }
        return;
      }
      setState(() {
        _duplexLive = true;
        _status = _duplexMinutesLeftToday == null
            ? '全双工已接通 · 直接说，可打断外教'
            : '全双工已接通 · 今日还可约 $_duplexMinutesLeftToday 分钟';
      });
      _startDuplexMeter();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _duplexLive = false;
        _liveKitStatus = '$error';
        _status = '全双工暂不可用，请按住麦克风说话';
      });
      if (openingToSpeak != null && openingToSpeak.trim().isNotEmpty) {
        unawaited(_speakCoach(openingToSpeak, settings));
      }
    }
  }

  Future<void> _onLiveKitScore(Map<String, dynamic> score) async {
    if (!mounted) return;
    final Object? pron = score['pronunciation'];
    double? overall;
    if (pron is Map && pron['overall'] is num) {
      overall = (pron['overall'] as num).toDouble();
    }
    final String transcript = '${score['transcript'] ?? score['text'] ?? ''}'
        .trim();
    if (transcript.isEmpty && overall == null) return;
    ref.read(learningActivityProvider.notifier).recordOralTurn();
    setState(() {
      _questUtterances += 1;
      if (overall != null) _roundPronScores.add(overall);
      if (transcript.isNotEmpty) {
        _bubbles.add(_ChatBubble(role: 'user', text: transcript));
      }
      if (overall != null && overall < 0.7) {
        _bubbles.add(
          _ChatBubble(
            role: 'coach',
            text:
                'Pronunciation tip: aim a bit clearer (${(overall * 100).round()}%). Try that line once more.',
            hint: true,
          ),
        );
      }
      _status =
          '今日目标 $_questUtterances/$_questTargetUtterances${_questUtterances >= _questTargetUtterances ? ' · 已达成' : ''}';
    });
    _scrollChatToEnd();
    if (transcript.isEmpty || !ref.read(authSessionProvider).isLoggedIn) {
      return;
    }
    try {
      final AcquireApiClient api = ref.read(acquireApiClientProvider);
      String? sid = _learningSessionId;
      if (sid == null || sid.isEmpty) {
        sid = await api.startLearningSession(
          taskId: _activeScenario?.id ?? 'livekit-oral',
          courseTitle: widget.courseTitle,
          currentEnglish: widget.articleExcerpt.isNotEmpty
              ? widget.articleExcerpt
              : widget.topicSummary,
        );
        _learningSessionId = sid;
      }
      await api.appendLearningTurn(
        sessionId: sid,
        role: 'user',
        text: transcript,
        machineTranscript: transcript,
        scores: <String, dynamic>{
          if (overall != null) 'overall': overall,
          'source': 'livekit',
        },
      );
      if (overall != null && overall < 0.85 && transcript.length >= 8) {
        await api.saveReviewExpression(
          expression: transcript,
          sourceQuote: transcript,
        );
      }
    } catch (_) {}
  }

  void _scheduleIdlePrompt() {
    // Only changes a status label; never creates or speaks a coach bubble.
    _idleReminder.schedule();
  }

  Future<void> _applyScenario(LearningScenario scenario) async {
    if (_busy || _coachSpeaking || _openingPending || _recordingActive || _holdPressed) return;
    if (_liveSceneOn || _switchingCamera) {
      await _stopLiveSceneShare();
      if (!mounted || _busy || _recordingActive || _holdPressed) return;
    }
    if (widget.standalone) _saveHistory();
    _idleReminder.cancel();
    setState(() {
      _activeScenario = scenario;
      // Never reuse the previous scene's turn history or wait for a PATCH
      // before showing the new opening. Start the new session in parallel.
      _session = null;
      _sessionPreparation = null;
      _difficulty = scenario.difficulty;
      _learningSessionId = null;
      _talkTopics = scenario.isTutorQa
          ? <String>[
              'Ask about a word you saw today.',
              'Ask how to say something in English.',
              'Ask for a short grammar tip.',
              'Ask for one example sentence you can shadow.',
            ]
          : (scenario.isFreeChat
                ? <String>[
                    (widget.initialFreeChatTopic ?? FreeChatTopic.choices.first).question,
                    ...(widget.initialFreeChatTopic ?? FreeChatTopic.choices.first).followUps,
                  ]
                : (scenario.isVideoGrounded
                      ? _localHeuristicTalkTopics()
                      : <String>[
                          scenario.prompt,
                          'Can you add one more detail to that?',
                          'Please ask me a follow-up question in this scene.',
                        ]));
      _topicCursor = 0;
      _bubbles.clear();
      _historyOpen = false;
      _lastRoundTurns = 0;
      _lastRoundExpressions = const <String>[];
      _pendingResay = null;
      _showZhIndexes.clear();
      _historyLoading = widget.standalone;
      _started = false;
      _tutorQaSessionId = null;
      _sessionTicker?.cancel();
      _sessionStartedAt = null;
      _error = null;
      _status = '已切换场景：${scenario.title}';
    });
    if (!widget.standalone) _saveHistory();
    if (!mounted) return;
    if (widget.standalone) {
      await _restoreHistoryAndStart();
    } else {
      _startTopicConversation();
    }
  }

  void _armSessionClock() {
    _lastSpoken = '';
    _sessionStartedAt = DateTime.now();
    _sessionLeft = _budget;
    _sessionTicker?.cancel();
    _sessionTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _sessionStartedAt == null) {
        return;
      }
      final Duration elapsed = DateTime.now().difference(_sessionStartedAt!);
      final Duration left = _budget - elapsed;
      final Duration next = left.isNegative ? Duration.zero : left;
      setState(() {
        _sessionLeft = next;
      });
      if (next == Duration.zero) {
        _sessionTicker?.cancel();
        unawaited(_hangUp());
      }
    });
  }

  Widget _voiceReviewSwitch() {
    if (_duplexLive || !_usesVoicePipeline(ref.read(learningSettingsProvider))) {
      return const SizedBox.shrink();
    }
    final colors = OralSessionColors.of(context);
    return IconButton(
      key: const ValueKey('oral-confirm-all'),
      tooltip: _confirmAll ? '已逐句确认，点此恢复自动判断' : '嘈杂环境，逐句确认',
      isSelected: _confirmAll,
      style: IconButton.styleFrom(
        fixedSize: const Size.square(48),
        foregroundColor: _confirmAll ? colors.accent : colors.subtle,
        backgroundColor: _confirmAll ? colors.tint : colors.surface,
        side: BorderSide(color: _confirmAll ? colors.accent : colors.line),
      ),
      icon: const Icon(Icons.hearing_rounded),
      selectedIcon: const Icon(Icons.fact_check_rounded),
      onPressed: _busy || _recordingActive || _holdPressed
          ? null
          : () => setState(() {
              _confirmAll = !_confirmAll;
              _status = _confirmAll ? '逐句确认已开，转写后由你发送' : '松开麦克风后自动发送';
            }),
    );
  }

  Future<String?> _reviewTranscript(String text, String reason) async {
    final route = DialogRoute<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => OralTranscriptDialog(transcript: text, reason: reason),
    );
    _reviewRoute = route;
    try {
      return await Navigator.of(context).push(route);
    } finally {
      if (identical(_reviewRoute, route)) _reviewRoute = null;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive && _liveSceneOn) {
      unawaited(_stopLiveSceneShare());
    }
    if (state == AppLifecycleState.hidden || state == AppLifecycleState.paused) {
      if (_liveSceneOn || _switchingCamera) unawaited(_stopLiveSceneShare());
      if (_holdPressed || _recordingActive || (_awaitingTranscript && _reviewRoute == null)) {
        unawaited(_cancelHold());
      }
    }
  }

  Future<void> _cancelHold({String notice = '录音已取消，未发送'}) async {
    _holdPressed = false;
    final active = _recordingActive;
    if (!active && !_awaitingTranscript) return;
    _oralGeneration++;
    _recordingLimitTimer?.cancel();
    final sub = _recordingSubscription;
    _recordingSubscription = null;
    _recordingActive = false;
    _awaitingTranscript = false;
    if (mounted) {
      setState(() {
        _busy = active || sub != null;
        _status = notice;
      });
    }
    if (active || sub != null) {
      try {
        await sub?.cancel();
        await _microphone?.cancel();
      } catch (_) {
        // An OS interruption may have already stopped the recorder.
      }
      _recordingBytesWritten = 0;
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _startRecording() async {
    if (_recordingActive || _busy) {
      return;
    }
    if (_podcastPlaying) await _pauseArticlePodcast(forQuestion: true);
    if (_coachSpeaking) {
      await _interruptCoachSpeech();
    }
    if (_liveKit.room != null) {
      // Clear any leftover LiveKit room before HTTP hold-to-talk.
      await _liveKit.disconnect();
      if (!mounted) return;
      _duplexLive = false;
    }
    if (!mounted || !_holdPressed) return;
    if (!_started) {
      _startTopicConversation();
      if (!_started) {
        return;
      }
    }
    final PronunciationMicrophone? microphone = _microphone;
    if (microphone == null) {
      setState(() => _error = '麦克风不可用');
      return;
    }
    setState(() {
      _error = null;
      _status = '正在听你说…';
    });
    final settings = ref.read(learningSettingsProvider);
    // Reuse this exact attempt on release, including a failure. The next
    // recording can reconnect, without waiting for two timeouts per turn.
    _recordingConnection = _usesVoicePipeline(settings)
        ? _ensurePipelineSession(settings).then<bool>(
            (_) => true,
            onError: (Object _) => false,
          )
        : null;
    try {
      final int generation = ++_oralGeneration;
      _recordingBuffer.fillRange(0, _recordingBytesWritten, 0);
      _recordingBytesWritten = 0;
      final bool allowed = await microphone.requestPermission();
      if (!mounted || !_holdPressed) {
        return;
      }
      if (!allowed) {
        setState(() => _error = '需要麦克风权限');
        return;
      }
      final Stream<Uint8List> stream = await microphone.start();
      if (!mounted || !_holdPressed) {
        await microphone.cancel();
        return;
      }
      setState(() => _recordingActive = true);
      _recordingSubscription = stream.listen(
        (Uint8List chunk) {
          if (generation != _oralGeneration) return;
          final int remaining = _maxRecordingBytes - _recordingBytesWritten;
          if (remaining <= 0) {
            unawaited(_cancelHold(notice: '录音太长，请分句重说'));
            return;
          }
          final int n = min(remaining, chunk.length);
          _recordingBuffer.setRange(
            _recordingBytesWritten,
            _recordingBytesWritten + n,
            chunk,
          );
          _recordingBytesWritten += n;
        },
        onError: (_) {
          if (mounted && generation == _oralGeneration) {
            unawaited(_cancelHold(notice: '录音中断，请重说'));
          }
        },
        onDone: () {
          if (mounted && _recordingActive && generation == _oralGeneration) {
            unawaited(_cancelHold(notice: '录音中断，请重说'));
          }
        },
      );
      _recordingLimitTimer = Timer(
        const Duration(seconds: 45),
        () => unawaited(_cancelHold(notice: '已到 45 秒，请分句重说')),
      );
    } catch (_) {
      if (mounted) {
        setState(() {
          _recordingActive = false;
          _error = '无法启动录音';
        });
      }
    }
  }

  Future<void> _stopRecordingAndSend() async {
    if (!_recordingActive) {
      return;
    }
    final int generation = _oralGeneration;
    final startedAt = _sessionStartedAt;
    bool current() =>
        mounted && generation == _oralGeneration && startedAt == _sessionStartedAt;
    _recordingLimitTimer?.cancel();
    if (!_freeChat) _scheduleIdlePrompt();
    setState(() {
      _recordingActive = false;
      _busy = true;
      _awaitingTranscript = true;
      _status = '正在转写…';
    });
    try {
      await _microphone?.stop();
      if (!current()) return;
      await _recordingSubscription?.cancel();
      if (!current()) return;
      _recordingSubscription = null;
      final raw = Pcm16MonoAudio(
        bytes: _recordingBuffer.sublist(0, _recordingBytesWritten & ~1),
        sampleRate: Pcm16MonoAudio.expectedSampleRate,
      );
      _recordingBytesWritten = 0;
      final audio = raw.trimLeadingSilence().trimTrailingSilence();
      if (!audio.hasSpeechEnergy) {
        _clearBusy('没听清，请再说一次');
        return;
      }
      final quality = oralRecordingQuality(raw);
      final settings = ref.read(learningSettingsProvider);
      if (!_usesVoicePipeline(settings)) {
        _clearBusy('语音服务未连接，录音未发送');
        return;
      }
      await _runPipelineFreeTalk(
        settings: settings,
        wav: audio.toWav(),
        quality: quality,
        generation: generation,
      );
    } catch (_) {
      if (!current()) return;
      if (_recordingSubscription != null) {
        await _cancelHold(notice: '录音中断，请重说');
        return;
      }
      // Never retry /turn after a draft failure: it auto-confirms the audio.
      // An expired session or late confirm must not affect the next turn.
      _session = null;
      _sessionPreparation = null;
      _clearBusy(_awaitingTranscript
          ? '暂时无法转写，未发送。请重说'
          : '暂时没能收到回复，请重试');
    } finally {
      if (current()) _awaitingTranscript = false;
    }
  }

  void _updateReplyLanguageFromLearner(String transcript) {
    if (learnerRequestsChineseReply(transcript)) {
      _preferChineseReply = true;
      unawaited(
        ref
            .read(coachExplainStyleProvider.notifier)
            .setStyle(CoachExplainStyle.zhTeacher),
      );
      return;
    }
    if (learnerRequestsEnglishReply(transcript)) {
      _preferChineseReply = false;
      unawaited(
        ref
            .read(coachExplainStyleProvider.notifier)
            .setStyle(CoachExplainStyle.enTeacher),
      );
    }
  }

  void _clearBusy(String status) {
    if (!mounted) return;
    setState(() {
      _busy = false;
      _status = status;
    });
  }

  Future<void> _runPipelineFreeTalk({
    required LearningSettingsState settings,
    required Uint8List wav,
    required VoiceQuality quality,
    required int generation,
  }) async {
    final bool connected = await _recordingConnection ?? false;
    if (!mounted || !_started || generation != _oralGeneration) return;
    if (!connected) {
      _clearBusy('暂时无法转写，录音未发送。请重说');
      return;
    }
    final session = _session;
    final LearningSettingsState configured = ref.read(learningSettingsProvider);
    if (session == null || !_usesVoicePipeline(configured) ||
        session.baseUrl != OralCoachPipelineClient.normalizeBaseUrl(
          configured.oralCoachPipelineUrl,
        )) {
      _clearBusy('连接失败，请重说');
      return;
    }
    bool current() => mounted && _started &&
        generation == _oralGeneration && identical(_session, session);
    final pending = _pendingResay;
    // A one-shot /turn writes teacher and learner history before we can
    // inspect the transcript. Use its two underlying operations separately.
    final draft = await _pipelineClient.createAudioDraft(
      session: session,
      wav: wav,
    );
    if (!current()) return;
    final raw = draft.transcript.trim();
    if (raw.isEmpty || raw == '(empty)') {
      _clearBusy('没听清，请再说一次');
      return;
    }
    final reason = oralVoiceReview(
      transcript: raw,
      quality: quality,
      lastTeacher: _lastSpoken,
      allowChinese: _preferChineseReply || _isTutorQaMode || _isGuidedTutorLesson,
      alwaysConfirm: _confirmAll,
      repeating: pending != null || _tutorStep == TutorLessonStep.shadow,
    );
    if (!_confirmAll && reason?.contains('回声') == true) {
      _clearBusy('听到了老师的回声，请再说一次');
      return;
    }
    final confirmed = _confirmAll && reason != null
        ? await _reviewTranscript(raw, reason)
        : raw;
    if (!current()) return;
    if (confirmed == null || confirmed.isEmpty) {
      _clearBusy(confirmed == null ? '已取消，未发送' : '按住麦克风重说');
      return;
    }
    _awaitingTranscript = false;
    if (pending != null) {
      await _completePendingResay(
        generation: generation,
        settings: settings,
        session: session,
        draft: draft,
        confirmed: confirmed,
        pending: pending,
      );
      return;
    }
    _updateReplyLanguageFromLearner(confirmed);
    setState(() {
      _status = '外教思考中…';
      _bubbles.add(_ChatBubble(role: 'user', text: confirmed));
    });
    _scrollChatToEnd();
    // A standalone hint command is a UI action, just like tapping the hint
    // button. Never treat a real content question as a command or a mistake.
    if (_freeChat && widget.hintEnable && asksForFreeChatHint(confirmed)) {
      _giveFreeChatHint(settings);
      return;
    }
    final persona = settings.selectedDigitalHuman;
    final turn = await _pipelineClient.confirmDraft(
      session: session,
      draftId: draft.draftId,
      confirmedText: confirmed,
      digitalHumanId: persona.id,
      ttsVoice: _coachVoice(persona),
      replyLanguage: _preferChineseReply ? 'zh' : 'en',
      textOnly: true,
      latencyBudget: const Duration(seconds: 25),
    );
    if (!current()) return;
    widget.onConfirmedLearnerTurn?.call(confirmed);
    _difficulty = turn.difficulty;
    final bool freeChat = _freeChat;
    final FreeChatGuidance? guidance = freeChat ? _guidance : null;
    final OralExpressionDiagnosis? diagnosis =
        turn.diagnosis ??
        (transcriptLooksChineseHeavy(confirmed)
            ? OralExpressionDiagnosis.fallback(source: confirmed)
            : null);
    if (!freeChat && !_podcastPausedForQuestion &&
        diagnosis != null && diagnosis.isUseful) {
      if (!mounted) return;
      setState(() {
        _pendingResay = diagnosis;
        _lastSuggestedEn =
            diagnosis.idiomaticEn.isNotEmpty ? diagnosis.idiomaticEn : '';
        _pendingDiagnosisSaved = false;
        if (_isGuidedTutorLesson) {
          _tutorCorrections.add(
            diagnosis.idiomaticEn.isNotEmpty
                ? diagnosis.idiomaticEn
                : diagnosis.literalEn,
          );
          _tutorFocusLine = diagnosis.idiomaticEn.isNotEmpty
              ? diagnosis.idiomaticEn
              : diagnosis.literalEn;
          _tutorCoachQuestion = '按纠错再说一次地道英文';
        }
        _bubbles.add(
          _ChatBubble(
            role: 'diagnosis',
            text: diagnosis.idiomaticEn.isNotEmpty
                ? diagnosis.idiomaticEn
                : diagnosis.literalEn,
            diagnosis: diagnosis,
          ),
        );
        _busy = false;
        _status = '按住再说一次地道英文；觉得好可点星收藏';
      });
      _scrollChatToEnd();
      unawaited(_persistLearningTurn(turn));
      final String tip = diagnosis.idiomaticEn.isNotEmpty
          ? 'Hold the mic and say: “${diagnosis.idiomaticEn}”'
          : (turn.coachText.trim().isNotEmpty
                ? preferEnglishCoachReply(
                    turn.coachText,
                    allowChinese: _preferChineseReply,
                    topic: _topicLabel,
                  )
                : 'Hold the mic and say it again in idiomatic English.');
      // Speak tip in background so hold-to-talk is immediately available.
      unawaited(_speakCoach(tip, settings));
      return;
    }

    final String rawSpeak = turn.avatarText.trim().isNotEmpty
        ? turn.avatarText.trim()
        : turn.coachText.trim();
    final OralExpressionDiagnosis? freeChatFix =
        guidance?.correction(confirmed, diagnosis);
    String speakText = guidance != null
        ? guidance.reply(
            learner: confirmed,
            model: rawSpeak,
            diagnosis: freeChatFix,
          )
        : preferEnglishCoachReply(
            rawSpeak,
            allowChinese: _preferChineseReply,
            topic: _topicLabel,
          );
    if (!freeChat && (speakText.trim().isEmpty ||
        (_learnerSeemsStuck(confirmed) && speakText.length < 24))) {
      speakText = _guidedCoachFallback(
        topic: _topicLabel,
        excerpt: widget.articleExcerpt,
        learner: confirmed,
      );
    }
    final List<String> corrections = turn.corrections
        .map((String item) => item.trim())
        .where((String item) => item.isNotEmpty)
        .where((String item) => guidance?.acceptsNote(confirmed, item) ?? true)
        .take(freeChat ? 1 : 3)
        .toList(growable: false);

    if (!freeChat) {
      _applyTurnReaction(
        corrections: corrections,
        pronunciation: turn.pronunciationOverall,
        learnerText: confirmed,
      );
    } else {
      // In free chat, "simple" scores compare a transcript with itself.
      // An unscored turn or a request for help is not evidence of mastery.
      _hintGiven = false;
      _idleReminder.reset();
      if (freeChatFix != null || corrections.isNotEmpty) {
        _flashCoachReaction(FaceExpression.empathy, const Duration(milliseconds: 900));
      } else if (_lastSuggestedEn.isNotEmpty &&
          _usesSuggestedPhrase(confirmed, _lastSuggestedEn)) {
        _flashCoachReaction(FaceExpression.aha, const Duration(milliseconds: 800));
      }
      _lastSuggestedEn = freeChatFix?.literalEn ?? '';
    }

    if (!mounted) return;
    setState(() {
      if (freeChatFix != null) {
        _pendingDiagnosisSaved = false;
        _bubbles.add(_ChatBubble(
          role: 'diagnosis',
          text: freeChatFix.literalEn,
          diagnosis: freeChatFix,
        ));
      }
      if (speakText.isNotEmpty) {
        _bubbles.add(_ChatBubble(role: 'coach', text: speakText));
      }
      if (freeChatFix == null && corrections.isNotEmpty) {
        _bubbles.add(
          _ChatBubble(
            role: 'coach',
            text: '纠错：${corrections.join(' · ')}',
            hint: true,
          ),
        );
        if (_isGuidedTutorLesson) {
          _tutorCorrections.addAll(corrections);
        }
      }
    });
    _scrollChatToEnd();

    unawaited(_persistLearningTurn(
      turn,
      freeReply: freeChat ? speakText : null,
      freeCorrections: freeChat ? corrections : null,
    ));
    // Unlock mic before TTS so the learner can barge in / continue quickly.
    if (mounted && _started) {
      setState(() {
        _busy = false;
        _status = _readyStatus;
      });
    }
    final Future<void> speech = _speakCoach(
      speakText,
      settings,
      splitReply: true,
    );
    final int replyGeneration = _speakGen;
    unawaited(
      speech.whenComplete(() {
        if (!current() ||
            _speakGen != replyGeneration ||
            _holdPressed ||
            _recordingActive) {
          return;
        }
        _resumeArticlePodcast();
        if (_isGuidedTutorLesson) {
          unawaited(_onGuidedLearnerTurnDone(confirmed));
        }
      }),
    );
  }

  Future<void> _completePendingResay({
    required int generation,
    required LearningSettingsState settings,
    required OralCoachSession session,
    required OralCoachDraftResult draft,
    required String confirmed,
    required OralExpressionDiagnosis pending,
  }) async {
    final DigitalHumanPersona persona = settings.selectedDigitalHuman;
    final String prompt =
        'I practiced the idiomatic line “${pending.idiomaticEn.isNotEmpty ? pending.idiomaticEn : pending.literalEn}”. '
        'My attempt: “$confirmed”. Please continue the conversation briefly.';
    final OralCoachTurnResult turn = await _pipelineClient.confirmDraft(
      session: session,
      draftId: draft.draftId,
      confirmedText: prompt,
      digitalHumanId: persona.id,
      ttsVoice: _coachVoice(persona),
      replyLanguage: _preferChineseReply ? 'zh' : 'en',
      textOnly: true,
    );
    if (!mounted || generation != _oralGeneration || !identical(_session, session)) return;
    setState(() {
      _busy = true;
      _status = '已收到跟读，继续对话…';
      _bubbles.add(_ChatBubble(role: 'user', text: confirmed));
      _pendingResay = null;
      _lastSuggestedEn = '';
    });
    // 按建议复述成功 = "纠正后对"，这是最典型的一次正反馈。
    _cleanTurnStreak += 1;
    _lastTurnHadCorrections = false;
    _flashCoachReaction(FaceExpression.correct, const Duration(milliseconds: 600));
    _scrollChatToEnd();
    if (_isGuidedTutorLesson && _tutorStep == TutorLessonStep.shadow) {
      widget.onConfirmedLearnerTurn?.call(confirmed);
      _clearBusy('跟读完成');
      await _onGuidedShadowCompleted(confirmed);
      return;
    }
    if (_isGuidedTutorLesson &&
        (_tutorStep == TutorLessonStep.substitute ||
            _tutorStep == TutorLessonStep.dialogue)) {
      widget.onConfirmedLearnerTurn?.call(confirmed);
      _clearBusy('纠错跟读完成');
      await _onGuidedLearnerTurnDone(confirmed);
      return;
    }
    _difficulty = turn.difficulty;
    final String rawSpeak = turn.avatarText.trim().isNotEmpty
        ? turn.avatarText.trim()
        : turn.coachText.trim();
    final String speakText = preferEnglishCoachReply(
      rawSpeak.isEmpty
          ? 'Nice — that sounds more natural. What happened next?'
          : rawSpeak,
      allowChinese: _preferChineseReply,
      topic: _topicLabel,
    );
    if (!mounted) return;
    setState(() {
      if (speakText.isNotEmpty) {
        _bubbles.add(_ChatBubble(role: 'coach', text: speakText));
      }
      _busy = false;
      _status = '你可以开始说';
    });
    _scrollChatToEnd();
    unawaited(_persistLearningTurn(turn));
    unawaited(_speakCoach(speakText, settings));
  }

  void _saveDiagnosisToLanguageBank(
    OralExpressionDiagnosis diagnosis, {
    bool notify = false,
  }) {
    final String english = diagnosis.idiomaticEn.isNotEmpty
        ? diagnosis.idiomaticEn
        : diagnosis.literalEn;
    if (english.trim().isEmpty) {
      if (notify && mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('暂无可收藏的地道表达')));
      }
      return;
    }
    final bool added = ref
        .read(phraseBookProvider.notifier)
        .addPhraseIfMissing(
          english: english,
          chinese: diagnosis.source,
          course: '口语诊断',
          episode: widget.episodeTitle.isNotEmpty
              ? widget.episodeTitle
              : (_activeScenario?.title ?? '数字人对话'),
          // Stable key so re-tapping the same idiomatic line does not duplicate.
          time: 'oral_idiomatic',
          needsReview: true,
          today: true,
          note: diagnosis.tip.isNotEmpty
              ? diagnosis.tip
              : (diagnosis.literalEn.isNotEmpty &&
                        diagnosis.literalEn != english
                    ? '直译：${diagnosis.literalEn}'
                    : null),
        );
    _pendingDiagnosisSaved = true;
    if (!notify || !mounted) return;
    final bool asSentence =
        english
            .trim()
            .split(RegExp(r'\s+'))
            .where((String w) => w.isNotEmpty)
            .length >=
        5;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          added
              ? (asSentence ? '已收藏到句子复习' : '已收藏到短语复习')
              : (asSentence ? '该句子已在复习队列中' : '该表达已在语言库中'),
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _persistLearningTurn(
    OralCoachTurnResult turn, {
    String? freeReply,
    List<String>? freeCorrections,
  }) async {
    if (!mounted) return;
    if (turn.transcript.trim().isNotEmpty || turn.pronunciationOverall > 0) {
      ref.read(learningActivityProvider.notifier).recordOralTurn();
    }
    if (!ref.read(authSessionProvider).isLoggedIn) {
      return;
    }
    try {
      final AcquireApiClient api = ref.read(acquireApiClientProvider);
      String? sid = _learningSessionId;
      if (sid == null || sid.isEmpty) {
        sid = await api.startLearningSession(
          taskId: _activeScenario?.id ?? 'video_line',
          courseTitle: widget.courseTitle.isNotEmpty
              ? widget.courseTitle
              : (_activeScenario?.title ?? ''),
          currentEnglish: _activeScenario?.prompt.isNotEmpty == true
              ? _activeScenario!.prompt
              : _topicLabel,
        );
        _learningSessionId = sid;
      }
      await api.appendLearningTurn(
        sessionId: sid,
        role: 'user',
        text: turn.transcript,
        machineTranscript: turn.transcript,
        scores: <String, dynamic>{
          if (freeReply == null) ...{
            'overall': turn.pronunciationOverall,
            'notes': turn.pronunciationNotes,
          },
        },
      );
      final String reply = freeReply ?? turn.coachText;
      if (reply.trim().isNotEmpty) {
        await api.appendLearningTurn(
          sessionId: sid,
          role: 'assistant',
          text: reply,
        );
      }
      final List<String> corrections = freeCorrections ?? turn.corrections
          .map((String item) => item.trim())
          .where((String item) => item.isNotEmpty)
          .take(5)
          .toList(growable: false);
      if (corrections.isNotEmpty) {
        await api.finalizeLearningFeedback(
          sessionId: sid,
          items: corrections
              .map(
                (String suggestion) => <String, String>{
                  'quote': turn.transcript,
                  'suggestion': suggestion,
                  'reason': 'oral_coach_correction',
                },
              )
              .toList(growable: false),
        );
        for (final String suggestion in corrections.take(3)) {
          try {
            await api.saveReviewExpression(
              expression: suggestion,
              sourceQuote: turn.transcript,
            );
          } catch (_) {}
        }
      }
      if (mounted) {
        setState(() {
          _questUtterances += 1;
          final double? overall = turn.pronunciationOverall;
          if (freeReply == null && overall != null) _roundPronScores.add(overall);
        });
      }
      if (_isTutorQaMode) {
        unawaited(_touchTutorQaLearnLoop());
      }
    } catch (_) {}
  }

  Future<void> _touchTutorQaLearnLoop() async {
    if (!ref.read(authSessionProvider).isLoggedIn) return;
    try {
      final LearnLoopClient client = LearnLoopClient(
        apiBaseUrl: ref.read(learningSettingsProvider).resolvedCloudApiBaseUrl,
        authToken: ref.read(authSessionProvider).accessToken,
      );
      String sid = (_tutorQaSessionId ?? '').trim();
      if (sid.isEmpty) {
        final Map<String, dynamic> started = await client.startTutorSession(
          materialId: 'tutor_qa',
          intent: 'voice_qa',
        );
        sid = '${started['session_id'] ?? ''}'.trim();
        if (sid.isEmpty) return;
        _tutorQaSessionId = sid;
      }
      await client.touchTutorSession(sessionId: sid, turnsDelta: 1);
    } catch (_) {}
  }

  Future<void> _openSceneCapture() async {
    if (_busy || _recordingActive) return;
    if (!_started) {
      _startTopicConversation();
      if (!mounted || !_started) return;
    }
    final String? action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF1B1438),
      builder: (BuildContext context) {
        return SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                ListTile(
                  leading: const Icon(
                    Icons.video_call_rounded,
                    color: Colors.white,
                  ),
                  title: const Text(
                    '视频对话',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: const Text(
                    '前置镜头 · 点小窗互换。每 5 秒在本机看一次，变化时只分享物品词，按住麦克风说话。',
                    style: TextStyle(color: Colors.white70),
                  ),
                  onTap: () => Navigator.pop(context, 'front_live'),
                ),
                ListTile(
                  leading: const Icon(
                    Icons.flip_camera_android_rounded,
                    color: Colors.white,
                  ),
                  title: const Text(
                    '给老师看实物',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: const Text(
                    '后置镜头 · 物品变化时更新词语，不上传照片',
                    style: TextStyle(color: Colors.white70),
                  ),
                  onTap: () => Navigator.pop(context, 'start_live'),
                ),
                ListTile(
                  leading: const Icon(
                    Icons.photo_camera_rounded,
                    color: Colors.white,
                  ),
                  title: const Text(
                    '拍摄真实场景',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: const Text(
                    '给数字人看眼前的东西并识词',
                    style: TextStyle(color: Colors.white70),
                  ),
                  onTap: () => Navigator.pop(context, 'camera'),
                ),
                ListTile(
                  leading: const Icon(
                    Icons.photo_library_rounded,
                    color: Colors.white,
                  ),
                  title: const Text(
                    '从相册选择',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  onTap: () => Navigator.pop(context, 'gallery'),
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        );
      },
    );
    if (action == null || !mounted || !_started || _endingCall) return;
    if (action == 'start_live' || action == 'front_live') {
      await _startLiveSceneShare(
        action == 'front_live'
            ? CameraLensDirection.front
            : CameraLensDirection.back,
      );
      return;
    }
    try {
      final XFile? shot = await ImagePicker().pickImage(
        source: action == 'gallery' ? ImageSource.gallery : ImageSource.camera,
        imageQuality: 85,
        maxWidth: 1600,
      );
      if (shot == null || !mounted) return;
      await _presentScenePhoto(shot.path);
    } catch (error) {
      if (mounted) {
        setState(() => _error = '无法打开相机/相册：${_pretty(error)}');
      }
    }
  }

  Future<void> _runTutorStep() async {
    if (!mounted || !_isGuidedTutorLesson) return;
    final LearningSettingsState settings = ref.read(learningSettingsProvider);
    final TutorLessonStep step = _tutorStep ?? TutorLessonStep.intro;
    final List<String> lines = _tutorLines;
    final String linePreview = lines.isEmpty
        ? widget.articleExcerpt.trim()
        : lines.join(' / ');
    switch (step) {
      case TutorLessonStep.intro:
        final List<String> keys = tutorKeyExpressions(lines);
        final String text =
            'Today we learn from your material. Focus: ${keys.isEmpty ? linePreview : keys.take(5).join(', ')}. '
            'We will go through six steps together.';
        setState(() {
          _tutorFocusLine = linePreview;
          _tutorCoachQuestion = '今天要学会这些表达';
          _bubbles.add(_ChatBubble(role: 'coach', text: text));
          _status = '六步外教课 · 开场';
        });
        _scrollChatToEnd();
        await _speakCoach(text, settings);
        if (!mounted) return;
        setState(() => _tutorStep = TutorLessonStep.demo);
        await _runTutorStep();
      case TutorLessonStep.demo:
        if (lines.isEmpty) {
          final String demo =
              'Listen carefully: ${widget.articleExcerpt.trim()}';
          setState(() {
            _tutorFocusLine = widget.articleExcerpt.trim();
            _tutorCoachQuestion = '听示范，注意语音与节奏';
            _bubbles.add(_ChatBubble(role: 'coach', text: demo));
            _status = '六步外教课 · 示范';
          });
          _scrollChatToEnd();
          await _speakCoach(demo, settings);
          if (!mounted) return;
          setState(() {
            _tutorStep = TutorLessonStep.shadow;
            _tutorShadowIndex = 0;
          });
          await _runTutorStep();
          return;
        }
        if (_tutorShadowIndex >= lines.length) {
          setState(() {
            _tutorStep = TutorLessonStep.shadow;
            _tutorShadowIndex = 0;
          });
          await _runTutorStep();
          return;
        }
        final String line = lines[_tutorShadowIndex];
        final String demo =
            'Demo ${_tutorShadowIndex + 1}/${lines.length}. Listen: “$line”';
        setState(() {
          _tutorFocusLine = line;
          _tutorCoachQuestion = '听这一句示范';
          _bubbles.add(_ChatBubble(role: 'coach', text: demo));
          _status = '六步外教课 · 示范 ${_tutorShadowIndex + 1}/${lines.length}';
        });
        _scrollChatToEnd();
        await _speakCoach(demo, settings);
        if (!mounted) return;
        setState(() => _tutorShadowIndex += 1);
        await _runTutorStep();
      case TutorLessonStep.shadow:
        if (lines.isEmpty || _tutorShadowIndex >= lines.length) {
          setState(() => _tutorStep = TutorLessonStep.substitute);
          await _runTutorStep();
          return;
        }
        final String target = lines[_tutorShadowIndex];
        final String prompt =
            'Shadow ${_tutorShadowIndex + 1}/${lines.length}. Hold the mic and repeat: “$target”';
        setState(() {
          _tutorFocusLine = target;
          _tutorCoachQuestion = '跟读这一句';
          _pendingResay = OralExpressionDiagnosis.fallback(
            source: '跟读',
            literalEn: target,
            idiomaticEn: target,
            tip: '跟读这句，尽量贴近示范节奏。',
          );
          _bubbles.add(_ChatBubble(role: 'coach', text: prompt));
          _status = '六步外教课 · 跟读 ${_tutorShadowIndex + 1}/${lines.length}';
        });
        _scrollChatToEnd();
        await _speakCoach(prompt, settings);
      case TutorLessonStep.substitute:
        final String base = lines.isNotEmpty ? lines.first : linePreview;
        final String prompt =
            'Substitute: change one word in “$base” and say your own sentence. '
            'I will correct awkward phrasing.';
        setState(() {
          _tutorFocusLine = base;
          _tutorCoachQuestion = '换词造句，我会纠错';
          _pendingResay = null;
          _bubbles.add(_ChatBubble(role: 'coach', text: prompt));
          _status = '六步外教课 · 替换';
        });
        _scrollChatToEnd();
        await _speakCoach(prompt, settings);
      case TutorLessonStep.dialogue:
        final String focus = lines.isNotEmpty ? lines.first : linePreview;
        final List<String> questions = <String>[
          lines.isNotEmpty
              ? 'Using ideas from “$focus”, why does this matter to you?'
              : 'Tell me one thing you learned from this material.',
          'Can you retell the idea in one short sentence of your own?',
          'Ask me one question about this topic, then answer mine.',
        ];
        final String q =
            questions[_tutorDialogueTurns.clamp(0, questions.length - 1)];
        final String prompt =
            'Dialogue turn ${_tutorDialogueTurns + 1}/3. Question: $q';
        setState(() {
          _tutorCoachQuestion = q;
          _tutorFocusLine = focus;
          _bubbles.add(_ChatBubble(role: 'coach', text: prompt));
          _status = '六步外教课 · 场景对话';
        });
        _scrollChatToEnd();
        await _speakCoach(prompt, settings);
      case TutorLessonStep.summary:
        await _finalizeTutorLessonToFsrs();
        if (!mounted) return;
        setState(() {
          _status = '六步外教课 · 小结';
          _tutorCoachQuestion = '本课已写入复习循环';
        });
        _showRoundSummary();
    }
  }

  Future<void> _onGuidedShadowCompleted(String attempt) async {
    if (_tutorStep != TutorLessonStep.shadow) return;
    final List<String> lines = _tutorLines;
    final String target = (_tutorShadowIndex < lines.length)
        ? lines[_tutorShadowIndex]
        : _tutorFocusLine;
    final int score = tutorUtteranceScore(target, attempt);
    setState(() {
      _tutorStepScores.add(score);
      if (score < 70) {
        _tutorCorrections.add('跟读偏弱（$score 分）：$target');
      }
      _tutorShadowIndex += 1;
    });
    await _runTutorStep();
  }

  Future<void> _onGuidedLearnerTurnDone(String attempt) async {
    if (!_isGuidedTutorLesson || _tutorStep == null) return;
    switch (_tutorStep!) {
      case TutorLessonStep.substitute:
        final int score = tutorUtteranceScore(_tutorFocusLine, attempt);
        setState(() {
          _tutorStepScores.add(score);
          if (score < 70) {
            _tutorCorrections.add('替换偏弱（$score 分）：$_tutorFocusLine');
          }
          _tutorStep = TutorLessonStep.dialogue;
          _tutorDialogueTurns = 0;
        });
        await _runTutorStep();
      case TutorLessonStep.dialogue:
        final int rawScore = tutorUtteranceScore(_tutorFocusLine, attempt);
        final int score = rawScore < 40 ? 40 : rawScore;
        setState(() {
          _tutorStepScores.add(score);
          _tutorDialogueTurns += 1;
        });
        if (_tutorDialogueTurns >= 3) {
          setState(() => _tutorStep = TutorLessonStep.summary);
          await _runTutorStep();
        } else {
          await _runTutorStep();
        }
      case TutorLessonStep.intro:
      case TutorLessonStep.demo:
      case TutorLessonStep.shadow:
      case TutorLessonStep.summary:
        break;
    }
  }

  Future<void> _finalizeTutorLessonToFsrs() async {
    if (_tutorFsrsWritten) return;
    _tutorFsrsWritten = true;
    final int overall = _tutorStepScores.isEmpty
        ? 70
        : (_tutorStepScores.reduce((int a, int b) => a + b) /
                  _tutorStepScores.length)
              .round();
    if (mounted) {
      setState(() => _tutorOverallScore = overall);
    }
    final fsrs.Rating soft = overall < 60
        ? fsrs.Rating.again
        : overall < 75
        ? fsrs.Rating.hard
        : fsrs.Rating.good;
    final DailyReviewNotifier review = ref.read(dailyReviewProvider.notifier);
    final String episode = widget.episodeId?.trim().isNotEmpty == true
        ? widget.episodeId!.trim()
        : 'tutor:${widget.courseTitle.hashCode}';
    int order = 0;
    for (final String line in _tutorLines) {
      order += 1;
      try {
        await review.ingestClip(
          episodeId: episode,
          english: line,
          chinese: '外教课跟读',
          startMs: order * 1000,
          endMs: order * 1000 + 900,
          startTime: '00:00',
          courseTitle: widget.courseTitle.isNotEmpty
              ? widget.courseTitle
              : 'AI 外教课',
          episodeTitle: widget.episodeTitle.isNotEmpty
              ? widget.episodeTitle
              : _topicLabel,
          origin: 'ai_tutor',
          softGrade: soft,
        );
      } catch (_) {}
      ref
          .read(phraseBookProvider.notifier)
          .addPhraseIfMissing(
            english: line,
            chinese: '外教课 · ${_topicLabel}',
            course: widget.courseTitle.isNotEmpty
                ? widget.courseTitle
                : 'AI 外教课',
            episode: widget.episodeTitle.isNotEmpty
                ? widget.episodeTitle
                : _topicLabel,
            time: 'tutor_lesson',
            needsReview: true,
            today: true,
            episodeId: episode,
            note: 'AI 外教课小结 · $overall 分',
          );
    }
    for (final String word in tutorKeyExpressions(_tutorLines)) {
      try {
        ref
            .read(wordBookProvider.notifier)
            .addFavoriteWord(
              rawWord: word,
              episodeId: episode,
              course: widget.courseTitle.isNotEmpty
                  ? widget.courseTitle
                  : 'AI 外教课',
              episode: widget.episodeTitle.isNotEmpty
                  ? widget.episodeTitle
                  : _topicLabel,
              time: DateTime.now().toIso8601String(),
              lineKey: 'tutor:$word:${DateTime.now().millisecondsSinceEpoch}',
              sentence: _tutorFocusLine.isNotEmpty
                  ? _tutorFocusLine
                  : widget.articleExcerpt,
              chinese: '外教课关键词',
            );
      } catch (_) {}
    }
    try {
      final AcquireApiClient api = ref.read(acquireApiClientProvider);
      String? sid = _learningSessionId;
      if (sid == null || sid.isEmpty) {
        sid = await api.startLearningSession(
          taskId: 'ai_tutor_lesson',
          courseTitle: widget.courseTitle,
          currentEnglish: widget.articleExcerpt,
        );
        _learningSessionId = sid;
      }
      await api.finalizeLearningFeedback(
        sessionId: sid,
        items: <Map<String, String>>[
          <String, String>{
            'quote': 'overall',
            'suggestion': 'AI tutor score $overall',
          },
          ..._tutorCorrections
              .take(5)
              .map(
                (String c) => <String, String>{
                  'quote': 'correction',
                  'suggestion': c,
                },
              ),
        ],
      );
    } catch (_) {}
  }

  // Serialize scene-only patches so a late observation cannot undo a clear.
  Future<void> _writeLiveContext(OralCoachSession session, String text) {
    final Future<void> write = _sceneWrites.then(
      (_) =>
          _pipelineClient.updateLiveScene(session: session, description: text),
    );
    _sceneWrites = write.catchError((Object _) {});
    return write;
  }

  void _clearLiveContext() {
    final OralCoachSession? session = _session;
    if (session == null) return;
    unawaited(
      _writeLiveContext(session, '').catchError((Object _) {
        // Never carry a stale camera observation into the next recording.
        if (mounted && identical(_session, session)) _session = null;
      }),
    );
  }

  Future<void> _startLiveSceneShare(CameraLensDirection lens) async {
    if (_switchingCamera || !_started || _endingCall) return;
    final bool greet = !_liveSceneOn && lens == CameraLensDirection.back;
    final int run = ++_cameraRun;
    bool current() => mounted && run == _cameraRun && _started && !_endingCall;
    _sceneSampler?.stop();
    if (_liveSceneOn || _sceneDescription.isNotEmpty) _clearLiveContext();
    setState(() {
      _switchingCamera = true;
      _sceneDescription = '';
      _sceneImagePath = null;
      _sceneLabels = const <SceneWordLabel>[];
      _status = '正在打开摄像头…';
      _error = null;
    });
    try {
      await _liveSceneCamera.start(prefer: lens);
      if (!current()) return;
      if (!_liveSceneCamera.isReady) throw StateError('摄像头未就绪');
      setState(() {
        _liveSceneOn = true;
        _switchingCamera = false;
        _status = _holdMicStatus;
      });
      String? opening;
      _sceneSampler = LiveSceneSampler(
        capture: _liveSceneCamera.takeStillPath,
        describe: (String path) async {
          final SceneWordRecognizer recognizer = ref.read(
            sceneWordRecognizerProvider,
          );
          final List<SceneWordLabel> labels = await recognizer.recognize(
            path,
            settings: ref.read(learningSettingsProvider),
            offlineOnly: true,
            limit: 6,
          );
          if (greet && opening == null) {
            final String nouns = labels
                .take(3)
                .map((SceneWordLabel v) => v.word)
                .join(', ');
            opening = nouns.isEmpty
                ? 'What would you like to show me?'
                : 'I might see $nouns. What are you showing me?';
          }
          // Ranking jitter does not mean a new set of objects.
          if (labels.isEmpty) return '';
          labels.sort(
            (SceneWordLabel a, SceneWordLabel b) => a.word.compareTo(b.word),
          );
          return recognizer.buildSceneDescription(labels);
        },
        publish: (String text) async {
          if (!current()) return;
          final LearningSettingsState settings = ref.read(
            learningSettingsProvider,
          );
          if (_usesVoicePipeline(settings)) {
            await _ensurePipelineSession(settings);
            final OralCoachSession? session = _session;
            if (!current() || session == null) return;
            await _writeLiveContext(session, text);
          }
          if (!current()) return;
          final String? line = opening;
          opening = '';
          setState(() => _sceneDescription = text);
          if (line != null &&
              line.isNotEmpty &&
              !_busy &&
              !_openingPending &&
              !_holdPressed &&
              !_recordingActive &&
              !_coachSpeaking) {
            setState(
              () => _bubbles.add(_ChatBubble(role: 'coach', text: line)),
            );
            _scrollChatToEnd();
            unawaited(_speakCoach(line, settings));
          }
        },
      )..start();
    } catch (error) {
      if (!current()) return;
      await _stopLiveSceneShare();
      if (mounted && !_liveSceneOn && !_switchingCamera) {
        setState(() => _error = '无法打开摄像头：${_pretty(error)}');
      }
    }
  }

  void _flipLiveCamera() {
    final CameraLensDirection? lens =
        _liveSceneCamera.controller?.description.lensDirection;
    if (!_liveSceneOn || _switchingCamera || lens == null) return;
    unawaited(
      _startLiveSceneShare(
        lens == CameraLensDirection.front
            ? CameraLensDirection.back
            : CameraLensDirection.front,
      ),
    );
  }

  Future<void> _stopLiveSceneShare() async {
    if (!_liveSceneOn && !_switchingCamera) return;
    _cameraRun++;
    _sceneSampler?.stop();
    _sceneSampler = null;
    _clearLiveContext();
    setState(() {
      _liveSceneOn = false;
      _switchingCamera = false;
      _sceneDescription = '';
      _sceneLabels = const <SceneWordLabel>[];
      _sceneImagePath = null;
      if (!_recordingActive && !_coachSpeaking) _status = _readyStatus;
    });
    await _liveSceneCamera.stop();
  }

  Widget _cameraFeed() {
    final CameraController? camera = _liveSceneCamera.controller;
    if (_switchingCamera || camera == null || !camera.value.isInitialized) {
      return const ColoredBox(
        color: Color(0xff172735),
        child: Center(child: CircularProgressIndicator.adaptive()),
      );
    }
    return ValueListenableBuilder<CameraValue>(
      valueListenable: camera,
      builder: (BuildContext context, CameraValue value, Widget? child) {
        final Size? size = value.previewSize;
        if (size == null) return const SizedBox.shrink();
        final bool portrait =
            value.deviceOrientation == DeviceOrientation.portraitUp ||
            value.deviceOrientation == DeviceOrientation.portraitDown;
        // Keep the same field of view after swapping a portrait preview
        // into a landscape pane. The recognizer also sees the entire frame.
        return ColoredBox(
          color: const Color(0xff172735),
          child: FittedBox(
            child: SizedBox(
              width: portrait ? size.height : size.width,
              height: portrait ? size.width : size.height,
              child: child,
            ),
          ),
        );
      },
      child: CameraPreview(camera, key: ObjectKey(camera)),
    );
  }

  Future<List<SceneWordLabel>> _filterSceneLabels(
    List<SceneWordLabel> labels,
  ) async {
    final ReadingFrequencyLexicon lexicon = await ref.read(
      readingFrequencyLexiconProvider.future,
    );
    final ReadingVocabLists lists = ref.read(readingVocabListsProvider);
    final Set<String> known = effectiveKnownWords(
      lists: lists,
      learned: ref.read(learnedVocabularyProvider),
    );
    // Scene photos: only hide words already marked known — do NOT drop
    // common nouns like laptop/chair by frequency (that left rare mislabels).
    return SceneWordRecognizer.keepLearningTargets(
      labels,
      lexicon: lexicon,
      freqThreshold: readingFreqThresholdFromPrefs(),
      knownWords: known,
      focusWords: lists.focus,
      scenePhoto: true,
    );
  }

  Set<String> _favoriteWordsSnapshot() {
    return <String>{
      for (final WordEntry entry in ref.read(wordBookProvider))
        if (entry.favorite) normalizeWord(entry.word),
    }..remove('');
  }

  Future<void> _presentScenePhoto(String imagePath) async {
    setState(() {
      _busy = true;
      _status = '正在识别场景里的单词…';
      _error = null;
      _sceneSavedWords.addAll(_favoriteWordsSnapshot());
    });
    // Cloud-first: do not flash wrong on-device labels (ML Kit often invents
    // nail/helmet/etc.). Seeds stay empty so Qwen-VL only trusts the photo.
    if (!mounted) return;
    setState(() {
      _busy = false;
      _sceneImagePath = imagePath;
      _sceneLabels = const <SceneWordLabel>[];
      _status = '正在云端识别场景单词…';
    });
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext context) {
        return SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.88,
          child: _ScenePhotoRecognizeHost(
            imagePath: imagePath,
            initialLabels: const <SceneWordLabel>[],
            cloudSeedLabels: const <SceneWordLabel>[],
            savedWords: <String>{
              ..._sceneSavedWords,
              ..._favoriteWordsSnapshot(),
            },
            autoRefine: true,
            onAddWord: _addSceneWordToBook,
            onShareWithCoach: (List<SceneWordLabel> current) =>
                _shareSceneWithCoach(imagePath: imagePath, labels: current),
            onLabelsChanged: (List<SceneWordLabel> current) {
              if (!mounted) return;
              setState(() {
                _sceneLabels = current;
                _sceneImagePath = imagePath;
              });
            },
            onRetake: () {
              Navigator.of(context).maybePop();
              unawaited(_openSceneCapture());
            },
            filterLabels: _filterSceneLabels,
          ),
        );
      },
    );
  }

  Future<void> _addSceneWordToBook(SceneWordLabel label) async {
    final String word = normalizeWord(label.word);
    if (word.isEmpty) return;
    final bool wasFavorite = ref
        .read(wordBookProvider)
        .any((WordEntry entry) => entry.word == word && entry.favorite);
    final bool added = ref
        .read(wordBookProvider.notifier)
        .addFavoriteWord(
          rawWord: word,
          episodeId: 'scene:${widget.episodeId ?? 'digital-human'}',
          course: '数字人识物',
          episode: widget.episodeTitle.isNotEmpty
              ? widget.episodeTitle
              : (_activeScenario?.title ?? '真实场景'),
          time: DateTime.now().toIso8601String(),
          lineKey: 'scene:$word:${DateTime.now().millisecondsSinceEpoch}',
          sentence: _sceneDescription.isNotEmpty
              ? _sceneDescription
              : 'I can see a $word in this photo.',
          chinese: label.chinese,
          generatedDefinition: label.chinese.isEmpty
              ? null
              : '${label.phonetic.isEmpty ? '' : '${label.phonetic} · '}${label.chinese}',
        );
    if (!added) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('无法收藏：$word')));
      throw StateError('无法收藏 $word');
    }
    if (!mounted) return;
    setState(() => _sceneSavedWords.add(word));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(wasFavorite ? '已在收藏词本：$word' : '已加入收藏词本：$word')),
    );
  }

  Future<void> _shareSceneWithCoach({
    required String imagePath,
    required List<SceneWordLabel> labels,
  }) async {
    if (_sceneSharing) return;
    final LearningSettingsState settings = ref.read(learningSettingsProvider);
    final SceneWordRecognizer recognizer = ref.read(
      sceneWordRecognizerProvider,
    );
    final String description = recognizer.buildSceneDescription(labels);
    setState(() {
      _sceneSharing = true;
      _sceneDescription = description;
      _sceneImagePath = imagePath;
      _sceneLabels = labels;
      _status = '正在把场景告诉数字人…';
    });
    try {
      if (_usesVoicePipeline(settings)) {
        await _ensurePipelineSession(settings);
        final OralCoachSession? session = _session;
        if (session != null) {
          await _pipelineClient.updateContext(
            session: session,
            context: _videoContext(settings: settings),
          );
        }
      }
      final String nouns = labels
          .take(4)
          .map((SceneWordLabel item) => item.word)
          .join(', ');
      final String coachLine = labels.isEmpty
          ? "Thanks for sharing your photo. What do you see? Try one English sentence."
          : "Nice — I can see your scene with $nouns. "
                "Can you describe what you are holding or looking at in one English sentence?";
      if (!mounted) return;
      setState(() {
        _bubbles.add(_ChatBubble(role: 'coach', text: coachLine));
        _busy = false;
        _sceneSharing = false;
        _status = '围绕眼前场景继续说';
      });
      _scrollChatToEnd();
      if (mounted) {
        Navigator.of(context).maybePop();
      }
      await _speakCoach(coachLine, settings);
    } catch (error) {
      if (mounted) {
        setState(() {
          _sceneSharing = false;
          _error = '场景同步失败：${_pretty(error)}';
        });
      }
    }
  }

  Future<void> _onHoldStart() async {
    if (_busy || _recordingActive || _holdPressed || _startingMic) return;
    _holdPressed = true;
    _idleReminder.cancel();
    _startingMic = true;
    try {
      if (_duplexLive || _liveKit.room != null) {
        await _stopDuplexMeter(flush: true);
        if (!mounted) return;
        setState(() {
          _duplexLive = false;
          _duplexLearnerSpeaking = false;
          _duplexAgentSpeaking = false;
          _duplexThinking = false;
        });
      }
      if (mounted && _holdPressed) await _startRecording();
    } finally {
      _startingMic = false;
      if (mounted && !_recordingActive && _status == '正在听你说…') {
        setState(() => _status = '按住说话');
      }
    }
  }

  Future<void> _onHoldEnd() async {
    _holdPressed = false;
    if (!_recordingActive) {
      return;
    }
    await _stopRecordingAndSend();
  }

  Future<void> _hangUp() async {
    if (_endingCall) return;
    _endingCall = true;
    try {
      await _finishCall();
    } finally {
      _endingCall = false;
    }
  }

  Future<void> _finishCall() async {
    _podcastPausedForQuestion = false;
    await _pauseArticlePodcast();
    _idleReminder.cancel();
    if (!_started) return;
    final route = _reviewRoute;
    if (route != null && route.isActive) route.navigator?.removeRoute(route);
    await _cancelHold();
    _oralGeneration++;
    if (!mounted || !_started) return;
    await _stopLiveSceneShare();
    if (_coachSpeaking) await _interruptCoachSpeech();
    if (!mounted) return;
    _sessionTicker?.cancel();
    _sessionTicker = null;
    _sessionStartedAt = null;
    await _stopDuplexMeter(flush: true);
    await _liveKit.disconnect();
    Map<String, dynamic>? closed;
    final String? sid = _learningSessionId;
    if (sid != null && sid.isNotEmpty) {
      closed = await ref
          .read(acquireApiClientProvider)
          .closeLearningSession(sid);
    }
    try {
      final summary = await ref
          .read(acquireApiClientProvider)
          .learningSummary();
      _lastDueReviewCount = summary.dueReviewCount;
      _lastWrongItemCount = summary.wrongItemCount;
    } catch (_) {}
    if (!mounted) return;
    final List<_ChatBubble> round = _bubbles.skip(_roundStartBubble).toList();
    final Set<String> expressions = <String>{
      for (final _ChatBubble bubble in round)
        if (bubble.diagnosis case final OralExpressionDiagnosis diagnosis)
          if (diagnosis.idiomaticEn.trim().isNotEmpty)
            diagnosis.idiomaticEn.trim(),
    };
    final Object? closedCorrections = closed?['corrections'];
    if (closedCorrections is List) {
      for (final Object? item in closedCorrections) {
        final String text = '$item'.trim();
        if (text.isNotEmpty) expressions.add(text);
      }
    }
    final int userTurns = round
        .where((_ChatBubble bubble) => bubble.role == 'user')
        .length;
    setState(() {
      _started = false;
      _duplexLive = false;
      _holdPressed = false;
      _lastRoundTurns = userTurns > 0 ? userTurns : _questUtterances;
      _lastRoundExpressions = expressions.take(5).toList(growable: false);
      _session = null;
      _sessionPreparation = null;
      _quotaConsumed = false;
      _busy = false;
      _coachSpeaking = false;
      _sessionLeft = _budget;
      _error = null;
      _status = '已结束 · 点麦克风重新开始';
    });
    _speakGen++;
    _endDigitalMouth();
    _saveHistory();
    await _speechPlayer?.stop();
    if (!mounted) return;
    final ValueChanged<OralRoundSummary>? onRoundFinished =
        widget.onRoundFinished;
    if (onRoundFinished != null) {
      onRoundFinished(_buildRoundSummary());
      return;
    }
    _showRoundSummary();
  }

  OralRoundSummary _buildRoundSummary() {
    final double? avgPron = _roundPronScores.isEmpty
        ? null
        : _roundPronScores.reduce((double a, double b) => a + b) /
              _roundPronScores.length;
    return OralRoundSummary(
      topicLabel: _topicLabel,
      turns: _lastRoundTurns,
      questDone: _questUtterances,
      questTarget: _questTargetUtterances,
      dueReview: _lastDueReviewCount,
      wrongItems: _lastWrongItemCount,
      pronAvg: avgPron,
      expressions: _lastRoundExpressions,
      lessonTitle: _isGuidedTutorLesson ? '外教课' : '',
    );
  }

  void _showRoundSummary() {
    final double? avgPron = _roundPronScores.isEmpty
        ? null
        : _roundPronScores.reduce((double a, double b) => a + b) /
              _roundPronScores.length;
    final int? tutorScore =
        _tutorOverallScore ??
        (_isGuidedTutorLesson && _tutorStepScores.isNotEmpty
            ? (_tutorStepScores.reduce((int a, int b) => a + b) /
                      _tutorStepScores.length)
                  .round()
            : null);
    unawaited(
      showDialog<void>(
        context: context,
        builder: (BuildContext context) => AlertDialog(
          title: Text(_isGuidedTutorLesson ? '外教课小结' : '本轮练习报告'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('$_topicLabel · 开口 $_lastRoundTurns 次'),
                if (tutorScore != null) ...<Widget>[
                  Text('外教课得分 $tutorScore'),
                  if (_tutorFsrsWritten) const Text('已进入学习记录与 FSRS 复习'),
                  if (_tutorCorrections.isNotEmpty)
                    Text('纠错 ${_tutorCorrections.length} 条'),
                ],
                Text(
                  '今日目标 $_questUtterances/$_questTargetUtterances'
                  '${_questUtterances >= _questTargetUtterances ? '（已达成）' : ''}',
                ),
                if (avgPron != null) Text('发音均分 ${(avgPron * 100).round()}%'),
                Text('待复习 $_lastDueReviewCount · 错题 $_lastWrongItemCount'),
                if (_liveKitStatus.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 6),
                  Text(
                    _duplexLive || _liveKitStatus.contains('接通')
                        ? '通话：$_liveKitStatus'
                        : '通话回退：$_liveKitStatus',
                    style: const TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                ],
                if (_lastRoundExpressions.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 12),
                  const Text('明天可复习的表达'),
                  for (final String expression in _lastRoundExpressions)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Row(
                        children: <Widget>[
                          Expanded(child: SelectableText(expression)),
                          IconButton(
                            tooltip: '复制表达',
                            icon: const Icon(Icons.copy_outlined),
                            onPressed: () => unawaited(_copyBubble(expression)),
                          ),
                        ],
                      ),
                    ),
                ],
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () {
                Navigator.pop(context);
                context.push('/review/learning');
              },
              child: const Text('去复习'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('完成'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.pop(context);
                _startTopicConversation();
              },
              child: const Text('继续练习'),
            ),
          ],
        ),
      ),
    );
  }

  void _scrollChatToEnd() {
    _saveHistory();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_chatScroll.hasClients) {
        return;
      }
      _chatScroll.animateTo(
        0,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _replayBubble(String text) async {
    final LearningSettingsState settings = ref.read(learningSettingsProvider);
    await _speakCoach(text, settings);
  }

  Future<void> _copyBubble(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('已复制'),
        duration: Duration(milliseconds: 900),
      ),
    );
  }

  void _toggleZh(int index, String zh) {
    if (zh.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('暂无中文翻译'),
          duration: Duration(milliseconds: 900),
        ),
      );
      return;
    }
    setState(() {
      if (_showZhIndexes.contains(index)) {
        _showZhIndexes.remove(index);
      } else {
        _showZhIndexes.add(index);
      }
    });
  }

  void _showSceneSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF1B1530),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (BuildContext context) {
        final LearningScenario? active = _activeScenario;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text(
                  '情景对话',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  active == null
                      ? _topicLabel
                      : '${active.title} · ${active.difficulty}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  active?.goal.isNotEmpty == true
                      ? active!.goal
                      : (widget.hasTranscript
                            ? '围绕本集视频 / 文章主题自由对话'
                            : '选择场景后，数字人会主动带你练对话'),
                  style: const TextStyle(color: Colors.white54, fontSize: 13),
                ),
                const SizedBox(height: 14),
                ..._scenarios.map((LearningScenario scenario) {
                  final bool selected = scenario.id == active?.id;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(
                          color: selected
                              ? const Color(0xFF8B7CFF)
                              : Colors.white24,
                        ),
                      ),
                      tileColor: Colors.white.withValues(alpha: 0.06),
                      title: Text(
                        scenario.title,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      subtitle: Text(
                        scenario.goal,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white60,
                          fontSize: 12,
                        ),
                      ),
                      trailing: Text(
                        scenario.difficulty,
                        style: const TextStyle(color: Colors.white54),
                      ),
                      onTap: () {
                        Navigator.pop(context);
                        unawaited(_applyScenario(scenario));
                      },
                    ),
                  );
                }),
              ],
            ),
          ),
        );
      },
    );
  }

  String get _sessionClockLabel {
    final int total = _sessionLeft.inSeconds.clamp(0, 99 * 60);
    final int m = total ~/ 60;
    final int s = total % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) =>
      CoachSurface(child: _buildCoachScreen(context));

  Widget _buildCoachScreen(BuildContext context) {
    ref.listen<String>(
      learningSettingsProvider.select((s) => s.selectedDigitalHuman.id),
      (String? previous, String next) {
        if (previous == next || _busy) return;
        _voicePlaybackLabel = null;
        if (_coachSpeaking) unawaited(_interruptCoachSpeech());
        unawaited(_loadVoiceFor(digitalHumanById(next)));
      },
    );
    ref.listen<CoachExplainStyle>(coachExplainStyleProvider, (
      CoachExplainStyle? prev,
      CoachExplainStyle next,
    ) {
      _preferChineseReply = next.speaksChinese;
      final OralCoachSession? session = _session;
      if (session == null || prev == next) return;
      unawaited(
        _pipelineClient.updateContext(
          session: session,
          context: _videoContext(),
        ).catchError((Object _) {}),
      );
    });
    _preferChineseReply = ref.read(coachExplainStyleProvider).speaksChinese;
    final LearningSettingsState settings = ref.watch(learningSettingsProvider);
    final DigitalHumanPersona persona = settings.selectedDigitalHuman;
    final String orbHint = _recordingActive
        ? (_pendingResay != null ? '正在跟读地道英文…' : '正在听你说…')
        : (_busy
              ? (_status.trim().isNotEmpty ? _status : '外教思考中…')
              : (_pendingResay != null
                    ? '按住再说一次'
                    : (_status.trim().isNotEmpty
                          ? _status
                          : (_started
                                ? _holdMicStatus
                                : (_isTutorQaMode
                                      ? '按住麦克风开始答疑'
                                      : '按住麦克风开始对话')))));
    final bool avatarSpeaking = _mouthTimeline != null || _duplexAgentSpeaking;
    final bool avatarThinking =
        _busy ||
        (_coachSpeaking && !avatarSpeaking) ||
        (_duplexLive && _duplexThinking);
    // Only real listening — idle waiting stays on closed mouth (no pose thrash).
    final bool avatarListening = _recordingActive || _duplexLearnerSpeaking;
    final bool wantPulse = avatarSpeaking || avatarListening;
    if (wantPulse != _orbPulseWanted) {
      _orbPulseWanted = wantPulse;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncOrbPulse(active: _orbPulseWanted);
      });
    }
    final bool useCartoonLips =
        settings.cartoonDigitalHuman && persona.hasMotionAtlas;
    final c = OralSessionColors.of(context);
    final stageStatus = avatarListening
        ? '正在听'
        : _coachEncouraging
        ? '加油！'
        : avatarSpeaking
        ? '正在讲'
        : avatarThinking
        ? '思考中'
        : '等你开口';
    final stageLabel = '${persona.displayName}  ·  $stageStatus';
    // Courseware and podcast scripts must stay visible during a lesson.
    final bool callView = !_hasTutorMaterial &&
        _podcastLines.isEmpty &&
        (persona.id == 'mia' || _liveSceneOn);
    final Widget teacher = CoachAvatarStage(
      immersive: callView,
      speech: _duplexLive ? null : _mia,
      pulse: _orbPulse,
      speaking: avatarSpeaking,
      listening: avatarListening,
      label: stageLabel,
      imageAsset: persona.assetPath,
      // Show atlas as soon as the oral stage opens (not only after start).
      spriteAsset: useCartoonLips ? persona.motionAtlasPath : null,
      encouraging: _coachEncouraging,
      expressionOverride: _coachReaction ?? _speechFaceHint,
      thinking: avatarThinking,
      displayName: persona.displayName,
      mouth: !avatarSpeaking
          ? CoachViseme.closed
          : (_mouthTimeline != null ? _coachMouth : null),
    );
    final Widget avatarStage = _liveSceneOn
        ? MiaCallStage(
            teacher: teacher,
            camera: _cameraFeed(),
            teacherName: persona.displayName,
            onFlipCamera: _flipLiveCamera,
            onClose: () => unawaited(_stopLiveSceneShare()),
          )
        : Stack(
            fit: StackFit.expand,
            children: <Widget>[
              teacher,
              if (_sceneImagePath != null &&
                  File(_sceneImagePath!).existsSync())
                Positioned(
                  right: 8,
                  top: 8,
                  child: GestureDetector(
                    onTap: () {
                      final String? path = _sceneImagePath;
                      if (path != null) {
                        unawaited(_presentScenePhoto(path));
                      }
                    },
                    child: Container(
                      width: 64,
                      height: 84,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.7),
                          width: 2,
                        ),
                        boxShadow: const <BoxShadow>[
                          BoxShadow(color: Color(0x66000000), blurRadius: 10),
                        ],
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Stack(
                        fit: StackFit.expand,
                        children: <Widget>[
                          Image.file(File(_sceneImagePath!), fit: BoxFit.cover),
                          Align(
                            alignment: Alignment.bottomCenter,
                            child: Container(
                              width: double.infinity,
                              color: const Color(0xAA111827),
                              padding: const EdgeInsets.symmetric(vertical: 3),
                              child: Text(
                                (_sceneLabels.isEmpty
                                    ? '场景'
                                    : '${_sceneLabels.length}词'),
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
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
            ],
          );

    final stage = ColoredBox(
      color: c.sky,
      child: Column(
        children: [
          SizedBox(
            height: 46,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                children: [
                  ActionChip(
                    avatar: Icon(
                      Icons.swap_horiz_rounded,
                      size: 18,
                      color: c.accent,
                    ),
                    label: const Text('换教练'),
                    backgroundColor: c.surface,
                    labelStyle: TextStyle(
                      color: c.ink,
                      fontWeight: FontWeight.w600,
                    ),
                    side: BorderSide.none,
                    onPressed: _busy || _recordingActive || _coachSpeaking
                        ? null
                        : () => unawaited(_chooseCoach()),
                  ),
                  const SizedBox(width: 8),
                  const CoachExplainStyleSwitch(),
                  if (widget.articleExcerpt.trim().isNotEmpty)
                    IconButton(
                      tooltip: _podcastPlaying
                          ? '暂停口播'
                          : (_podcastIndex > 0 &&
                                    _podcastIndex < _podcastLines.length
                                ? '继续口播'
                                : (widget.episodeId != null ? '视频口播' : '文章口播')),
                      icon: Icon(
                        _podcastPlaying
                            ? Icons.pause_rounded
                            : Icons.headphones_rounded,
                      ),
                      color: c.accent,
                      onPressed: () => unawaited(_openArticlePodcast()),
                    ),
                ],
              ),
            ),
          ),
          Expanded(child: avatarStage),
        ],
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.embedded ? 22 : 0),
      child: ColoredBox(
        color: c.canvas,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide =
                constraints.maxWidth >= 760 ||
                (constraints.maxWidth >= 480 &&
                    constraints.maxWidth > constraints.maxHeight * 1.3);
            final exercise = _hasTutorMaterial;
            final Widget dialogue = exercise
                ? Column(
                    children: [
                      Expanded(
                        flex: 6,
                        child: _buildTutorCoursewarePane(persona),
                      ),
                      Divider(height: 1, color: c.line),
                      Expanded(
                        flex: 4,
                        child: _buildTutorDialoguePane(persona),
                      ),
                    ],
                  )
                : _buildConversation(persona, canCollapse: callView);
            final Widget main = wide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(flex: 2, child: stage),
                      Expanded(flex: 3, child: dialogue),
                    ],
                  )
                : Column(
                    children: [
                      SizedBox(
                        height: (constraints.maxHeight * (exercise ? .33 : .39))
                            .clamp(155.0, 350.0),
                        child: stage,
                      ),
                      Expanded(child: dialogue),
                    ],
                  );
            // Always keep the mic within reach. A short player sheet or a
            // hardware keyboard can leave too little room for a portrait.
            return Column(
              children: [
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, limits) {
                      if (callView) {
                        final bool history = _historyOpen ||
                            _pendingResay != null ||
                            (!_started && _lastRoundTurns > 0);
                        // Keep the stage mounted across caption/history changes.
                        // The preview, swap state and voice clock belong to it.
                        final bool side = wide && history;
                        final double minHeight = history
                            ? (side ? 212 : 398)
                            : 198;
                        final double height = max(limits.maxHeight, minHeight);
                        final Widget view = SizedBox(
                          height: height,
                          child: Flex(
                            direction: side ? Axis.horizontal : Axis.vertical,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(child: stage),
                              if (history)
                                SizedBox(
                                  width: side ? limits.maxWidth * .47 : null,
                                  height: side ? null : max(240, height * .51),
                                  child: dialogue,
                                )
                              else
                                _callCaption(persona, stageStatus, height < 300),
                            ],
                          ),
                        );
                        return SingleChildScrollView(
                          physics: height > limits.maxHeight
                              ? null
                              : const NeverScrollableScrollPhysics(),
                          child: view,
                        );
                      }
                      final minimum = wide
                          ? (exercise ? 275.0 : 202.0)
                          : (exercise ? 465.0 : 388.0);
                      if (limits.maxHeight >= minimum) return main;
                      return SingleChildScrollView(
                        child: SizedBox(height: minimum, child: main),
                      );
                    },
                  ),
                ),
                _buildTalkDock(
                  orbHint,
                  exercise: exercise,
                  compact: constraints.maxHeight < 470,
                  showTools: constraints.maxHeight >= 134,
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildTutorCoursewarePane(DigitalHumanPersona persona) {
    final c = OralSessionColors.of(context);
    final OralExpressionDiagnosis? pending = _pendingResay;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Expanded(
          child: _podcastLines.isNotEmpty
              ? _buildPodcastScriptPane(persona)
              : _buildTutorLessonPanel(),
        ),
        if (pending != null && pending.isUseful)
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              child: OralDiagnosisCard(
                diagnosis: pending,
                saved: _pendingDiagnosisSaved,
                onSpeakLiteral: () => unawaited(
                  _replayBubble(
                    pending.literalEn.isNotEmpty
                        ? pending.literalEn
                        : pending.idiomaticEn,
                  ),
                ),
                onSpeakIdiomatic: () => unawaited(
                  _replayBubble(
                    pending.idiomaticEn.isNotEmpty
                        ? pending.idiomaticEn
                        : pending.literalEn,
                  ),
                ),
                onSave: () {
                  _saveDiagnosisToLanguageBank(pending, notify: true);
                  setState(() => _pendingDiagnosisSaved = true);
                },
                onGrammar: () {
                  final String tip = pending.tip.isNotEmpty
                      ? pending.tip
                      : '对比直译与地道说法，注意动词搭配与时态。';
                  setState(() {
                    _tutorCoachQuestion = tip;
                  });
                },
              ),
            ),
          )
        else if (_tutorCorrections.isNotEmpty)
          Flexible(
            child: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Text(
                  '纠错：${_tutorCorrections.last}',
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: _tutorCartoonStyle(size: 15, color: c.error),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildTutorDialoguePane(DigitalHumanPersona persona) {
    final c = OralSessionColors.of(context);
    final List<(int, _ChatBubble)> dialogue = <(int, _ChatBubble)>[];
    for (int i = 0; i < _bubbles.length; i++) {
      final _ChatBubble b = _bubbles[i];
      if (b.role == 'user' || (b.role == 'coach' && !b.hint)) {
        dialogue.add((i, b));
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
          child: Row(
            children: <Widget>[
              Text('对话', style: _tutorCartoonStyle(size: 14, color: c.ink)),
              const Spacer(),
              if (_started)
                Text(
                  _sessionClockLabel,
                  style: TextStyle(color: c.subtle, fontSize: 12),
                ),
            ],
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 4),
            child: Text(
              _error!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: c.error, fontSize: 12),
            ),
          ),
        Expanded(
          child: dialogue.isEmpty
              ? Center(
                  child: Text(
                    '对话会出现在这里',
                    style: TextStyle(color: c.subtle, fontSize: 13),
                  ),
                )
              : ListView.builder(
                  controller: _chatScroll,
                  reverse: true,
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                  itemCount: dialogue.length,
                  itemBuilder: (BuildContext context, int offset) {
                    final int pos = dialogue.length - 1 - offset;
                    final (int index, _ChatBubble bubble) = dialogue[pos];
                    return _ConversationBubble(
                      bubble: bubble,
                      showZh: _showZhIndexes.contains(index),
                      coachAvatarAsset: persona.assetPath,
                      onToggleZh: () => _toggleZh(index, bubble.zh),
                      onCopy: () => unawaited(_copyBubble(bubble.text)),
                      onSpeak: () => unawaited(_replayBubble(bubble.text)),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _callCaption(
    DigitalHumanPersona persona,
    String status,
    bool compact,
  ) {
    final OralSessionColors c = OralSessionColors.of(context);
    final _ChatBubble? last = _bubbles.lastOrNull;
    final bool user = last?.role == 'user';
    final String text = _error ?? last?.text ?? _activeScenario?.title ??
        '按住麦克风，和${persona.displayName}聊一聊';
    final bool correction = last?.diagnosis != null ||
        (_bubbles.length > 1 && !user &&
            _bubbles[_bubbles.length - 2].diagnosis != null);
    final String who = user ? '你' : persona.displayName;
    return Material(
      color: c.canvas,
      child: InkWell(
        onTap: () => setState(() => _historyOpen = true),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!compact)
                      Text(
                        [
                          who,
                          if (!user) status,
                          if (_started) _sessionClockLabel,
                          if (correction) '查看纠错',
                        ].join('  ·  '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: c.accent,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    Text(
                      text,
                      maxLines: compact ? 1 : 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: _error == null ? c.ink : c.error,
                        fontWeight: FontWeight.w600,
                        fontSize: 16,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '展开对话记录',
                color: c.accent,
                icon: Icon(correction
                    ? Icons.rate_review_rounded
                    : Icons.forum_outlined),
                onPressed: () => setState(() => _historyOpen = true),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildConversation(
    DigitalHumanPersona persona, {
    bool canCollapse = false,
  }) {
    final c = OralSessionColors.of(context);
    return Column(
      children: [
        if (_podcastLines.isNotEmpty)
          Expanded(flex: 3, child: _buildPodcastScriptPane(persona)),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 12, 0),
          child: Row(
            children: [
              if (canCollapse && _pendingResay == null &&
                  (_started || _lastRoundTurns == 0))
                IconButton(
                  tooltip: '放大老师',
                  icon: Icon(Icons.fullscreen_rounded, color: c.accent),
                  onPressed: () => setState(() => _historyOpen = false),
                )
              else
                Icon(Icons.forum_outlined, size: 17, color: c.accent),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  '对话记录',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: c.ink,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
              ),
              if (_coachMinutesLeft != null)
                Flexible(
                  child: Text(
                    '陪练 ${_coachMinutesLeft!} 分',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: c.subtle, fontSize: 11),
                  ),
                ),
              const SizedBox(width: 6),
              TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: c.accent,
                  backgroundColor: c.tint,
                  padding: const EdgeInsets.symmetric(horizontal: 11),
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.timer_outlined, size: 15),
                onPressed: _showSceneSheet,
                label: Text(
                  _started ? _sessionClockLabel : '换场景',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (_started)
          Padding(
            padding: const EdgeInsets.fromLTRB(15, 0, 15, 6),
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    '开口目标 $_questUtterances/$_questTargetUtterances',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: c.subtle,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 58,
                  child: LinearProgressIndicator(
                    value: (_questUtterances / max(1, _questTargetUtterances))
                        .clamp(0.0, 1.0),
                    color: c.accent,
                    backgroundColor: c.line,
                    borderRadius: BorderRadius.circular(5),
                  ),
                ),
              ],
            ),
          ),
        if (!_started && _lastRoundTurns > 0)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: OutlinedButton.icon(
              icon: const Icon(Icons.summarize_outlined),
              label: Text('本轮报告 · $_lastRoundTurns 次开口'),
              onPressed: _showRoundSummary,
            ),
          ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Text(
              _error!,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: c.error, fontSize: 11, height: 1.3),
            ),
          ),
        Expanded(
          flex: 4,
          child: _bubbles.isEmpty
              ? Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Text(
                      _activeScenario != null && _activeScenario!.isTutorQa
                          ? '随时问伴读：按住麦克风轮流提问。可问词义、语法、用法或怎么说；伴读简短解答、轻纠错后再轮到你。'
                          : (_activeScenario != null &&
                                    _activeScenario!.isFreeChat
                                ? '选一个话题，或者按住麦克风，用英语聊聊今天的事。'
                                : (_activeScenario != null &&
                                          !_activeScenario!.isVideoGrounded
                                      ? '我们一起练习「${_activeScenario!.title}」。听完老师的问题，再按住麦克风回答。'
                                      : (_talkTopics.isEmpty
                                            ? 'Hi~ 我会先读字幕，再围绕“$_topicLabel”生成口语问答。'
                                            : '已准备 ${_talkTopics.length} 个口语话题，点下方话题或按住麦克风说话。'))),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: c.subtle,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        height: 1.4,
                      ),
                    ),
                  ),
                )
              : ListView.builder(
                  controller: _chatScroll,
                  reverse: true,
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
                  itemCount: _bubbles.length,
                  itemBuilder: (BuildContext context, int offset) {
                    final int index = _bubbles.length - 1 - offset;
                    final _ChatBubble bubble = _bubbles[index];
                    final OralExpressionDiagnosis? diagnosis = bubble.diagnosis;
                    if (bubble.role == 'diagnosis' && diagnosis != null) {
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: OralDiagnosisCard(
                          diagnosis: diagnosis,
                          saved: _pendingDiagnosisSaved,
                          onSpeakLiteral: () => unawaited(
                            _replayBubble(
                              diagnosis.literalEn.isNotEmpty
                                  ? diagnosis.literalEn
                                  : diagnosis.idiomaticEn,
                            ),
                          ),
                          onSpeakIdiomatic: () => unawaited(
                            _replayBubble(
                              diagnosis.idiomaticEn.isNotEmpty
                                  ? diagnosis.idiomaticEn
                                  : diagnosis.literalEn,
                            ),
                          ),
                          onSave: () {
                            _saveDiagnosisToLanguageBank(
                              diagnosis,
                              notify: true,
                            );
                            setState(() => _pendingDiagnosisSaved = true);
                          },
                          onGrammar: () {
                            final String tip = diagnosis.tip.isNotEmpty
                                ? diagnosis.tip
                                : '对比直译与地道说法，注意动词搭配与时态。';
                            setState(() {
                              _bubbles.add(
                                _ChatBubble(
                                  role: 'coach',
                                  text: tip,
                                  hint: true,
                                ),
                              );
                            });
                            _scrollChatToEnd();
                          },
                        ),
                      );
                    }
                    return _ConversationBubble(
                      bubble: bubble,
                      showZh: _showZhIndexes.contains(index),
                      coachAvatarAsset: persona.assetPath,
                      onToggleZh: () => _toggleZh(index, bubble.zh),
                      onCopy: () => unawaited(_copyBubble(bubble.text)),
                      onSpeak: () => unawaited(_replayBubble(bubble.text)),
                    );
                  },
                ),
        ),
        if (_talkTopics.isNotEmpty)
          SizedBox(
            height: 40,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
              itemCount: _talkTopics.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (BuildContext context, int index) {
                final String topic = _talkTopics[index];
                final bool active = index == _topicCursor;
                return ActionChip(
                  label: Text(
                    topic,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: active ? Colors.white : c.accent,
                    ),
                  ),
                  backgroundColor: active ? OralSessionColors.primary : c.tint,
                  side: BorderSide.none,
                  onPressed: _busy
                      ? null
                      : () => unawaited(_askPreparedTopic(index)),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _buildTalkDock(
    String hint, {
    required bool exercise,
    required bool compact,
    required bool showTools,
  }) {
    final c = OralSessionColors.of(context);
    final action = _recordingActive
        ? (_confirmAll ? '松开确认' : '松开发送')
        : (_pendingResay != null ? '按住再说一次' : '按住说话');
    final recording = _recordingActive;
    final fill = recording
        ? const Color(0xFFB84B34)
        : OralSessionColors.primary;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(10, compact ? 4 : 8, 10, compact ? 4 : 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!compact || (_freeChat && !recording && hint != _holdMicStatus &&
                hint != _readyStatus && hint != '你可以开始说'))
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  [
                    hint,
                    if (_sceneDescription.isNotEmpty)
                      '正在看你的场景'
                    else
                      '内容由 AI 生成',
                    if (!recording && !_busy && _voicePlaybackLabel != null)
                      _voicePlaybackLabel!,
                  ].where((s) => s.isNotEmpty).join('  ·  '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: c.subtle,
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
              ),
            Row(
              children: [
                _voiceReviewSwitch(),
                const SizedBox(width: 6),
                Expanded(
                  child: Material(
                    key: ValueKey<String>(
                      exercise
                          ? 'study-oral-coach-tutor-hold-to-talk'
                          : 'study-oral-coach-hold-to-talk',
                    ),
                    color: _busy && !recording ? c.line : fill,
                    borderRadius: BorderRadius.circular(18),
                    child: Listener(
                      behavior: HitTestBehavior.opaque,
                      onPointerDown: _busy
                          ? null
                          : (_) => unawaited(_onHoldStart()),
                      onPointerUp: (_) => unawaited(_onHoldEnd()),
                      onPointerCancel: (_) => unawaited(_cancelHold()),
                      child: SizedBox(
                        height: 52,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              recording
                                  ? Icons.graphic_eq_rounded
                                  : Icons.mic_rounded,
                              color: _busy && !recording
                                  ? c.subtle
                                  : Colors.white,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                _busy && !recording ? '请稍候' : action,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: _busy && !recording
                                      ? c.subtle
                                      : Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                if (exercise || !showTools)
                  IconButton(
                    tooltip: '结束',
                    icon: Icon(Icons.call_end_rounded, color: c.error),
                    onPressed: () => unawaited(_hangUp()),
                  ),
              ],
            ),
            if (!exercise && showTools) ...[
              if (!compact) const SizedBox(height: 4),
              Row(
                children: [
                  _DockRoundButton(
                    label: _liveSceneOn || _switchingCamera ? '关闭相机' : '相机',
                    icon: _liveSceneOn
                        ? Icons.videocam_rounded
                        : Icons.photo_camera_outlined,
                    active: _liveSceneOn,
                    onTap: _liveSceneOn || _switchingCamera
                        ? () => unawaited(_stopLiveSceneShare())
                        : (_busy ? null : () => unawaited(_openSceneCapture())),
                  ),
                  _DockRoundButton(
                    label: '场景',
                    icon: Icons.grid_view_rounded,
                    onTap: _showSceneSheet,
                  ),
                  _DockRoundButton(
                    label: '音色',
                    icon: Icons.record_voice_over_outlined,
                    onTap: _busy ? null : _chooseEnglishVoice,
                  ),
                  if (widget.hintEnable)
                    _DockRoundButton(
                      label: '提示',
                      icon: Icons.lightbulb_outline_rounded,
                      onTap: _busy || _recordingActive || _holdPressed ||
                              (_freeChat && (!_started || _coachSpeaking || _openingPending))
                          ? null
                          : () => unawaited(_requestStuckHint()),
                    ),
                  _DockRoundButton(
                    label: '结束',
                    icon: Icons.call_end_rounded,
                    danger: true,
                    onTap: () => unawaited(_hangUp()),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// One prompt only for the current tutor frame (left panel / phone card).
  ({String title, String prompt, String hint}) _tutorOneQuestion() {
    final TutorLessonStep current = _tutorStep ?? TutorLessonStep.intro;
    final List<String> lines = _tutorLines;
    final String excerpt = widget.articleExcerpt.trim();
    final String focus = _tutorFocusLine.trim().isNotEmpty
        ? _tutorFocusLine.trim()
        : (lines.isNotEmpty ? lines.first : excerpt);
    switch (current) {
      case TutorLessonStep.intro:
        final List<String> keys = tutorKeyExpressions(lines);
        return (
          title: '开场 · 今天学什么',
          prompt: keys.isNotEmpty
              ? keys.take(3).join(' · ')
              : (focus.isEmpty ? '准备开始外教课' : focus),
          hint: '听外教介绍，记住今天要练的表达',
        );
      case TutorLessonStep.demo:
        final int n = lines.isEmpty ? 1 : lines.length;
        final int i = lines.isEmpty
            ? 1
            : ((_tutorShadowIndex < n ? _tutorShadowIndex : n - 1) + 1);
        return (
          title: '示范 · 第 $i/$n 句',
          prompt: focus.isEmpty ? excerpt : focus,
          hint: '只看这一句，听清语音与节奏',
        );
      case TutorLessonStep.shadow:
        final String target = (_tutorShadowIndex < lines.length)
            ? lines[_tutorShadowIndex]
            : focus;
        final int n = lines.isEmpty ? 1 : lines.length;
        final int i = lines.isEmpty
            ? 1
            : (_tutorShadowIndex.clamp(0, n - 1) + 1);
        return (
          title: '跟读 · 第 $i/$n 句',
          prompt: target.isEmpty ? '（无跟读句）' : target,
          hint: '按住麦克风，完整跟读这一句',
        );
      case TutorLessonStep.substitute:
        return (
          title: '替换 · 换词造句',
          prompt: focus.isEmpty ? excerpt : focus,
          hint: _tutorCorrections.isNotEmpty
              ? '纠错：${_tutorCorrections.last}'
              : '换一个词说出你自己的句子',
        );
      case TutorLessonStep.dialogue:
        final String q = _tutorCoachQuestion.trim().isNotEmpty
            ? _tutorCoachQuestion.trim()
            : '用本课素材回答外教的问题';
        return (
          title: '对话 · 第 ${_tutorDialogueTurns.clamp(0, 2) + 1}/3 题',
          prompt: q,
          hint: focus.isEmpty ? '开口回答外教' : '可用素材：$focus',
        );
      case TutorLessonStep.summary:
        final int overall =
            _tutorOverallScore ??
            (_tutorStepScores.isEmpty
                ? 0
                : (_tutorStepScores.reduce((int a, int b) => a + b) /
                          _tutorStepScores.length)
                      .round());
        return (
          title: '小结 · 本课得分',
          prompt: '$overall 分',
          hint: _tutorFsrsWritten ? '已写入学习记录与 FSRS 复习' : '正在写入复习循环…',
        );
    }
  }

  static const String _tutorCartoonFont = 'ZCOOLKuaiLe';
  static const String _tutorCartoonLatin = 'Fredoka';

  TextStyle _tutorCartoonStyle({
    required double size,
    required Color color,
    FontWeight weight = FontWeight.w400,
    double height = 1.35,
    double letterSpacing = 0.4,
  }) {
    return TextStyle(
      fontFamily: _tutorCartoonFont,
      fontFamilyFallback: const <String>[_tutorCartoonLatin, 'Nunito'],
      fontSize: size,
      color: color,
      fontWeight: weight,
      height: height,
      letterSpacing: letterSpacing,
    );
  }

  Widget _buildPodcastScriptPane(DigitalHumanPersona persona) {
    final c = OralSessionColors.of(context);
    final int speakingIndex = _podcastPlaying
        ? _podcastIndex.clamp(
            0,
            _podcastLines.isEmpty ? 0 : _podcastLines.length - 1,
          )
        : (_podcastIndex > 0
              ? (_podcastIndex - 1).clamp(0, _podcastLines.length - 1)
              : 0);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(
          right: BorderSide(color: c.line),
          bottom: BorderSide(color: c.line),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Row(
              children: <Widget>[
                Icon(Icons.headphones, size: 18, color: c.accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _podcastSingleHost ? '口播稿 · 单人' : '口播稿 · 双人',
                    style: _tutorCartoonStyle(
                      size: 15,
                      color: c.ink,
                      weight: FontWeight.w700,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text(
                  '${_podcastLines.isEmpty ? 0 : speakingIndex + 1}/${_podcastLines.length}',
                  style: TextStyle(
                    color: c.subtle,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
              itemCount: _podcastLines.length,
              itemBuilder: (BuildContext context, int index) {
                final PodcastGuideSegment segment = _podcastLines[index];
                final bool active = index == speakingIndex;
                final bool host = index.isEven;
                final String speaker = _podcastSingleHost
                    ? persona.displayName
                    : (host ? '主持人' : '嘉宾');
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  decoration: BoxDecoration(
                    color: active ? c.tint : c.canvas,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: active ? c.accent : c.line),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '$speaker · ${index + 1}',
                        style: TextStyle(
                          color: active ? c.accent : c.subtle,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        segment.text,
                        style: TextStyle(
                          color: active ? c.ink : c.subtle,
                          fontSize: active ? 16 : 14,
                          height: 1.4,
                          fontWeight: active
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTutorLessonPanel() {
    final c = OralSessionColors.of(context);
    final TutorLessonStep current = _tutorStep ?? TutorLessonStep.intro;
    final ({String title, String prompt, String hint}) q = _tutorOneQuestion();
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(
          right: BorderSide(color: c.line),
          bottom: BorderSide(color: c.line),
        ),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                for (final TutorLessonStep step in TutorLessonStepX.all)
                  Expanded(
                    child: Container(
                      height: 4,
                      margin: const EdgeInsets.only(right: 4),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        color: step.index <= current.index
                            ? (step == current
                                  ? const Color(0xFFF4BC53)
                                  : c.accent)
                            : c.line,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              '第 ${current.index1}/6 步 · ${q.title}',
              style: _tutorCartoonStyle(size: 16, color: c.accent),
            ),
            const SizedBox(height: 12),
            Center(
              child: Text(
                q.prompt,
                textAlign: TextAlign.center,
                style: _tutorCartoonStyle(
                  size: current == TutorLessonStep.summary ? 38 : 24,
                  color: current == TutorLessonStep.summary ? c.accent : c.ink,
                  letterSpacing: 0.6,
                  height: 1.4,
                ),
              ),
            ),
            if (current != TutorLessonStep.summary &&
                q.prompt.trim().isNotEmpty &&
                !RegExp(r'^\d+\s*分$').hasMatch(q.prompt.trim()))
              Align(
                alignment: Alignment.center,
                child: TextButton.icon(
                  onPressed: () => unawaited(
                    showGrammarSplitForText(context, english: q.prompt),
                  ),
                  icon: Icon(
                    Icons.auto_awesome_outlined,
                    color: c.accent,
                    size: 18,
                  ),
                  label: Text(
                    '语法拆分',
                    style: _tutorCartoonStyle(size: 14, color: c.accent),
                  ),
                ),
              ),
            const SizedBox(height: 10),
            Text(
              q.hint,
              textAlign: TextAlign.center,
              style: _tutorCartoonStyle(
                size: 17,
                color: c.subtle,
                letterSpacing: 0.3,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DockRoundButton extends StatelessWidget {
  const _DockRoundButton({
    required this.icon,
    required this.label,
    this.onTap,
    this.active = false,
    this.danger = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool active;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final c = OralSessionColors.of(context);
    final color = onTap == null
        ? c.subtle.withValues(alpha: .5)
        : danger
        ? c.error
        : active
        ? c.accent
        : c.ink;
    return Expanded(
      child: Tooltip(
        message: label,
        child: Material(
          color: active ? c.tint : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              height: 50,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, color: color, size: 21),
                  const SizedBox(height: 2),
                  Text(
                    label,
                    style: TextStyle(
                      color: color,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ConversationBubble extends StatelessWidget {
  const _ConversationBubble({
    required this.bubble,
    required this.showZh,
    required this.onToggleZh,
    required this.onCopy,
    required this.onSpeak,
    this.coachAvatarAsset,
  });

  final _ChatBubble bubble;
  final bool showZh;
  final VoidCallback onToggleZh;
  final VoidCallback onCopy;
  final VoidCallback onSpeak;
  final String? coachAvatarAsset;

  @override
  Widget build(BuildContext context) {
    final c = OralSessionColors.of(context);
    final bool mine = bubble.role == 'user';
    final String body = showZh && bubble.zh.trim().isNotEmpty
        ? bubble.zh
        : bubble.text;
    final String avatar = (coachAvatarAsset ?? '').trim();

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: mine
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        children: <Widget>[
          if (!mine) ...<Widget>[
            CircleAvatar(
              radius: 16,
              backgroundColor: OralSessionColors.primary,
              backgroundImage: avatar.isEmpty ? null : AssetImage(avatar),
              onBackgroundImageError: avatar.isEmpty ? null : (_, __) {},
              child: avatar.isEmpty
                  ? const Icon(
                      Icons.face_retouching_natural_rounded,
                      size: 18,
                      color: Colors.white,
                    )
                  : null,
            ),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Column(
              crossAxisAlignment: mine
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start,
              children: <Widget>[
                if (bubble.hint)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      '外教反馈',
                      style: TextStyle(
                        color: c.subtle,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                Container(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
                  decoration: BoxDecoration(
                    color: mine ? OralSessionColors.primary : c.surface,
                    borderRadius: BorderRadius.only(
                      topLeft: Radius.circular(mine ? 14 : 4),
                      topRight: Radius.circular(mine ? 4 : 14),
                      bottomLeft: const Radius.circular(14),
                      bottomRight: const Radius.circular(14),
                    ),
                    border: Border.all(
                      color: mine ? OralSessionColors.primary : c.line,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        body,
                        style: TextStyle(
                          color: mine ? Colors.white : c.ink,
                          fontSize: 16,
                          height: 1.4,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        children: <Widget>[
                          _BubbleAction(
                            icon: Icons.translate_rounded,
                            tooltip: '翻译',
                            color: mine ? Colors.white : c.accent,
                            onTap: onToggleZh,
                          ),
                          if (!mine)
                            _BubbleAction(
                              icon: Icons.copy_rounded,
                              tooltip: '复制',
                              color: mine ? Colors.white : c.accent,
                              onTap: onCopy,
                            ),
                          _BubbleAction(
                            icon: Icons.volume_up_rounded,
                            tooltip: '朗读',
                            color: mine ? Colors.white : c.accent,
                            onTap: onSpeak,
                          ),
                        ],
                      ),
                    ],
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

class _BubbleAction extends StatelessWidget {
  const _BubbleAction({
    required this.icon,
    required this.onTap,
    required this.tooltip,
    required this.color,
  });
  final String tooltip;
  final Color color;

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      icon: Icon(icon, size: 18),
      color: color,
      visualDensity: VisualDensity.compact,
    );
  }
}

/// Owns local→cloud refine lifecycle for one photo sheet session.
class _ScenePhotoRecognizeHost extends ConsumerStatefulWidget {
  const _ScenePhotoRecognizeHost({
    required this.imagePath,
    required this.initialLabels,
    required this.savedWords,
    required this.onAddWord,
    required this.onShareWithCoach,
    required this.onRetake,
    required this.onLabelsChanged,
    required this.filterLabels,
    this.cloudSeedLabels = const <SceneWordLabel>[],
    this.autoRefine = true,
  });

  final String imagePath;
  final List<SceneWordLabel> initialLabels;

  /// Unfiltered on-device labels for VL hints (may include common nouns).
  final List<SceneWordLabel> cloudSeedLabels;
  final Set<String> savedWords;
  final Future<void> Function(SceneWordLabel label) onAddWord;
  final Future<void> Function(List<SceneWordLabel> labels) onShareWithCoach;
  final VoidCallback onRetake;
  final ValueChanged<List<SceneWordLabel>> onLabelsChanged;
  final Future<List<SceneWordLabel>> Function(List<SceneWordLabel> labels)
  filterLabels;
  final bool autoRefine;

  @override
  ConsumerState<_ScenePhotoRecognizeHost> createState() =>
      _ScenePhotoRecognizeHostState();
}

class _ScenePhotoRecognizeHostState
    extends ConsumerState<_ScenePhotoRecognizeHost> {
  late List<SceneWordLabel> _labels = List<SceneWordLabel>.of(
    widget.initialLabels,
  );
  bool _refining = false;
  bool _refined = false;
  String _hint = '';

  @override
  void initState() {
    super.initState();
    if (widget.autoRefine) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_refine(force: false));
      });
    }
  }

  Future<void> _refine({required bool force}) async {
    if (_refining) return;
    if (_refined && !force) return;
    if (!ref.read(authSessionProvider).isLoggedIn) {
      setState(() {
        _hint = '登录后可云端精修；当前为端上快标。';
      });
      return;
    }
    setState(() {
      _refining = true;
      _hint = '云端识别中（Qwen-VL）…';
    });
    try {
      final LearningSettingsState settings = ref.read(learningSettingsProvider);
      // Prefer empty seeds: on-device mislabels previously forced VL off-track.
      final List<SceneWordLabel> seed = widget.cloudSeedLabels;
      final List<SceneWordLabel> refinedRaw = await ref
          .read(sceneWordRecognizerProvider)
          .refineWithCloud(widget.imagePath, settings: settings, seed: seed);
      List<SceneWordLabel> refined = await widget.filterLabels(refinedRaw);
      if (refined.isEmpty && seed.isEmpty) {
        // Cloud returned nothing usable — surface on-device labels if any.
        final List<SceneWordLabel> local = await ref
            .read(sceneWordRecognizerProvider)
            .recognize(widget.imagePath, settings: settings);
        refined = await widget.filterLabels(local);
      }
      if (!mounted) return;
      setState(() {
        _labels = refined;
        _refined = true;
        _refining = false;
        _hint = refined.isEmpty
            ? '没有可学词（已会词已隐藏），可重拍。'
            : '已识别 ${refined.length} 个词；点标注可收藏。';
      });
      widget.onLabelsChanged(refined);
    } catch (error) {
      if (!mounted) return;
      try {
        final LearningSettingsState settings =
            ref.read(learningSettingsProvider);
        final List<SceneWordLabel> local = await ref
            .read(sceneWordRecognizerProvider)
            .recognize(widget.imagePath, settings: settings);
        final List<SceneWordLabel> filtered = await widget.filterLabels(local);
        if (!mounted) return;
        setState(() {
          _labels = filtered;
          _refining = false;
          _refined = filtered.isNotEmpty;
          _hint = filtered.isEmpty
              ? '云端识词失败，端上也没有标出词。请重拍或检查登录。'
              : '云端精修失败，已用端上快标 ${filtered.length} 个词。';
        });
        widget.onLabelsChanged(filtered);
      } catch (_) {
        if (!mounted) return;
        setState(() {
          _refining = false;
          _hint = '识词失败，请检查登录与网络后重试。';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ScenePhotoSheet(
      imagePath: widget.imagePath,
      labels: _labels,
      savedWords: widget.savedWords,
      refining: _refining,
      refined: _refined,
      statusHint: _hint,
      onAddWord: widget.onAddWord,
      onShareWithCoach: () => widget.onShareWithCoach(_labels),
      onRetake: widget.onRetake,
      onRefine: () => _refine(force: true),
    );
  }
}
