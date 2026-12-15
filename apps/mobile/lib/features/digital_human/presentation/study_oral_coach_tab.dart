import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:fsrs/fsrs.dart' as fsrs;
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../home/presentation/learning_dashboard_provider.dart';
import '../../../constants/feature_flags.dart';
import '../../authentication/presentation/account_storage.dart';
import '../../authentication/presentation/auth_session.dart';
import '../../daily_review/presentation/daily_review_provider.dart';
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
import '../../reading/presentation/reading_iplus1_provider.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../shared/data/word_pronunciation_service.dart';
import '../../shared/presentation/grammar_split_button.dart';
import '../../learn_loop/data/learn_loop_client.dart';
import '../../sync/data/acquire_api_client.dart';
import '../../sync/data/user_assets_service.dart';
import '../../words/presentation/learned_vocabulary_provider.dart';
import '../../words/presentation/word_book_provider.dart';
import '../data/coach_english_voices.dart';
import '../data/digital_human_catalog.dart';
import '../data/live_scene_camera.dart';
import '../data/livekit_oral_client.dart';
import '../data/livetalking_client.dart';
import '../data/oral_coach_pipeline_client.dart';
import '../data/scene_word_recognizer.dart';
import '../domain/coach_animation_timeline.dart';
import '../domain/coach_explain_style.dart';
import '../domain/face_grid_expression.dart';
import '../domain/learning_scenario.dart';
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
import 'widgets/oral_diagnosis_card.dart';
import 'widgets/scene_photo_sheet.dart';

final RegExp _hanChars = RegExp(r'[\u4e00-\u9fff]');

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
    with SingleTickerProviderStateMixin {
  static const int _maxRecordingBytes =
      Pcm16MonoAudio.expectedSampleRate * 2 * 60;
  static const Duration _sessionBudget = Duration(minutes: 3);

  /// This entry's talking time: caller override, else [_sessionBudget].
  Duration get _budget => widget.sessionBudget ?? _sessionBudget;
  static const int _questTargetUtterances = 10;

  final OralCoachPipelineClient _pipelineClient = OralCoachPipelineClient();
  final LiveTalkingClient _liveTalking = LiveTalkingClient();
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
    canRemind: () => !_openingPending && !_busy && !_recordingActive && !_coachSpeaking,
    onReminder: () => setState(() => _status = '慢慢想，准备好后按住麦克风回答；也可以点提示'),
  );
  bool _openingPending = false;
  DateTime? _sessionStartedAt;
  Duration _sessionLeft = _sessionBudget;
  OralCoachSession? _session;
  Future<void>? _sessionPreparation;
  Future<void>? _liveTalkingPreparation;
  RTCVideoRenderer? _liveRenderer;
  bool _liveConnected = false;
  bool _quotaConsumed = false;
  int? _coachMinutesLeft;
  late final String _historyAccount;
  String? _voicePlaybackLabel;
  String? _configuredLocalVoiceSignature;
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
  String? _learningSessionId;
  String? _tutorQaSessionId;
  bool _busy = false;
  bool _recordingActive = false;

  /// True while the finger is down on hold-to-talk (survives async mic start).
  bool _holdPressed = false;
  bool _started = false;
  String _status = '你可以开始说';
  String? _error;
  String _difficulty = 'B1';
  late final AnimationController _orbPulse;
  bool _orbPulseWanted = false;
  bool _coachSpeaking = false;

  /// Bumped to cancel in-flight coach TTS when the learner barges in.
  int _speakGen = 0;
  final FlutterTts _cartoonTts = FlutterTts();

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
  String? _englishVoiceId;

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
  Timer? _liveSceneTimer;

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
    _microphone = ref.read(pronunciationMicrophoneFactoryProvider)();
    // 本机 TTS 在 Android 26+ / iOS 会按词回调字符区间；用它把估计时间轴钉回真实语速。
    _cartoonTts.setProgressHandler(_onTtsWordProgress);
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

  Future<void> _bootstrapScenariosAndStart() async {
    try {
      final List<LearningScenario> remote = await ref
          .read(acquireApiClientProvider)
          .fetchLearningTasks();
      if (mounted && remote.isNotEmpty) {
        setState(() {
          _scenarios = remote;
          _activeScenario = _resolveScenario(
            _activeScenario?.id ?? widget.initialScenarioId,
            remote,
            preferVideo: !widget.standalone && widget.hasTranscript,
          );
        });
      }
    } catch (_) {}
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
    _mouthTicker?.cancel();
    _coachGestureTimer?.cancel();
    _coachReactionTimer?.cancel();
    _duplexMeterTimer?.cancel();
    _idleReminder.cancel();
    _liveSceneTimer?.cancel();
    unawaited(_liveSceneCamera.stop());
    unawaited(_cartoonTts.stop());
    unawaited(_speechPlayer?.stop());
    unawaited(_liveTalking.disconnect());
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

  /// 本机 TTS 的词边界回调：把"读到第几个字"换算成时间轴上的位置。
  void _onTtsWordProgress(String text, int start, int end, String word) {
    final CoachAnimationTimeline? tl = _mouthTimeline;
    final DateTime? clock = _mouthClockStart;
    if (tl == null || clock == null) {
      return;
    }
    final int? ms = tl.msForTextOffset(start);
    if (ms == null) {
      return;
    }
    final int elapsed = DateTime.now().difference(clock).inMilliseconds;
    if (elapsed < 150) {
      return;
    }
    tl.resync(actualMs: ms, elapsedMs: elapsed);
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
    _mouthTimeline = CoachAnimationTimeline.estimate(text, audioDuration);
    _mouthClockStart = DateTime.now();
  }

  void _endDigitalMouth() {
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
      scenarioPrompt: scenario?.prompt ?? '',
      sceneDescription: _sceneDescription,
      hintEnable: widget.hintEnable,
    );
  }

  Future<void> _requestStuckHint() async {
    if (!widget.hintEnable || _busy || _recordingActive) return;
    final LearningSettingsState settings = ref.read(learningSettingsProvider);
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

  bool _usesVoicePipeline(LearningSettingsState settings) =>
      settings.oralCoachBackend != '本地 TTS' &&
      settings.oralCoachPipelineUrl.trim().isNotEmpty;

  /// LiveTalking wav2lip when the persona has an avatar id (simplex unchanged).
  bool _wantsLiveTalking(LearningSettingsState settings) =>
      settings.usesRealtimeLipSync;

  Future<void> _ensurePipelineSession(LearningSettingsState settings) async {
    if (_session != null) return;
    final Future<void> preparation = _sessionPreparation ??=
        _createPipelineSession(settings, _sessionStartedAt);
    try {
      await preparation;
    } finally {
      if (identical(_sessionPreparation, preparation))
        _sessionPreparation = null;
    }
  }

  Future<void> _ensureLiveTalking(LearningSettingsState settings) async {
    if (!_wantsLiveTalking(settings)) {
      return;
    }
    if (_liveTalking.isConnected && _liveRenderer != null) {
      _liveConnected = true;
      return;
    }
    final Future<void> preparation = _liveTalkingPreparation ??=
        _connectLiveTalking(settings, _sessionStartedAt);
    try {
      await preparation;
    } finally {
      if (identical(_liveTalkingPreparation, preparation)) {
        _liveTalkingPreparation = null;
      }
    }
  }

  Future<void> _connectLiveTalking(
    LearningSettingsState settings,
    DateTime? startedAt,
  ) async {
    try {
      final String baseUrl = await LiveTalkingClient.pickReachableBaseUrl(
        preferred: settings.resolvedOralCoachServerUrl,
      );
      final RTCVideoRenderer renderer = await _liveTalking.connect(
        baseUrl,
        avatar: settings.selectedDigitalHuman.liveTalkingAvatarId,
        iceServers: defaultLiveTalkingIceServers,
      );
      if (!mounted || !_started || startedAt != _sessionStartedAt) {
        await _liveTalking.disconnect();
        return;
      }
      setState(() {
        _liveRenderer = renderer;
        _liveConnected = _liveTalking.isConnected;
        if (_liveTalking.hasRemoteVideo) {
          _status = '数字人已连接';
        } else {
          _status = '数字人已建连 · 等待画面';
        }
      });
      // ICE may deliver video after /offer returns — refresh status once.
      if (!_liveTalking.hasRemoteVideo) {
        unawaited(
          Future<void>.delayed(const Duration(seconds: 2), () {
            if (!mounted ||
                startedAt != _sessionStartedAt ||
                !_liveTalking.isConnected) {
              return;
            }
            if (_liveTalking.hasRemoteVideo) {
              setState(() => _status = '数字人已连接');
            }
          }),
        );
      }
    } catch (error) {
      if (!mounted || startedAt != _sessionStartedAt) {
        return;
      }
      setState(() {
        _liveConnected = false;
        _liveRenderer = null;
        _error =
            'LiveTalking 未接通，改用本地形象：'
            '${'$error'.replaceFirst('Exception: ', '')}';
      });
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
    );
    if (!mounted || !_started || startedAt != _sessionStartedAt) return;
    _session = session;
    _difficulty = session.difficulty;
  }

  bool _usesCloudVoice(DigitalHumanPersona persona) =>
      !_preferChineseReply ||
      isBilingualCoachVoice(_englishVoiceId ?? persona.recommendedVoiceId);

  String _coachVoice(DigitalHumanPersona persona) {
    // Always bind to *this* persona — never a stale global / Mia hardcode.
    // Chinese reply without a bilingual cloud voice → that persona's Edge zh.
    if (_preferChineseReply && !_usesCloudVoice(persona)) {
      return persona.edgeVoice(chinese: true);
    }
    final String? preferred = _englishVoiceId ?? persona.recommendedVoiceId;
    if (preferred != null && preferred.trim().isNotEmpty) {
      return preferred.trim();
    }
    // Never send Edge Neural ids into the qwen-audio pipeline — that forces
    // Edge TTS and the wrong "外教" timbre, then 404 cache playback stalls.
    if (persona.isAsianAppearance) {
      return bilingualVoiceIdForPersona(persona);
    }
    return persona.isFemaleVoice
        ? 'qwen-audio-3.0-tts-flash-loongnorahu'
        : 'qwen-audio-3.0-tts-flash-loongadriangao';
  }

  Future<void> _loadVoiceFor(DigitalHumanPersona persona) async {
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
      setState(() => _englishVoiceId = selected);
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
      _englishVoiceId = null;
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
                      selected: _englishVoiceId == null,
                      onTap: () => Navigator.pop(sheetContext, ''),
                    ),
                    for (final CoachEnglishVoice voice in coachVoicesForPersona(
                      persona,
                    ))
                      ListTile(
                        selected:
                            voice.id ==
                            (_englishVoiceId ?? persona.recommendedVoiceId),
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
    if (!mounted || chosen == null) return;
    setState(() => _englishVoiceId = chosen.isEmpty ? null : chosen);
    try {
      await SharedPreferencesAsync().setString(
        '$coachEnglishVoicePreference:${persona.id}',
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
      if (url == null ||
          !await _playRemoteTts(url, gen: gen, sourceText: previewText)) {
        throw StateError('无试听音频');
      }
    } catch (_) {
      if (mounted) {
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
  }) async {
    if (!mounted || gen != _speakGen) return false;
    final Player player = Player();
    _speechPlayer = player;
    bool started = false;
    // 兜底清理：catch/finally 分支不保证走到 await posSub.cancel()。
    final List<StreamSubscription<Duration>> posSubs =
        <StreamSubscription<Duration>>[];
    final Duration endGrace = pronunciationEndGraceFor(sourceText);
    try {
      // Fail fast on dead coach cache URLs (historically 404 → ~45s silence).
      final StreamSubscription<bool> playingSub = player.stream.playing.listen((
        bool value,
      ) {
        if (value) started = true;
      });
      final Future<bool> completed = player.stream.completed
          .firstWhere((bool value) => value)
          .timeout(const Duration(minutes: 2), onTimeout: () => false);
      await player.open(Media(url), play: startAt == Duration.zero);
      if (startAt != Duration.zero) {
        if (!mounted || gen != _speakGen) {
          await playingSub.cancel();
          return false;
        }
        await player.seek(startAt);
        await player.play();
      }
      // If nothing starts within a few seconds, treat as broken URL.
      for (int i = 0; i < 12 && !started; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        if (!mounted || gen != _speakGen) {
          await playingSub.cancel();
          return false;
        }
      }
      if (!started || gen != _speakGen) {
        await playingSub.cancel();
        return false;
      }
      // 真实音频已经出声：用真实时长重排一次口型轴，再按播放位置持续纠偏。
      // 这是"音素级对齐"的可用替代——只有整体相位，但对 3 档口型已经够用。
      _rebaseDigitalMouthToDuration(player.state.duration);
      final StreamSubscription<Duration> posSub = player.stream.position.listen((
        Duration pos,
      ) {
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
      final bool ok = await completed;
      await playingSub.cancel();
      await posSub.cancel();
      posSubs.remove(posSub);
      // Hold past EOS so CosyVoice / Edge tails are not cut when we dispose.
      if (gen == _speakGen) {
        await Future<void>.delayed(endGrace);
      }
      // A remote voice that has audibly started owns this utterance. Some
      // Android players do not emit `completed` reliably for cached/streamed
      // MP3, and long coach replies legitimately exceed the old 20 s timeout.
      // Returning false here would start device TTS over the same sentence,
      // which can sound like a male coach changes to a female coach midway.
      return (ok || started) && gen == _speakGen;
    } catch (_) {
      // Once audio was audible, never replay the utterance with a different
      // fallback voice after a decoder/network completion error.
      return started && gen == _speakGen;
    } finally {
      for (final StreamSubscription<Duration> sub in posSubs) {
        await sub.cancel();
      }
      posSubs.clear();
      if (identical(_speechPlayer, player)) {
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
    final Player? player = _speechPlayer;
    _speechPlayer = null;
    try {
      await player?.stop();
    } catch (_) {}
    try {
      await player?.dispose();
    } catch (_) {}
    try {
      await _cartoonTts.stop();
    } catch (_) {}
    try {
      await _liveTalking.interruptTalk();
    } catch (_) {}
    if (mounted && _coachSpeaking) {
      setState(() => _coachSpeaking = false);
    }
  }

  bool _mostlyEnglish(String line) {
    int latin = 0;
    int cjk = 0;
    for (final int code in line.codeUnits) {
      if ((code >= 0x41 && code <= 0x5a) || (code >= 0x61 && code <= 0x7a)) {
        latin++;
      } else if (code >= 0x4e00 && code <= 0x9fff) {
        cjk++;
      }
    }
    return latin >= 6 && latin >= cjk;
  }

  Future<void> _speakCoach(
    String text,
    LearningSettingsState settings, {
    String? ttsUrl,
    String? language,
  }) async {
    final String speak = text.trim();
    if (!mounted || !_started || speak.isEmpty) return;
    if (language == null &&
        speak.contains(RegExp(r'[\u4e00-\u9fff]')) &&
        speak.contains(RegExp(r'[A-Za-z]{3,}'))) {
      final List<String> chunks = speak
          .split(RegExp(r'(?<=[。！？.!?])\s*'))
          .map((String s) => s.trim())
          .where((String s) => s.isNotEmpty)
          .toList(growable: false);
      if (chunks.length > 1) {
        for (final String chunk in chunks) {
          if (!mounted || !_started) return;
          await _speakCoach(
            chunk,
            settings,
            ttsUrl: ttsUrl,
            language: _mostlyEnglish(chunk) ? 'en' : 'zh',
          );
        }
        return;
      }
    }
    final int gen = ++_speakGen;
    if (mounted) setState(() => _coachSpeaking = true);
    _beginDigitalMouth(speak);
    try {
      // LiveTalking's /human endpoint does not accept the selected TTS voice.
      // Letting it synthesize here can replace a male coach with its default
      // female voice. Keep the selected persona voice authoritative; realtime
      // lip-sync may render the avatar but must not take over speech audio.
      // Re-read selection at speak time (photo chat may open after a late tap).
      final DigitalHumanPersona persona = ref
          .read(learningSettingsProvider)
          .selectedDigitalHuman;
      final bool usesCloudVoice = _usesCloudVoice(persona);
      String? remote = ttsUrl;
      String provider = '';
      if (remote == null || remote.isEmpty) {
        try {
          final ({String url, String provider})? result =
              await _pipelineClient.synthesizeSpeechWithProvider(
            rawBaseUrl: settings.oralCoachPipelineUrl,
            text: speak,
            digitalHumanId: persona.id,
            ttsVoice: _coachVoice(persona),
            language: language ?? (_preferChineseReply ? 'zh' : 'en'),
            // Normal Q&A responsiveness is the priority. If cloud TTS cannot
            // produce first audio quickly, fall back to on-device speech;
            // lip-sync/high-fidelity voice must never hold the turn hostage.
            latencyBudget: const Duration(milliseconds: 1200),
          );
          if (gen != _speakGen) return;
          remote = result?.url;
          provider = result?.provider ?? '';
        } catch (_) {
          // Use device TTS if the voice service is unavailable.
        }
      }
      if (!mounted || !_started || gen != _speakGen) return;
      if (remote != null && remote.isNotEmpty) {
        setState(
          () => _voicePlaybackLabel = switch (provider) {
            'qwen-audio' => '阿里云陪练音色',
            'edge' => usesCloudVoice ? '备用音色 · Edge' : '中文音色 · Edge',
            _ => '在线音色',
          },
        );
        if (await _playRemoteTts(remote, gen: gen, sourceText: speak)) {
          return;
        }
      }
      if (!mounted || !_started || gen != _speakGen) return;
      setState(() => _voicePlaybackLabel = '流畅模式 · 本机音色');
      final bool chineseVoice =
          (language ?? (_preferChineseReply ? 'zh' : 'en')) == 'zh';
      await _configureLocalPersonaVoice(persona, chinese: chineseVoice);
      await _cartoonTts.awaitSpeakCompletion(true);
      if (!mounted || !_started || gen != _speakGen) return;
      await _cartoonTts.speak(speak).timeout(const Duration(seconds: 90));
      // OEM onDone often fires before the last syllable finishes.
      if (mounted && gen == _speakGen) {
        await Future<void>.delayed(pronunciationEndGraceFor(speak));
      }
    } catch (_) {
    } finally {
      if (gen == _speakGen) {
        _endDigitalMouth();
      }
      if (mounted && gen == _speakGen) {
        setState(() => _coachSpeaking = false);
        _encourageLearner();
      }
    }
  }

  /// Device TTS fallback: pick a gendered local voice + persona pitch/rate.
  Future<void> _configureLocalPersonaVoice(
    DigitalHumanPersona persona, {
    bool? chinese,
  }) async {
    final bool chineseVoice = chinese ?? _preferChineseReply;
    final String locale = persona.locale(chinese: chineseVoice);
    final String signature =
        '${persona.id}|$locale|${persona.localPitch}|${persona.localSpeechRate}';
    if (_configuredLocalVoiceSignature == signature) return;
    await _cartoonTts.setLanguage(locale);
    await _cartoonTts.setPitch(persona.localPitch);
    await _cartoonTts.setSpeechRate(persona.localSpeechRate);
    try {
      final dynamic raw = await _cartoonTts.getVoices;
      if (raw is! List) {
        return;
      }
      final String localeKey = locale.toLowerCase().replaceAll('_', '-');
      final String localePrefix = localeKey.split('-').first;
      final bool wantFemale = persona.isFemaleVoice;
      Map<String, String>? best;
      int bestScore = -1;
      for (final dynamic item in raw) {
        if (item is! Map) {
          continue;
        }
        final String name = '${item['name'] ?? ''}'.toLowerCase();
        final String voiceLocale = '${item['locale'] ?? ''}'
            .toLowerCase()
            .replaceAll('_', '-');
        if (voiceLocale.isEmpty && name.isEmpty) {
          continue;
        }
        int score = 0;
        if (voiceLocale == localeKey || name.contains(localeKey)) {
          score += 4;
        } else if (voiceLocale.startsWith(localePrefix) ||
            name.startsWith(localePrefix)) {
          score += 2;
        } else {
          continue;
        }
        final bool looksFemale = RegExp(
          r'female|woman|girl|aria|jenny|xiaoxiao|xiaoyi|sfg|language',
        ).hasMatch(name);
        final bool looksMale = RegExp(
          r'male|man|boy|guy|prabhat|yunxi|yunjian|tpd|x-m',
        ).hasMatch(name);
        if (wantFemale && looksFemale) {
          score += 3;
        } else if (!wantFemale && looksMale) {
          score += 3;
        } else if (wantFemale && looksMale) {
          score -= 2;
        } else if (!wantFemale && looksFemale) {
          score -= 2;
        }
        // Prefer neural / enhanced when available.
        if (name.contains('neural') || name.contains('enhanced')) {
          score += 1;
        }
        if (score > bestScore) {
          bestScore = score;
          best = <String, String>{
            'name': '${item['name'] ?? ''}',
            'locale': '${item['locale'] ?? locale}',
          };
        }
      }
      if (best != null && best['name']!.isNotEmpty) {
        await _cartoonTts.setVoice(best);
      }
      _configuredLocalVoiceSignature = signature;
    } catch (_) {
      _configuredLocalVoiceSignature = signature;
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
    _idleReminder.cancel();
    _openingPending = !_podcastPausedForQuestion && !_podcastPlaying;
    _scrollChatToEnd();
    unawaited(_consumeCoachQuotaIfNeeded());
    if (_usesVoicePipeline(settings)) {
      unawaited(_ensurePipelineSession(settings).catchError((Object _) {}));
    }
    if (_wantsLiveTalking(settings)) {
      unawaited(_ensureLiveTalking(settings).catchError((Object _) {}));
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
    if (_busy || _coachSpeaking || _openingPending) return;
    final LearningSettingsState settings = ref.read(learningSettingsProvider);
    if (widget.standalone) _saveHistory();
    setState(() {
      _activeScenario = scenario;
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
    if (_session != null && _usesVoicePipeline(settings)) {
      try {
        await _pipelineClient.updateContext(
          session: _session!,
          context: _videoContext(settings: settings),
        );
      } catch (_) {
        _session = null;
        _sessionPreparation = null;
      }
    }
    if (!mounted) return;
    if (widget.standalone) {
      await _restoreHistoryAndStart();
    } else {
      _startTopicConversation();
    }
  }

  void _armSessionClock() {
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
    try {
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
          final int remaining = _maxRecordingBytes - _recordingBytesWritten;
          if (remaining <= 0) {
            unawaited(_stopRecordingAndSend());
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
          if (!mounted) {
            return;
          }
          setState(() {
            _error = '录音中断';
            _recordingActive = false;
          });
        },
      );
      _recordingLimitTimer = Timer(
        const Duration(seconds: 45),
        () => unawaited(_stopRecordingAndSend()),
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
    _recordingLimitTimer?.cancel();
    _scheduleIdlePrompt();
    _recordingActive = false;
    if (mounted) {
      setState(() {
        _busy = true;
        _status = '正在理解你的话…';
      });
    }
    try {
      await _microphone?.stop();
    } catch (_) {}
    await _recordingSubscription?.cancel();
    _recordingSubscription = null;

    final int audioLength = _recordingBytesWritten & ~1;
    final Pcm16MonoAudio audio = Pcm16MonoAudio(
      bytes: _recordingBuffer.sublist(0, audioLength),
      sampleRate: Pcm16MonoAudio.expectedSampleRate,
    ).trimLeadingSilence();
    _recordingBytesWritten = 0;
    if (!mounted) return;
    if (!audio.hasSpeechEnergy) {
      if (mounted) {
        setState(() {
          _busy = false;
          _status = '没听清，请再说一次';
        });
      }
      return;
    }

    final LearningSettingsState settings = ref.read(learningSettingsProvider);
    final DateTime? startedAt = _sessionStartedAt;
    String? path;
    try {
      final Directory directory = await getTemporaryDirectory();
      path =
          '${directory.path}/oral-topic-${DateTime.now().microsecondsSinceEpoch}.wav';
      await File(path).writeAsBytes(audio.toWav(), flush: true);

      if (!mounted || startedAt != _sessionStartedAt) return;
      if (_usesVoicePipeline(settings)) {
        final int messageCount = _bubbles.length;
        try {
          await _runPipelineFreeTalk(settings: settings, audioPath: path);
          return;
        } catch (error) {
          if (!mounted || startedAt != _sessionStartedAt) return;
          if (mounted) {
            setState(() {
              _error = '管线暂不可用：${_pretty(error)} · 已用本地回复';
            });
          }
        }
        await _runLocalFreeTalk(
          settings: settings,
          addVoiceNote: _bubbles.length == messageCount,
        );
      } else {
        await _runLocalFreeTalk(settings: settings);
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = _pretty(error);
          _status = '本回合失败';
        });
      }
    } finally {
      if (path != null) {
        try {
          final File file = File(path);
          if (file.existsSync()) {
            await file.delete();
          }
        } catch (_) {}
      }
    }
  }

  Future<void> _runLocalFreeTalk({
    required LearningSettingsState settings,
    bool addVoiceNote = true,
  }) async {
    final String reply = _guidedCoachFallback(
      topic: _topicLabel,
      excerpt: widget.articleExcerpt,
      learner: '(voice note)',
    );
    if (mounted) {
      setState(() {
        if (addVoiceNote) {
          _bubbles.add(const _ChatBubble(role: 'user', text: '语音消息（暂无转写）'));
        }
        _bubbles.add(_ChatBubble(role: 'coach', text: reply));
        _busy = false;
        _status = '你可以开始说';
      });
      _scrollChatToEnd();
    }
    await _speakCoach(reply, settings);
    _resumeArticlePodcast();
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
    required String audioPath,
  }) async {
    await _ensurePipelineSession(settings);
    final OralCoachSession? session = _session;
    if (!mounted || !_started || session == null) {
      _clearBusy('点麦克风继续说');
      return;
    }

    final OralExpressionDiagnosis? pending = _pendingResay;
    if (pending != null) {
      // Resay path still needs draft text before rewriting the confirm prompt.
      final OralCoachDraftResult draft = await _pipelineClient.createDraft(
        session: session,
        audioPath: audioPath,
      );
      if (!mounted || !identical(_session, session)) {
        _clearBusy('点麦克风继续说');
        return;
      }
      final String confirmed = draft.transcript.trim();
      if (confirmed.isEmpty || confirmed == '(empty)') {
        setState(() {
          _busy = false;
          _status = '点麦克风重新录音';
        });
        return;
      }
      await _completePendingResay(
        settings: settings,
        session: session,
        draft: draft,
        confirmed: confirmed,
        pending: pending,
      );
      return;
    }

    // One-shot /turn: ASR + LLM in a single phone↔ECS round trip.
    setState(() {
      _busy = true;
      _status = '识别并思考中…';
    });
    final DigitalHumanPersona persona = settings.selectedDigitalHuman;
    final OralCoachTurnResult turn = await _pipelineClient.turn(
      session: session,
      audioPath: audioPath,
      digitalHumanId: persona.id,
      ttsVoice: _coachVoice(persona),
      replyLanguage: _preferChineseReply ? 'zh' : 'en',
      textOnly: true,
    );
    if (!mounted || !identical(_session, session)) {
      _clearBusy('点麦克风继续说');
      return;
    }
    final String confirmed = turn.transcript.trim();
    if (confirmed.isEmpty || confirmed == '(empty)') {
      setState(() {
        _busy = false;
        _status = '点麦克风重新录音';
      });
      return;
    }

    _updateReplyLanguageFromLearner(confirmed);
    setState(() {
      _busy = true;
      _status = '外教思考中…';
      _bubbles.add(_ChatBubble(role: 'user', text: confirmed));
    });
    _scrollChatToEnd();
    if (!mounted || !identical(_session, session)) return;
    widget.onConfirmedLearnerTurn?.call(confirmed);
    _difficulty = turn.difficulty;
    final OralExpressionDiagnosis? diagnosis =
        turn.diagnosis ??
        (transcriptLooksChineseHeavy(confirmed)
            ? OralExpressionDiagnosis.fallback(source: confirmed)
            : null);
    if (!_podcastPausedForQuestion && diagnosis != null && diagnosis.isUseful) {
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
    String speakText = preferEnglishCoachReply(
      rawSpeak,
      allowChinese: _preferChineseReply,
      topic: _topicLabel,
    );
    if (speakText.trim().isEmpty ||
        (_learnerSeemsStuck(confirmed) && speakText.length < 24)) {
      speakText = _guidedCoachFallback(
        topic: _topicLabel,
        excerpt: widget.articleExcerpt,
        learner: confirmed,
      );
    }
    final List<String> corrections = turn.corrections
        .map((String item) => item.trim())
        .where((String item) => item.isNotEmpty)
        .take(3)
        .toList(growable: false);

    _applyTurnReaction(
      corrections: corrections,
      pronunciation: turn.pronunciationOverall,
      learnerText: confirmed,
    );

    if (!mounted) return;
    setState(() {
      if (speakText.isNotEmpty) {
        _bubbles.add(_ChatBubble(role: 'coach', text: speakText));
      }
      if (corrections.isNotEmpty) {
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

    unawaited(_persistLearningTurn(turn));
    // Unlock mic before TTS so the learner can barge in / continue quickly.
    if (mounted && _started) {
      setState(() {
        _busy = false;
        _status = _readyStatus;
      });
    }
    unawaited(
      _speakCoach(
        speakText,
        settings,
        ttsUrl: speakText == rawSpeak ? turn.ttsUrl?.trim() : null,
      ).whenComplete(() {
        _resumeArticlePodcast();
        if (_isGuidedTutorLesson) {
          unawaited(_onGuidedLearnerTurnDone(confirmed));
        }
      }),
    );
  }

  Future<void> _completePendingResay({
    required LearningSettingsState settings,
    required OralCoachSession session,
    required OralCoachDraftResult draft,
    required String confirmed,
    required OralExpressionDiagnosis pending,
  }) async {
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
    if (!mounted || !identical(_session, session)) {
      _clearBusy('点麦克风继续说');
      return;
    }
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

  Future<void> _persistLearningTurn(OralCoachTurnResult turn) async {
    if (!mounted) return;
    if (turn.transcript.trim().isNotEmpty || turn.pronunciationOverall > 0) {
      ref.read(learningActivityProvider.notifier).recordOralTurn();
      setState(() {
        _questUtterances += 1;
        final double? overall = turn.pronunciationOverall;
        if (overall != null) _roundPronScores.add(overall);
      });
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
          'overall': turn.pronunciationOverall,
          'notes': turn.pronunciationNotes,
        },
      );
      if (turn.coachText.trim().isNotEmpty) {
        await api.appendLearningTurn(
          sessionId: sid,
          role: 'assistant',
          text: turn.coachText,
        );
      }
      final List<String> corrections = turn.corrections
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
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              ListTile(
                leading: Icon(
                  _liveSceneOn
                      ? Icons.videocam_off_rounded
                      : Icons.videocam_rounded,
                  color: Colors.white,
                ),
                title: Text(
                  _liveSceneOn ? '关闭场景直播' : '持续共享场景',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                subtitle: Text(
                  _liveSceneOn ? '停止摄像头，不再自动更新场景' : '打开摄像头，周期性告诉数字人眼前有什么',
                  style: const TextStyle(color: Colors.white70),
                ),
                onTap: () => Navigator.pop(
                  context,
                  _liveSceneOn ? 'stop_live' : 'start_live',
                ),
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
        );
      },
    );
    if (action == null || !mounted) return;
    if (action == 'start_live') {
      await _startLiveSceneShare();
      return;
    }
    if (action == 'stop_live') {
      await _stopLiveSceneShare();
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

  Future<void> _startLiveSceneShare() async {
    try {
      setState(() {
        _busy = true;
        _status = '正在打开摄像头…';
        _error = null;
      });
      await _liveSceneCamera.start(prefer: CameraLensDirection.back);
      if (!mounted) {
        await _liveSceneCamera.stop();
        return;
      }
      if (!_liveSceneCamera.isReady) {
        setState(() => _busy = false);
        return;
      }
      setState(() {
        _liveSceneOn = true;
        _busy = false;
        _status = '场景直播中 · 数字人会跟着眼前物品聊';
      });
      _liveSceneTimer?.cancel();
      _liveSceneTimer = Timer.periodic(const Duration(seconds: 5), (_) {
        unawaited(_refreshLiveSceneFrame());
      });
      await _refreshLiveSceneFrame(forceSpeak: true);
    } catch (error) {
      await _liveSceneCamera.stop();
      if (mounted) {
        setState(() {
          _liveSceneOn = false;
          _busy = false;
          _error = '场景直播失败：${_pretty(error)}';
        });
      }
    }
  }

  Future<void> _stopLiveSceneShare() async {
    _liveSceneTimer?.cancel();
    _liveSceneTimer = null;
    await _liveSceneCamera.stop();
    if (!mounted) return;
    setState(() {
      _liveSceneOn = false;
      _status = _sceneDescription.isEmpty ? '你可以开始说' : '场景直播已关闭';
    });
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

  Future<void> _refreshLiveSceneFrame({bool forceSpeak = false}) async {
    if (!_liveSceneOn || _busy || _recordingActive || _coachSpeaking) return;
    final String? path = await _liveSceneCamera.takeStillPath();
    if (path == null || !mounted) return;
    final LearningSettingsState settings = ref.read(learningSettingsProvider);
    try {
      final List<SceneWordLabel> raw = await ref
          .read(sceneWordRecognizerProvider)
          .recognize(path, settings: settings, limit: 8);
      final List<SceneWordLabel> labels = await _filterSceneLabels(raw);
      if (!mounted || !_liveSceneOn) return;
      final String description = ref
          .read(sceneWordRecognizerProvider)
          .buildSceneDescription(labels);
      final bool changed = description != _sceneDescription;
      setState(() {
        _sceneImagePath = path;
        _sceneLabels = labels;
        _sceneDescription = description;
      });
      if (!changed && !forceSpeak) return;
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
      if (forceSpeak && mounted) {
        final String nouns = labels
            .take(3)
            .map((SceneWordLabel item) => item.word)
            .join(', ');
        final String line = labels.isEmpty
            ? 'I can see your camera now. What is in front of you?'
            : 'I can see your live scene with $nouns. What are you looking at?';
        setState(() {
          _bubbles.add(_ChatBubble(role: 'coach', text: line));
          _status = '场景直播中';
        });
        _scrollChatToEnd();
        await _speakCoach(line, settings);
      }
    } catch (_) {
      // Keep streaming; transient ML failures are OK.
    }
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
    _holdPressed = true;
    if (_busy || _recordingActive) {
      return;
    }
    // Simplex only: tear down any leftover duplex room before hold-to-talk.
    if (_duplexLive || _liveKit.room != null) {
      await _stopDuplexMeter(flush: true);
      await _liveKit.disconnect();
      if (mounted) {
        setState(() {
          _duplexLive = false;
          _duplexLearnerSpeaking = false;
          _duplexAgentSpeaking = false;
          _duplexThinking = false;
        });
      }
    }
    if (_podcastPlaying) await _pauseArticlePodcast(forQuestion: true);
    if (_coachSpeaking) {
      await _interruptCoachSpeech();
    }
    if (!_started) {
      _startTopicConversation();
      if (!mounted || !_started) {
        _holdPressed = false;
        return;
      }
    }
    _idleReminder.cancel();
    await _startRecording();
    // Finger already up while mic permission / start was pending.
    if (!_holdPressed && _recordingActive) {
      await _stopRecordingAndSend();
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
    _podcastPausedForQuestion = false;
    await _pauseArticlePodcast();
    _idleReminder.cancel();
    if (!_started) return;
    if (_recordingActive) {
      await _stopRecordingAndSend();
    }
    if (!mounted || !_started) return;
    await _stopLiveSceneShare();
    _sessionTicker?.cancel();
    _sessionTicker = null;
    _sessionStartedAt = null;
    _liveTalkingPreparation = null;
    await _stopDuplexMeter(flush: true);
    await _liveTalking.disconnect();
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
      _liveRenderer = null;
      _liveConnected = false;
      _quotaConsumed = false;
      _busy = false;
      _coachSpeaking = false;
      _sessionLeft = _budget;
      _error = null;
      _status = '已结束 · 点麦克风重新开始';
    });
    _speakGen++;
    _saveHistory();
    await _cartoonTts.stop();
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
  Widget build(BuildContext context) {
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
        ),
      );
    });
    _preferChineseReply = ref.read(coachExplainStyleProvider).speaksChinese;
    final LearningSettingsState settings = ref.watch(learningSettingsProvider);
    final DigitalHumanPersona persona = settings.selectedDigitalHuman;
    final String orbHint = _recordingActive
        ? (_pendingResay != null ? '正在跟读地道英文…' : '正在听你说…')
        : (_busy
              ? '外教思考中…'
              : (_pendingResay != null
                    ? '按住再说一次'
                    : (_status.trim().isNotEmpty
                          ? _status
                          : (_started
                                ? _holdMicStatus
                                : (_isTutorQaMode
                                      ? '按住麦克风开始答疑'
                                      : '按住麦克风开始对话')))));
    final bool avatarSpeaking = _coachSpeaking || _duplexAgentSpeaking;
    final bool avatarThinking = _busy || (_duplexLive && _duplexThinking);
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
    final String stageLabel = _coachEncouraging
        ? '加油！'
        : (avatarSpeaking
              ? (useCartoonLips ? '数字人唇形…' : '外教在说…')
              : (avatarThinking
                    ? '外教思考中…'
                    : (avatarListening
                          ? '外教在听…'
                          : (useCartoonLips
                                ? '${persona.displayName} · 数字人'
                                : persona.displayName))));
    // Scheme 2: local cartoon atlas. LiveTalking only if cartoon is off.
    final Widget? liveVideo =
        (!useCartoonLips &&
            _wantsLiveTalking(settings) &&
            _liveConnected &&
            _liveRenderer != null)
        ? RTCVideoView(
            _liveRenderer!,
            objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
            mirror: false,
          )
        : null;

    final Widget avatarStage = Stack(
      fit: StackFit.expand,
      children: <Widget>[
        CoachAvatarStage(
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
          liveVideo: liveVideo,
          mouth: !avatarSpeaking
              ? CoachViseme.closed
              : (_mouthTimeline != null ? _coachMouth : null),
        ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[
                Color(0x33000000),
                Color(0x00000000),
                Color(0xCC14102A),
              ],
              stops: <double>[0, 0.45, 1],
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 8,
          child: Text(
            _sceneDescription.isNotEmpty
                ? '正在看你的真实场景 · $_topicLabel'
                : '内容由 AI 生成 · $_topicLabel',
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.55),
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Positioned(
          left: 12,
          top: 12,
          child: ActionChip(
            avatar: const Icon(Icons.swap_horiz_rounded, size: 18),
            label: const Text('换教练'),
            onPressed: _busy || _recordingActive || _coachSpeaking
                ? null
                : () => unawaited(_chooseCoach()),
          ),
        ),
        const Positioned(
          left: 12,
          top: 52,
          child: CoachExplainStyleSwitch(),
        ),
        if (_liveSceneOn ||
            (_sceneImagePath != null && File(_sceneImagePath!).existsSync()))
          Positioned(
            right: 12,
            top: 12,
            child: GestureDetector(
              onTap: () {
                if (_liveSceneOn) {
                  unawaited(_stopLiveSceneShare());
                  return;
                }
                final String? path = _sceneImagePath;
                if (path != null) {
                  unawaited(_presentScenePhoto(path));
                }
              },
              child: Container(
                width: 78,
                height: 104,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: _liveSceneOn
                        ? const Color(0xFF34D399)
                        : Colors.white.withValues(alpha: 0.7),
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
                    if (_liveSceneOn && _liveSceneCamera.controller != null)
                      CameraPreview(_liveSceneCamera.controller!)
                    else if (_sceneImagePath != null)
                      Image.file(File(_sceneImagePath!), fit: BoxFit.cover),
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: Container(
                        width: double.infinity,
                        color: const Color(0xAA111827),
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Text(
                          _liveSceneOn
                              ? '直播中'
                              : (_sceneLabels.isEmpty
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

    final Widget stage = widget.articleExcerpt.trim().isEmpty
        ? avatarStage
        : Stack(
            fit: StackFit.expand,
            children: [
              avatarStage,
              if (widget.articleExcerpt.trim().isNotEmpty)
                Positioned(
                  right: 18,
                  top: 16,
                  child: ActionChip(
                    avatar: Icon(
                      _podcastPlaying ? Icons.pause : Icons.headphones,
                    ),
                    label: Text(
                      _podcastPlaying
                          ? '暂停口播'
                          : (_podcastIndex > 0 &&
                                    _podcastIndex < _podcastLines.length
                                ? '继续口播'
                                : (widget.episodeId != null ? '视频口播' : '文章口播')),
                    ),
                    onPressed: () => unawaited(_openArticlePodcast()),
                  ),
                ),
            ],
          );

    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[
              Color(0xFF14102A),
              Color(0xFF2A1B4A),
              Color(0xFF1A1240),
              Color(0xFF0E0A22),
            ],
          ),
        ),
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            if (_hasTutorMaterial) {
              return _buildTutorClassroomLayout(
                constraints: constraints,
                stage: stage,
                persona: persona,
                orbHint: orbHint,
              );
            }
            final bool wide = constraints.maxWidth >= 800 && !widget.embedded;
            final Widget conversation = _buildLegacyCoachColumn(
              stage: wide ? null : stage,
              persona: persona,
              orbHint: orbHint,
            );
            if (!wide) return conversation;
            return Column(
              children: <Widget>[
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Expanded(flex: 2, child: stage),
                      Expanded(flex: 3, child: conversation),
                    ],
                  ),
                ),
                _buildHoldToTalkButton(),
              ],
            );
          },
        ),
      ),
    );
  }

  /// Left: courseware (top) + dialogue (bottom) · Right: call.
  Widget _buildTutorClassroomLayout({
    required BoxConstraints constraints,
    required Widget stage,
    required DigitalHumanPersona persona,
    required String orbHint,
  }) {
    final bool narrow = constraints.maxWidth < 700;
    final Widget callPane = stage;
    final Widget contentPane = Column(
      children: <Widget>[
        Expanded(flex: 7, child: _buildTutorCoursewarePane(persona)),
        Container(height: 1, color: Colors.white.withValues(alpha: 0.1)),
        Expanded(flex: 3, child: _buildTutorDialoguePane(persona)),
        _buildTutorMicDock(orbHint),
      ],
    );
    if (narrow) {
      return Column(
        children: <Widget>[
          Expanded(child: contentPane),
          SizedBox(
            height: (constraints.maxHeight * 0.28).clamp(150.0, 240.0),
            child: callPane,
          ),
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Expanded(child: contentPane),
        Container(width: 1, color: Colors.white.withValues(alpha: 0.1)),
        SizedBox(width: constraints.maxWidth * 0.38, child: callPane),
      ],
    );
  }

  Widget _buildTutorCoursewarePane(DigitalHumanPersona persona) {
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
          Padding(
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
          )
        else if (_tutorCorrections.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Text(
              '纠错：${_tutorCorrections.last}',
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: _tutorCartoonStyle(
                size: 15,
                color: const Color(0xFFFCA5A5),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildTutorDialoguePane(DigitalHumanPersona persona) {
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
              Text(
                '对话',
                style: _tutorCartoonStyle(
                  size: 14,
                  color: Colors.white.withValues(alpha: 0.72),
                ),
              ),
              const Spacer(),
              if (_started)
                Text(
                  _sessionClockLabel,
                  style: const TextStyle(color: Colors.white54, fontSize: 11),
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
              style: const TextStyle(color: Color(0xFFFFB4A8), fontSize: 11),
            ),
          ),
        Expanded(
          child: dialogue.isEmpty
              ? Center(
                  child: Text(
                    '对话会出现在这里',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.45),
                      fontSize: 13,
                    ),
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

  Widget _buildTutorMicDock(String orbHint) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Material(
            key: const ValueKey<String>('study-oral-coach-tutor-hold-to-talk'),
            color: const Color(0xFF6D28D9),
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTapDown: _busy ? null : (_) => unawaited(_onHoldStart()),
              onTapUp: _busy ? null : (_) => unawaited(_onHoldEnd()),
              onTapCancel: _busy ? null : () => unawaited(_onHoldEnd()),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Icon(
                      _recordingActive
                          ? Icons.graphic_eq_rounded
                          : Icons.mic_rounded,
                      color: Colors.white,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _recordingActive
                          ? '松开发送'
                          : (_pendingResay != null ? '按住再说一次' : '按住说话'),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            orbHint,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.72),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLegacyCoachColumn({
    required Widget? stage,
    required DigitalHumanPersona persona,
    required String orbHint,
  }) {
    return Column(
      children: <Widget>[
        if (stage != null)
          Expanded(flex: _podcastLines.isNotEmpty ? 2 : 3, child: stage),
        if (_podcastLines.isNotEmpty)
          Expanded(flex: 3, child: _buildPodcastScriptPane(persona)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          child: Row(
            children: <Widget>[
              const Expanded(
                child: Text('对话记录', style: TextStyle(color: Colors.white)),
              ),
              if (_coachMinutesLeft != null) ...<Widget>[
                _GlassChip(
                  onTap: null,
                  child: Text(
                    '陪练 ${_coachMinutesLeft!} 分',
                    style: const TextStyle(color: Colors.white70, fontSize: 11),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              _GlassChip(
                onTap: _showSceneSheet,
                child: Text(
                  _started ? _sessionClockLabel : '已结束',
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                ),
              ),
            ],
          ),
        ),
        if (_started)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 0),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '开口目标 $_questUtterances/$_questTargetUtterances',
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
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
              style: const TextStyle(
                color: Color(0xFFFFB4A8),
                fontSize: 11,
                height: 1.3,
              ),
            ),
          ),
        Expanded(
          flex: 4,
          child: _bubbles.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                    child: Text(
                      _activeScenario != null && _activeScenario!.isTutorQa
                          ? '随时问伴读：按住麦克风轮流提问。可问词义、语法、用法或怎么说；伴读简短解答、轻纠错后再轮到你。'
                          : (_activeScenario != null &&
                                    _activeScenario!.isFreeChat
                                ? '自由闲聊模式：随便用英语聊日常。点上方时钟可换情景；点相机可共享眼前场景。'
                                : (_activeScenario != null &&
                                          !_activeScenario!.isVideoGrounded
                                      ? '数字人将主动教你「${_activeScenario!.title}」情景对话。点上方时钟可换场景。'
                                      : (_talkTopics.isEmpty
                                          ? 'Hi~ 我会先读字幕，再围绕“$_topicLabel”生成口语问答。'
                                          : '已准备 ${_talkTopics.length} 个口语话题，点下方话题或按住麦克风说话。'))),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.78),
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
                      color: active
                          ? Colors.white
                          : Colors.white.withValues(alpha: 0.88),
                    ),
                  ),
                  backgroundColor: active
                      ? const Color(0xFF5B3FD4)
                      : Colors.white.withValues(alpha: 0.12),
                  side: BorderSide(color: Colors.white.withValues(alpha: 0.18)),
                  onPressed: _busy
                      ? null
                      : () => unawaited(_askPreparedTopic(index)),
                );
              },
            ),
          ),
        if (stage != null) _buildHoldToTalkButton(),
        if (_voicePlaybackLabel case final String label)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              label,
              style: const TextStyle(color: Colors.white70, fontSize: 11),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            orbHint,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.78),
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(28, 10, 28, 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              _DockRoundButton(
                label: _liveSceneOn ? '关闭相机' : '相机',
                icon: _liveSceneOn
                    ? Icons.videocam_rounded
                    : Icons.photo_camera_outlined,
                active: _liveSceneOn,
                onTap: _liveSceneOn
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
                  label: '卡壳',
                  icon: Icons.lightbulb_outline_rounded,
                  onTap: _busy ? null : () => unawaited(_requestStuckHint()),
                ),
              // Bottom dock is the only mic; center orb was removed as duplicate.
              Listener(
                key: const ValueKey<String>('study-oral-coach-mic-legacy'),
                behavior: HitTestBehavior.opaque,
                onPointerDown: _busy ? null : (_) => unawaited(_onHoldStart()),
                onPointerUp: _busy ? null : (_) => unawaited(_onHoldEnd()),
                onPointerCancel: _busy ? null : (_) => unawaited(_onHoldEnd()),
                child: _DockRoundButton(
                  label: _recordingActive
                      ? '松开'
                      : (_pendingResay != null ? '再说' : '说话'),
                  icon: _recordingActive
                      ? Icons.graphic_eq_rounded
                      : Icons.mic_rounded,
                  active: _recordingActive,
                  onTap: null,
                ),
              ),
              _DockRoundButton(
                label: '结束',
                icon: Icons.call_end_rounded,
                danger: true,
                onTap: () => unawaited(_hangUp()),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildHoldToTalkButton() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
      child: Material(
        key: const ValueKey<String>('study-oral-coach-hold-to-talk'),
        color: const Color(0xFF6D28D9),
        borderRadius: BorderRadius.circular(16),
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _busy ? null : (_) => unawaited(_onHoldStart()),
          onPointerUp: (_) => unawaited(_onHoldEnd()),
          onPointerCancel: (_) => unawaited(_onHoldEnd()),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 14,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Icon(
                  _recordingActive
                      ? Icons.graphic_eq_rounded
                      : Icons.mic_rounded,
                  color: Colors.white,
                ),
                const SizedBox(width: 8),
                Text(
                  _recordingActive
                      ? '松开发送'
                      : (_pendingResay != null ? '按住再说一次' : '按住说话'),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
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
      shadows: <Shadow>[
        Shadow(
          color: Colors.black.withValues(alpha: 0.28),
          offset: const Offset(0, 2),
          blurRadius: 6,
        ),
      ],
    );
  }

  Widget _buildPodcastScriptPane(DigitalHumanPersona persona) {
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
        color: Colors.white.withValues(alpha: 0.05),
        border: Border(
          right: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
          bottom: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Row(
              children: <Widget>[
                Icon(
                  Icons.headphones,
                  size: 18,
                  color: Colors.white.withValues(alpha: 0.85),
                ),
                const SizedBox(width: 8),
                Text(
                  _podcastSingleHost ? '口播稿 · 单人' : '口播稿 · 双人',
                  style: _tutorCartoonStyle(
                    size: 15,
                    color: Colors.white.withValues(alpha: 0.9),
                    weight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                Text(
                  '${_podcastLines.isEmpty ? 0 : speakingIndex + 1}/${_podcastLines.length}',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.55),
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
                    color: active
                        ? const Color(0xFF6D28D9).withValues(alpha: 0.35)
                        : Colors.white.withValues(alpha: 0.04),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: active
                          ? const Color(0xFFA78BFA)
                          : Colors.white.withValues(alpha: 0.08),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '$speaker · ${index + 1}',
                        style: TextStyle(
                          color: active
                              ? const Color(0xFFE9D5FF)
                              : Colors.white54,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        segment.text,
                        style: TextStyle(
                          color: Colors.white.withValues(
                            alpha: active ? 0.96 : 0.78,
                          ),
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
    final TutorLessonStep current = _tutorStep ?? TutorLessonStep.intro;
    final ({String title, String prompt, String hint}) q = _tutorOneQuestion();
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        border: Border(
          right: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
          bottom: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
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
                                  ? const Color(0xFFA78BFA)
                                  : const Color(0xFF34D399))
                            : Colors.white24,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              '第 ${current.index1}/6 步 · ${q.title}',
              style: _tutorCartoonStyle(
                size: 16,
                color: Colors.white.withValues(alpha: 0.78),
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  child: Text(
                    q.prompt,
                    textAlign: TextAlign.center,
                    style: _tutorCartoonStyle(
                      size: current == TutorLessonStep.summary ? 44 : 30,
                      color: current == TutorLessonStep.summary
                          ? const Color(0xFF34D399)
                          : Colors.white,
                      letterSpacing: 0.6,
                      height: 1.4,
                    ),
                  ),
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
                  icon: const Icon(
                    Icons.auto_awesome_outlined,
                    color: Color(0xFFC4B5FD),
                    size: 18,
                  ),
                  label: Text(
                    '语法拆分',
                    style: _tutorCartoonStyle(
                      size: 14,
                      color: const Color(0xFFC4B5FD),
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 10),
            Text(
              q.hint,
              textAlign: TextAlign.center,
              style: _tutorCartoonStyle(
                size: 17,
                color: Colors.white.withValues(alpha: 0.75),
                letterSpacing: 0.3,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GlassChip extends StatelessWidget {
  const _GlassChip({required this.child, this.onTap});

  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: child,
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
    final Color fill = danger
        ? const Color(0x66B42318)
        : active
        ? const Color(0xFF7C5CFF)
        : Colors.white.withValues(alpha: 0.12);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Material(
          color: fill,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(
              width: 48,
              height: 48,
              child: Icon(
                icon,
                color: danger ? const Color(0xFFFF8A80) : Colors.white,
                size: 22,
              ),
            ),
          ),
        ),
        const SizedBox(height: 3),
        Text(
          label,
          style: const TextStyle(color: Colors.white70, fontSize: 11),
        ),
      ],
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
              backgroundColor: const Color(0xFF5B3FD4),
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
                        color: Colors.white.withValues(alpha: 0.45),
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                Container(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
                  decoration: BoxDecoration(
                    color: mine
                        ? const Color(0xFF5140A0)
                        : const Color(0xFF302842),
                    borderRadius: BorderRadius.only(
                      topLeft: Radius.circular(mine ? 14 : 4),
                      topRight: Radius.circular(mine ? 4 : 14),
                      bottomLeft: const Radius.circular(14),
                      bottomRight: const Radius.circular(14),
                    ),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.10),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        body,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          height: 1.4,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          _BubbleAction(
                            icon: Icons.translate_rounded,
                            onTap: onToggleZh,
                          ),
                          if (!mine)
                            _BubbleAction(
                              icon: Icons.copy_rounded,
                              onTap: onCopy,
                            ),
                          _BubbleAction(
                            icon: Icons.volume_up_rounded,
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
  const _BubbleAction({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Icon(
          icon,
          size: 16,
          color: Colors.white.withValues(alpha: 0.55),
        ),
      ),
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
