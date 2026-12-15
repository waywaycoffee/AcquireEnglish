import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../constants/feature_flags.dart';
import '../../authentication/presentation/account_storage.dart';
import '../../authentication/presentation/auth_session.dart';
import '../../daily_path/data/today_journey_store.dart';
import '../../learn_loop/data/learn_loop_client.dart';
import '../../player/domain/pronunciation_assessment.dart';
import '../../player/presentation/widgets/pronunciation_assessment_dialog.dart';
import '../../ai_tutor/presentation/companion_course_chrome.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../shared/data/aliyun_speech_service.dart';
import '../../shared/data/word_pronunciation_service.dart';
import '../../words/domain/vocab_card_kind.dart';
import '../../words/presentation/word_book_provider.dart';
import '../../words/presentation/word_clip_launch.dart';
import '../data/coach_english_voices.dart';
import '../data/digital_human_catalog.dart';
import '../data/guided_lesson_client.dart';
import '../data/oral_coach_pipeline_client.dart';
import '../domain/coach_animation_timeline.dart';
import '../domain/coach_explain_style.dart';
import '../domain/face_grid_expression.dart';
import '../domain/guided_lesson.dart';
import 'coach_explain_style_provider.dart';
import 'guided_lesson_score_celebration.dart';
import 'widgets/word_phoneme_hint.dart';
import 'widgets/companion_dh_face.dart';
import 'widgets/mia_face.dart';
import '../domain/mia_speech.dart';
import 'widgets/photo_express_sheet.dart';

/// Full-screen invoke layer for material-anchored digital-human lessons (PRD).
///
/// When [scriptId] is omitted, the layer first asks ECS to generate a
/// material-specific basic lesson (`/api/learn-loop/lessons/basic`) so callers
/// do not fall through to the same seed script (`reading_generic_v1` etc.).
///
/// Product default is press-and-hold / simplex; full-duplex is gated by
/// [digitalHumanFullDuplexEnabled].
Future<void> showGuidedLessonLayer(
  BuildContext context, {
  required String materialType,
  required String materialId,
  String mode = 'simplex',
  String? scriptId,
  String extraContext = '',
  List<String> words = const <String>[],
  bool preferGenerated = true,
}) {
  final String resolvedMode =
      digitalHumanFullDuplexEnabled && mode == 'duplex' ? 'duplex' : 'simplex';
  return showGeneralDialog<void>(
    context: context,
    barrierColor: Colors.black54,
    pageBuilder: (
      BuildContext ctx,
      Animation<double> a1,
      Animation<double> a2,
    ) {
      return GuidedLessonLayer(
        materialType: materialType,
        materialId: materialId,
        mode: resolvedMode,
        scriptId: scriptId,
        extraContext: extraContext,
        words: words,
        preferGenerated: preferGenerated,
      );
    },
  );
}

class GuidedLessonLayer extends ConsumerStatefulWidget {
  const GuidedLessonLayer({
    required this.materialType,
    required this.materialId,
    this.mode = 'simplex',
    this.scriptId,
    this.extraContext = '',
    this.words = const <String>[],
    this.preferGenerated = true,
    super.key,
  });

  final String materialType;
  final String materialId;
  final String mode;
  final String? scriptId;

  /// Passage / gloss / phrase text so ECS can generate a non-generic script.
  final String extraContext;
  final List<String> words;

  /// When true and [scriptId] is empty, generate via learn-loop basic lesson.
  final bool preferGenerated;

  @override
  ConsumerState<GuidedLessonLayer> createState() => _GuidedLessonLayerState();
}

class _GuidedLessonLayerState extends ConsumerState<GuidedLessonLayer> {
  DhGuideState _state = DhGuideState.loading;
  String? _error;
  DhScript? _script;
  DhSession? _session;
  int _index = 0;
  String? _lastScoreLabel;
  final TextEditingController _duplexInput = TextEditingController();
  String _pullbackHint = '';
  bool _degraded = false;
  String _playbackMode = '';
  bool _speaking = false;
  bool _advancing = false;
  Map<String, dynamic>? _todayAfter;
  final Set<String> _favoritedWords = <String>{};
  final Set<String> _favoritedSentences = <String>{};

  final _mia = MiaSpeech();
  final ValueNotifier<CoachViseme> _coachMouth = ValueNotifier<CoachViseme>(CoachViseme.closed);
  CoachAnimationTimeline? _mouthTimeline;
  DateTime? _mouthClockStart;
  Timer? _mouthTicker;
  Timer? _mouthStartFallback;
  String? _mouthSpeechText;
  bool _mouthRebased = false;
  bool _mouthAwaitingAudio = false;
  int _speakGen = 0;

  /// 诊断：讲解层整条说话链路此前没有任何日志，失败全靠静默吞异常。
  /// 这里只打 debug 日志，release 包不输出。
  final DateTime _dhOpenedAt = DateTime.now();
  Timer? _speakWatchdog;
  String _speakSeq = '';
  int _speakStartMs = 0;

  void _dhLog(String tag, String message) {
    if (!kDebugMode) return;
    final int ms = DateTime.now().difference(_dhOpenedAt).inMilliseconds;
    debugPrint('[DH +${ms}ms] $tag: $message');
  }

  /// B/C: text → CosyVoice/GPU MP3 URL (memory). Survives the lesson session.
  final Map<String, String> _speechUrlCache = <String, String>{};
  final Set<String> _speechWarmInflight = <String>{};

  /// D: skip GPU pipeline briefly after a miss so ECS cache stays primary.
  DateTime? _gpuTtsCooldownUntil;

  /// One-shot celebrate / encourage after follow-read scoring.
  CoachMotion? _scoreReaction;
  Timer? _scoreReactionTimer;

  /// 对错反馈直接钉在脸上的表情。评分弹窗会盖住主图，所以弹窗关掉之后
  /// 再单独闪一次，让学员真的在主头像上看到"欣喜 / 再接再厉"。
  FaceExpression? _reactionFace;
  Timer? _reactionFaceTimer;

  /// TTS 文案意图表情（提问→expect、规律→aha…），讲解时别只剩 demo。
  FaceExpression? _speechFaceHint;

  @override
  void initState() {
    super.initState();
    unawaited(MiaDictionary.warm());
    unawaited(_boot());
  }

  /// Hold celebrate (pass / high score) or encourage (fail) atlas cell.
  void _playScoreReaction({required bool passed}) {
    _scoreReactionTimer?.cancel();
    final CoachMotion motion = coachFollowReadReactionMotion(passed: passed);
    if (!mounted) {
      _scoreReaction = motion;
      return;
    }
    setState(() => _scoreReaction = motion);
    // Keep pose through the score dialog (~1.6s) without idle 60fps loops.
    _scoreReactionTimer = Timer(const Duration(milliseconds: 1800), () {
      if (!mounted) return;
      if (_scoreReaction == motion) {
        setState(() => _scoreReaction = null);
      }
    });
  }

  /// 在主头像上闪一次对错表情：答对给欣喜（高分先 `aha` 再落到笑），
  /// 答错给安抚。评分弹窗期间主图被遮罩盖住，所以要等弹窗关闭后再调。
  void _flashReaction({required bool passed, required double score}) {
    _reactionFaceTimer?.cancel();
    if (!mounted) {
      return;
    }
    if (!passed || score < 70) {
      setState(() => _reactionFace = FaceExpression.empathy);
      _reactionFaceTimer = Timer(const Duration(milliseconds: 1800), () {
        if (mounted && _reactionFace == FaceExpression.empathy) {
          setState(() => _reactionFace = null);
        }
      });
      return;
    }
    final bool strong = score >= 90;
    setState(() => _reactionFace =
        strong ? FaceExpression.aha : FaceExpression.praise);
    _reactionFaceTimer = Timer(
      Duration(milliseconds: strong ? 700 : 1400),
      () {
        if (!mounted) {
          return;
        }
        setState(() => _reactionFace = FaceExpression.praise);
        _reactionFaceTimer = Timer(const Duration(milliseconds: 1200), () {
          if (mounted && _reactionFace == FaceExpression.praise) {
            setState(() => _reactionFace = null);
          }
        });
      },
    );
  }

  @override
  void dispose() {
    _mouthTicker?.cancel();
    _mouthStartFallback?.cancel();
    _speakWatchdog?.cancel();
    _scoreReactionTimer?.cancel();
    _reactionFaceTimer?.cancel();
    _speakGen++;
    _coachMouth.dispose();
    _duplexInput.dispose();
    super.dispose();
  }

  /// Drive open/wide/rounded mouth beats while TTS speaks.
  ///
  /// Clock arms only when audio actually starts — cloud URL resolve can take
  /// seconds; running the estimate during silence finishes the mouth early.
  void _beginDigitalMouth(String text, {required bool deviceTts, Duration? estimated}) {
    final String speak = text.trim();
    if (speak.isEmpty) return;
    final Duration dur =
        estimated ??
        Duration(milliseconds: (speak.length * 55).clamp(800, 12000));
    _mouthTimeline = CoachAnimationTimeline.estimate(speak, dur);
    _mia.prepare(speak);
    _mouthSpeechText = speak;
    _mouthRebased = false;
    _mouthAwaitingAudio = true;
    _mouthClockStart = null;
    _mouthTicker?.cancel();
    _mouthStartFallback?.cancel();
    final FaceExpression? hint =
        _reactionFace == null ? speakingFaceHint(speak) : null;
    setState(() {
      _coachMouth.value = CoachViseme.closed;
      _speechFaceHint = hint;
    });
    if (!deviceTts) return;
    // Device TTS may never emit duration — start estimated beats shortly.
    _mouthStartFallback = Timer(const Duration(milliseconds: 280), () {
      if (!mounted || !_mouthAwaitingAudio) return;
      _armDigitalMouthClock();
    });
  }

  void _armDigitalMouthClock() {
    if (!mounted || _mouthTimeline == null) return;
    _dhLog('mouth', '时钟启动 awaitingAudio=$_mouthAwaitingAudio rebased=$_mouthRebased');
    _mouthAwaitingAudio = false;
    _mouthStartFallback?.cancel();
    _mouthStartFallback = null;
    _mouthClockStart = DateTime.now();
    _mouthTicker?.cancel();
    _mouthTicker = Timer.periodic(const Duration(milliseconds: 50), (_) {
      if (!mounted || _mouthTimeline == null || _mouthClockStart == null) {
        return;
      }
      final CoachViseme next = _mouthTimeline!.mouthAt(
        DateTime.now().difference(_mouthClockStart!),
        playing: true,
      );
      _coachMouth.value = next;
    });
  }

  void _onTtsWordProgress(String text, int start, int end, String word) {
    _mia.word(start);
    if (_mouthAwaitingAudio) {
      _armDigitalMouthClock();
    }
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

  void _rebaseDigitalMouthToDuration(Duration audioDuration) {
    final String? text = _mouthSpeechText;
    if (text == null || audioDuration <= Duration.zero || _mouthRebased) {
      return;
    }
    _mia.duration(audioDuration);
    _mouthRebased = true;
    _mouthTimeline = CoachAnimationTimeline.estimate(text, audioDuration);
  }

  void _onAudioPosition(Duration pos) {
    _mia.position(pos);
    if (_mouthAwaitingAudio && pos > Duration.zero) {
      _armDigitalMouthClock();
    }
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
  }

  void _endDigitalMouth() {
    _mia.stop();
    _mouthTicker?.cancel();
    _mouthTicker = null;
    _mouthStartFallback?.cancel();
    _mouthStartFallback = null;
    _mouthTimeline = null;
    _mouthClockStart = null;
    _mouthSpeechText = null;
    _mouthRebased = false;
    _mouthAwaitingAudio = false;
    if (!mounted) {
      return;
    }
    setState(() {
      _coachMouth.value = CoachViseme.closed;
      _speechFaceHint = null;
    });
  }

  Future<void> _abortSpeech() async {
    _speakGen++;
    _endDigitalMouth();
    try {
      await ref.read(wordPronunciationServiceProvider).stop();
    } catch (_) {}
    if (mounted) setState(() => _speaking = false);
  }

  void _closeLayer() {
    unawaited(_abortSpeech());
    Navigator.of(context).pop();
  }

  GuidedLessonClient _client() {
    return GuidedLessonClient(
      apiBaseUrl: ref.read(learningSettingsProvider).resolvedCloudApiBaseUrl,
      authToken: ref.read(authSessionProvider).accessToken,
    );
  }

  LearnLoopClient _loop() => LearnLoopClient(
        apiBaseUrl: ref.read(learningSettingsProvider).resolvedCloudApiBaseUrl,
        authToken: ref.read(authSessionProvider).accessToken,
      );

  /// Prefer a freshly generated (or cached-for-today) basic lesson so every
  /// content entry does not speak the same seed narration.
  Future<String?> _resolveGeneratedScriptId() async {
    if (!widget.preferGenerated) return null;
    final String explicit = (widget.scriptId ?? '').trim();
    if (explicit.isNotEmpty) return explicit;
    final String token = ref.read(authSessionProvider).accessToken.trim();
    if (token.isEmpty) return null;

    final String mid = widget.materialId.trim();
    final String mtype =
        widget.materialType.trim().isEmpty ? 'chunk' : widget.materialType.trim();
    final List<String> words = widget.words
        .map((String w) => w.trim())
        .where((String w) => w.isNotEmpty)
        .take(8)
        .toList(growable: false);
    final String context = widget.extraContext.trim();
    final CoachExplainStyle style = ref.read(coachExplainStyleProvider);
    try {
      final Map<String, dynamic> lesson = await _loop().createBasicLesson(
        materialType: mtype,
        materialId: mtype == 'tapbook' && context.isNotEmpty
            ? guidedPageKey(mid, context)
            : mid.isEmpty ? 'guided' : mid,
        words: words.isNotEmpty
            ? words
            : (mtype == 'word' && mid.isNotEmpty
                ? mid
                    .split(RegExp(r'[+,]'))
                    .map((String w) => w.trim())
                    .where((String w) => w.isNotEmpty)
                    .toList(growable: false)
                : const <String>[]),
        extraContext: context.isEmpty
            ? (style.speaksChinese
                ? '素材 $mtype/$mid 的数字人精讲；请围绕真实学习内容出课，不要用与素材无关的通用套话。'
                : 'Digital-human lesson for material $mtype/$mid. '
                    'Stay grounded in the real study content; no generic filler. '
                    'English-only teacher narration, board, and prompts.')
            : context,
        forceRegenerate: false,
        // Skip pregen CosyVoice at boot — cold synth was ~10s before first speak.
        withTts: false,
        startSession: false,
        explainStyle: style.storageValue,
      );
      final String sid =
          '${lesson['script_id'] ?? lesson['lesson_id'] ?? ''}'.trim();
      _dhLog('boot', '生成脚本 sid=${sid.isEmpty ? '空' : sid}');
      return sid.isEmpty ? null : sid;
    } catch (e) {
      _dhLog('boot', '生成脚本失败：$e');
      // Fall through to published seed scripts.
      return null;
    }
  }

  Future<void> _boot() async {
    setState(() {
      _state = DhGuideState.loading;
      _error = null;
    });
    try {
      final String? generatedId = await _resolveGeneratedScriptId();
      if (!mounted) return;
      final GuidedLessonStartResult result = await _client().startSession(
        materialType: widget.materialType,
        materialId: widget.materialId,
        mode: widget.mode,
        scriptId: generatedId ?? widget.scriptId,
      );
      if (!mounted) return;
      DhScript script = result.script;
      if (wantsPhotoFreeExpress(
        materialType: widget.materialType,
        materialId: widget.materialId,
        extraContext: widget.extraContext,
      )) {
        script = ensurePhotoFreeExpressSegment(
          script,
          words: widget.words,
          chineseTeacher: !_englishOnlyTeacher,
        );
      }
      setState(() {
        _script = script;
        _session = result.session;
        _index = 0;
        _degraded = result.degraded;
        _playbackMode = result.playbackMode;
        _state = result.degraded ? DhGuideState.degraded : DhGuideState.explaining;
      });
      _dhLog(
        'boot',
        '会话就绪 degraded=${result.degraded} '
        'playback=${result.playbackMode.isEmpty ? '-' : result.playbackMode} '
        '段数=${script.segments.length} '
        '首段 kind=${script.segments.isEmpty ? '-' : script.segments.first.kind} '
        '首段旁白字数=${script.segments.isEmpty ? 0 : script.segments.first.narration.trim().length}',
      );
      if (script.segments.isEmpty) {
        _dhLog('boot', '脚本没有段，讲解不会开讲');
      }
      // Prefetch persona CosyVoice MP3s into ECS+memory cache while UI paints.
      _warmPersonaSpeechCache(script);
      unawaited(_speakNarration());
    } on GuidedLessonQuotaException catch (e) {
      _dhLog('boot', '配额不足：${e.message}');
      if (!mounted) return;
      setState(() {
        _state = DhGuideState.pendingAnchor;
        _error = e.message;
      });
    } catch (e, st) {
      _dhLog('boot', '启动会话失败：$e\n${st.toString().split('\n').first}');
      if (!mounted) return;
      setState(() {
        _state = DhGuideState.pendingAnchor;
        _error = '该素材暂无讲解脚本，或需要先登录。';
      });
    }
  }

  DhSegment? get _current {
    final DhScript? script = _script;
    if (script == null || script.segments.isEmpty) return null;
    if (_index < 0 || _index >= script.segments.length) return null;
    return script.segments[_index];
  }

  Future<void> _advance({double? score, bool? passed}) async {
    if (_advancing) return;
    _advancing = true;
    try {
      await _completeCurrent(score, passed);
    } finally {
      _advancing = false;
    }
  }

  Future<void> _completeCurrent(double? score, bool? passed) async {
    final DhSegment? seg = _current;
    final DhSession? session = _session;
    if (seg == null || session == null) return;
    if (_speaking) {
      await _abortSpeech();
    }
    try {
      final DhSession updated = await _client().completeNode(
        sessionId: session.sessionId,
        nodeId: seg.nodeId,
        score: score,
        isPassed: passed,
      );
      if (!mounted) return;
      final int next = _index + 1;
      if (next >= (_script?.segments.length ?? 0)) {
        setState(() {
          _session = updated;
          _state = DhGuideState.finished;
          _lastScoreLabel = score == null
              ? null
              : _coachFeedbackLine(score, passed: passed);
        });
        unawaited(
          TodayJourneyStore(
            ref.read(studyAccountProvider),
            DateTime.now(),
          ).markOralTrackDone(),
        );
        unawaited(_emitBasicLessonComplete());
        unawaited(_loadTodayAfterFinish());
        return;
      }
      setState(() {
        _session = updated;
        _index = next;
        _state = DhGuideState.explaining;
        _lastScoreLabel = score == null
            ? null
            : _coachFeedbackLine(score, passed: passed);
        _pullbackHint = '';
      });
      _prefetchAround(next);
      unawaited(_speakNarration());
    } catch (_) {
      // Offline / error: still advance locally so the outline can finish.
      final int next = _index + 1;
      if (!mounted) return;
      if (next >= (_script?.segments.length ?? 0)) {
        setState(() => _state = DhGuideState.finished);
        unawaited(_loadTodayAfterFinish());
      } else {
        setState(() {
          _index = next;
          _state = DhGuideState.explaining;
        });
        _prefetchAround(next);
        unawaited(_speakNarration());
      }
    }
  }

  bool get _englishOnlyTeacher =>
      !ref.read(coachExplainStyleProvider).speaksChinese;

  String _coachFeedbackLine(
    double score, {
    bool? passed,
    String channel = 'speech',
  }) {
    final bool en = _englishOnlyTeacher;
    if (channel == 'choice') {
      if (passed == true) {
        return en ? 'Correct — nice pick. Let’s keep going.' : '选对了，我们继续。';
      }
      return en
          ? 'Not this one — check the options and try again next time.'
          : '这次没选对，记住正确选项，我们继续。';
    }
    if (channel == 'translate') {
      if (passed == true) {
        return en
            ? 'Solid translation — let’s move on.'
            : '译文到位，我们继续下一段。';
      }
      return en
          ? 'Close — compare with the model English and try again next time.'
          : '还差一点，对照标准译文再记一下，我们继续。';
    }
    if (passed == true || score >= 85) {
      return en
          ? 'That sounded natural — nice work! Let’s keep going.'
          : '说得很自然，我们继续下一段。';
    }
    if (score >= 70) {
      return en
          ? 'Good try! One more smooth pass and it’ll feel easy.'
          : '不错，再跟老师多练一口就会更顺。';
    }
    return en
        ? 'No stress — listen to the model, then say it in your own voice.'
        : '没关系，先听示范，再用自己的话说一遍。';
  }

  Future<void> _loadTodayAfterFinish() async {
    try {
      final Map<String, dynamic> today = await LearnLoopClient(
        apiBaseUrl: ref.read(learningSettingsProvider).resolvedCloudApiBaseUrl,
        authToken: ref.read(authSessionProvider).accessToken,
      ).today();
      if (!mounted) return;
      setState(() => _todayAfter = today);
    } catch (_) {}
  }

  Future<void> _emitBasicLessonComplete() async {
    final DhScript? script = _script;
    final DhSession? session = _session;
    if (script == null) return;
    final String sid = script.scriptId;
    // Generated basic lessons use ids like basic_xxxxxxxx.
    if (!sid.startsWith('basic_')) return;
    try {
      await LearnLoopClient(
        apiBaseUrl: ref.read(learningSettingsProvider).resolvedCloudApiBaseUrl,
        authToken: ref.read(authSessionProvider).accessToken,
      ).postEvent(
        module: 'tutor',
        eventType: 'basic_lesson_complete',
        eventId: 'basic_done_${session?.sessionId ?? sid}',
        payload: <String, Object?>{
          'lesson_id': sid,
          'script_id': sid,
          'material_id': script.materialId,
          'material_type': script.materialType,
          'session_id': session?.sessionId ?? '',
        },
      );
    } catch (_) {}
  }

  String _ttsLanguageFor(String text) {
    if (_englishOnlyTeacher) {
      // Pure foreign path: keep device TTS on English even if a gloss leaks in.
      return 'en-US';
    }
    return RegExp(r'[\u4e00-\u9fff]').hasMatch(text) ? 'zh-CN' : 'en-US';
  }

  /// One timbre for this line. Chinese beats stay on a bilingual speaker so
  /// an English-only persona voice does not hand the Han span to another voice.
  String _speechVoiceFor(String text) {
    final DhSegment? seg = _current;
    final bool lessonIsChinese = seg != null &&
        RegExp(r'[\u4e00-\u9fff]').hasMatch(seg.narration);
    return lessonSpeechVoice(
      persona: _selectedPersona,
      text: text,
      sameSpeakerAsChinese: lessonIsChinese,
    );
  }

  DigitalHumanPersona get _selectedPersona =>
      ref.read(learningSettingsProvider).selectedDigitalHuman;

  List<String> _speechLinesForSegment(DhSegment seg) {
    final List<String> lines = <String>[];
    final String narration = seg.narration.trim();
    if (narration.length >= 4) lines.add(narration);
    final DhQuestion? q = seg.question;
    final bool skipDemo = seg.isExpressTurn ||
        (q?.isChoice ?? false) ||
        (q?.isTranslate ?? false) ||
        (q?.isExpress ?? false);
    final String demo = seg.demoText.trim();
    if (!skipDemo && demo.length >= 4 && demo != narration) {
      lines.add(demo);
    }
    return lines;
  }

  /// Baked persona clip for exactly this line, else ''.
  /// narration → narration_audio_url, demo → demo_audio_url. Never crosses
  /// them: an English take under a Chinese sentence made the timbre jump.
  String _bakedUrlFor(DhSegment seg, String line) {
    final String spoken = line.trim();
    if (spoken.isEmpty) return '';
    // Baked clips belong to one persona; another avatar must not lip-sync to it.
    final String bakedFor = seg.audioPersona.trim();
    if (bakedFor.isNotEmpty && bakedFor != _selectedPersona.id) return '';
    final String narration = seg.narration.trim();
    final String demo = seg.demoText.trim();
    String matchingClip(String url) {
      final String clip = url.trim();
      if (_selectedPersona.id != 'mia') return clip;
      // Legacy clips carry only the persona and may contain the 3.1 voice.
      final String? path = Uri.tryParse(clip)?.path;
      return path?.endsWith('-${_speechVoiceFor(spoken)}.mp3') == true
          ? clip
          : '';
    }

    final String narrationUrl = matchingClip(seg.narrationAudioUrl);
    final String demoUrl = matchingClip(seg.demoAudioUrl);
    if (spoken == narration && narrationUrl.isNotEmpty) return narrationUrl;
    if (spoken == demo && demoUrl.isNotEmpty) return demoUrl;
    if (spoken == narration && demo == narration && demoUrl.isNotEmpty) {
      return demoUrl;
    }
    return '';
  }

  void _rememberSpeechUrl(String text, String url) {
    final String key = text.trim();
    final String value = url.trim();
    if (key.isEmpty || value.isEmpty) return;
    _speechUrlCache[key] = value;
  }

  /// D — optional oral-coach pipeline persona voice (cloud CosyVoice).
  /// Cold synth measured 4.4–9.8s on prod, so the foreground budget only
  /// covers warm hits; background warming gets the long budget.
  Future<String?> _tryGpuPersonaSpeech(
    String text, {
    Duration budget = const Duration(milliseconds: 2600),
  }) async {
    final DateTime? cool = _gpuTtsCooldownUntil;
    if (cool != null && DateTime.now().isBefore(cool)) {
      return null;
    }
    final LearningSettingsState settings = ref.read(learningSettingsProvider);
    final String pipeline = settings.oralCoachPipelineUrl.trim();
    if (pipeline.isEmpty) return null;
    try {
      final ({String url, String provider})? hit =
          await OralCoachPipelineClient().synthesizeSpeechWithProvider(
        rawBaseUrl: pipeline,
        text: text,
        digitalHumanId: _selectedPersona.id,
        ttsVoice: _speechVoiceFor(text),
        language: _ttsLanguageFor(text).startsWith('zh') ? 'zh' : 'en',
        latencyBudget: budget,
      );
      final String? url = hit?.url.trim();
      if (url == null || url.isEmpty) {
        // Empty body = pipeline reachable but no audio; retry soon, not 45s.
        _gpuTtsCooldownUntil =
            DateTime.now().add(const Duration(seconds: 8));
        return null;
      }
      _rememberSpeechUrl(text, url);
      return url;
    } catch (_) {
      // Timeout is the normal cold-synth case — do not lock the path out.
      _gpuTtsCooldownUntil = DateTime.now().add(const Duration(seconds: 5));
      return null;
    }
  }

  /// B — ECS/OSS reading-speech cache for the persona voice.
  Future<String?> _tryEcsPersonaSpeech(
    String text, {
    Duration budget = const Duration(milliseconds: 1800),
  }) async {
    final AliyunSpeechService aliyun = ref.read(aliyunSpeechServiceProvider);
    if (!aliyun.isAvailable) return null;
    try {
      final String? url = await aliyun
          .resolveAudioUrl(text, voice: _speechVoiceFor(text))
          .timeout(budget);
      if (url == null || url.trim().isEmpty) return null;
      _rememberSpeechUrl(text, url);
      return url.trim();
    } catch (_) {
      return null;
    }
  }

  /// Resolve playable URL: memory → race(GPU D, ECS B) → null (device TTS).
  /// [background] uses the long synth budget because nobody is waiting.
  Future<String?> _resolvePersonaSpeechUrl(
    String text, {
    bool background = false,
  }) async {
    final String spoken = text.trim();
    if (spoken.isEmpty) return null;
    final String? cached = _speechUrlCache[spoken];
    if (cached != null && cached.isNotEmpty) return cached;

    final Completer<String?> winner = Completer<String?>();
    int remaining = 2;
    void offer(String? url) {
      final String value = (url ?? '').trim();
      if (winner.isCompleted) return;
      remaining--;
      if (value.isNotEmpty) {
        winner.complete(value);
      } else if (remaining == 0) {
        winner.complete(null);
      }
    }

    final Duration budget = background || _selectedPersona.id == 'mia'
        ? const Duration(milliseconds: 12000)
        : const Duration(milliseconds: 3200);
    final Future<String?> gpu = _tryGpuPersonaSpeech(spoken, budget: budget);
    final Future<String?> ecs = _tryEcsPersonaSpeech(
      spoken,
      budget: background ? budget : const Duration(milliseconds: 1800),
    );
    unawaited(gpu.then(offer));
    unawaited(ecs.then(offer));

    final String? hit = await winner.future.timeout(budget, onTimeout: () => null);
    if (hit != null) _rememberSpeechUrl(spoken, hit);
    return hit;
  }

  /// Warm one line into memory without blocking the UI.
  void _warmSpeechLine(String text) {
    final String spoken = text.trim();
    if (spoken.length < 4) return;
    if (_speechUrlCache.containsKey(spoken)) return;
    if (_speechWarmInflight.contains(spoken)) return;
    _speechWarmInflight.add(spoken);
    unawaited(() async {
      try {
        await _resolvePersonaSpeechUrl(spoken, background: true);
      } finally {
        _speechWarmInflight.remove(spoken);
      }
    }());
  }

  /// C — while on [index], prefetch this + next segment lines.
  void _prefetchAround(int index) {
    final DhScript? script = _script;
    if (script == null) return;
    for (int i = index; i <= index + 1 && i < script.segments.length; i++) {
      for (final String line in _speechLinesForSegment(script.segments[i])) {
        final String baked = _bakedUrlFor(script.segments[i], line);
        if (baked.isNotEmpty) {
          _rememberSpeechUrl(line, baked);
          continue;
        }
        _warmSpeechLine(line);
      }
    }
  }

  /// B — warm whole lesson (capped) after boot; C handles the hot path.
  void _warmPersonaSpeechCache(DhScript script) {
    final List<String> lines = <String>[];
    for (final DhSegment seg in script.segments) {
      for (final String line in _speechLinesForSegment(seg)) {
        final String baked = _bakedUrlFor(seg, line);
        if (baked.isNotEmpty) {
          _rememberSpeechUrl(line, baked);
        }
        lines.add(line);
      }
    }
    for (final String line in lines.take(12)) {
      _warmSpeechLine(line);
    }
    _prefetchAround(0);
  }

  Future<void> _speakUtterance(String text, {String? recordedUrl}) async {
    final String spoken = text.trim();
    if (spoken.isEmpty) return;
    final int gen = ++_speakGen;
    _speakSeq = '#$gen';
    _speakStartMs = DateTime.now().millisecondsSinceEpoch;
    if (mounted) setState(() => _speaking = true);
    final Duration estimate =
        Duration(milliseconds: (spoken.length * 55).clamp(800, 12000));
    _dhLog(
      'speak $_speakSeq',
      '开始 字数=${spoken.length} 预估=${estimate.inMilliseconds}ms '
      '旁白片段=${_shortCode(spoken)}',
    );
    // 保护：没有时长回调和完成回调的平台 TTS 可能永不返回，_speaking 卡住会
    // 让后面所有段落的讲解全部跳过。超出预估两倍仍没结束时强制释放。
    _speakWatchdog?.cancel();
    final int rawWatchdogMs = estimate.inMilliseconds * 2 + 5000 +
        (_selectedPersona.id == 'mia' ? 12000 : 0);
    final int watchdogMs =
        rawWatchdogMs > 45000 ? 45000 : (rawWatchdogMs < 6000 ? 6000 : rawWatchdogMs);
    _speakWatchdog = Timer(Duration(milliseconds: watchdogMs), () {
      if (!mounted || gen != _speakGen || !_speaking) return;
      _dhLog('speak $_speakSeq', '超过 ${watchdogMs}ms 仍未结束，判定 TTS 未回调，强制释放');
      unawaited(_abortSpeech());
    });
    // C: start fetching the next beat while this one resolves/plays.
    _prefetchAround(_index);
    try {
      // B/C/D stack for real persona voice:
      // 1) segment demo_audio_url (OSS lesson pregen) → instant
      // 2) memory cache from warm/prefetch
      // 3) race GPU pipeline (D) vs ECS CosyVoice cache (B)
      // 4) device TTS fallback — never stall ~10s
      String? playUrl = (recordedUrl == null || recordedUrl.trim().isEmpty)
          ? null
          : recordedUrl.trim();
      if (playUrl != null) {
        _rememberSpeechUrl(spoken, playUrl);
      } else {
        final int t0 = DateTime.now().millisecondsSinceEpoch;
        playUrl = await _resolvePersonaSpeechUrl(spoken);
        _dhLog(
          'speak $_speakSeq',
          '解析音频 ${DateTime.now().millisecondsSinceEpoch - t0}ms → '
          '${playUrl == null ? '无（走设备 TTS）' : '有音频'}',
        );
      }
      _dhLog(
        'speak $_speakSeq',
        '调 speak() 语言=${_ttsLanguageFor(spoken)} '
        '音频=${playUrl == null ? '设备合成' : '录音 MP3'}',
      );
      if (!mounted || gen != _speakGen) return;
      _beginDigitalMouth(spoken, deviceTts: playUrl == null, estimated: estimate);
      await ref.read(wordPronunciationServiceProvider).speak(
            spoken,
            language: _ttsLanguageFor(spoken),
            recordedUrl: playUrl,
            preferCloud: false,
            onSpeechWav: _selectedPersona.id == 'mia'
                ? (bytes) {
                    if (mounted && gen == _speakGen) _mia.waveform(bytes);
                  }
                : null,
            onAudioDuration: (Duration d) {
              _dhLog('speak $_speakSeq', '收到音频时长 ${d.inMilliseconds}ms');
              if (gen == _speakGen) _rebaseDigitalMouthToDuration(d);
            },
            onAudioPosition: (pos) { if (gen == _speakGen) _onAudioPosition(pos); },
            onTtsProgress: (t, a, b, w) { if (gen == _speakGen) _onTtsWordProgress(t, a, b, w); },
          );
      _dhLog(
        'speak $_speakSeq',
        'speak() 返回，耗时 ${DateTime.now().millisecondsSinceEpoch - _speakStartMs}ms',
      );
    } catch (e, st) {
      _dhLog('speak $_speakSeq', 'speak() 抛错：$e\n${st.toString().split('\n').first}');
      rethrow;
    } finally {
      if (mounted && gen == _speakGen) {
        _speakWatchdog?.cancel();
        _speakWatchdog = null;
        _endDigitalMouth();
        setState(() => _speaking = false);
        _prefetchAround(_index + 1);
      }
    }
  }

  /// 日志里只留前 12 个字，避免把整段旁白刷进控制台。
  String _shortCode(String text) {
    final String t = text.replaceAll('\n', ' ');
    return t.length <= 12 ? t : '${t.substring(0, 12)}…';
  }

  bool _shouldAutoSpeakDemo(DhSegment seg) {
    final String demo = seg.demoText.trim();
    if (demo.isEmpty) return false;
    final DhQuestion? q = seg.question;
    // Choice / translate / express: never voice the answer or model sentence.
    if (seg.isExpressTurn ||
        (q?.isChoice ?? false) ||
        (q?.isTranslate ?? false) ||
        (q?.isExpress ?? false)) {
      return false;
    }
    final String narration = seg.narration.trim();
    final bool promised = narration.contains('示范') ||
        narration.contains('听我先') ||
        narration.contains('请听我') ||
        narration.toLowerCase().contains('listen');
    if (promised) return true;
    final String narrationLower = narration.toLowerCase();
    final String demoLower = demo.toLowerCase();
    // Shadow/quiz: skip second pass when narration already ends on the model.
    if (seg.kind == 'shadow' || seg.kind == 'quiz') {
      return !narrationLower.endsWith(demoLower);
    }
    // Explain nodes: speak demo when it is not already inside narration.
    return narrationLower != demoLower && !narrationLower.contains(demoLower);
  }

  Future<void> _speakDemo() async {
    final DhSegment? seg = _current;
    final String text = (seg?.demoText.isNotEmpty ?? false)
        ? seg!.demoText
        : (seg?.narration ?? '');
    if (text.trim().isEmpty || _speaking) return;
    try {
      final String baked = seg == null ? '' : _bakedUrlFor(seg, text);
      await _speakUtterance(
        text,
        recordedUrl: baked.isEmpty ? null : baked,
      );
    } catch (_) {
      // Local TTS may be unavailable; text board remains usable.
    }
  }

  /// Voice-first segment driver: narration → demo (if promised/available) →
  /// open mic for shadow/quiz, or auto-advance after a 示范 handoff.
  Future<void> _speakNarration({bool chain = true}) async {
    final DhSegment? seg = _current;
    if (seg == null) {
      _dhLog('narration', '跳过：当前段为空（index=$_index 段数=${_script?.segments.length ?? 0}）');
      return;
    }
    final DhQuestion? q = seg.question;
    String spoken = seg.narration.trim().isNotEmpty
        ? seg.narration.trim()
        : (q?.prompt.trim().isNotEmpty ?? false)
            ? q!.prompt.trim()
            : seg.demoText.trim();
    // Choice / translate: do not voice the model English answer buried in
    // narration or demo_text (e.g. "This is a big pot…").
    if ((q?.isChoice ?? false) || (q?.isTranslate ?? false)) {
      final String demo = seg.demoText.trim();
      if (demo.isNotEmpty) {
        spoken = spoken.replaceAll(demo, '').trim();
      }
      final bool looksLikeEnglishAnswer = RegExp(r'^[A-Za-z]').hasMatch(spoken) &&
          spoken.split(RegExp(r'\s+')).length >= 4;
      if (q != null && q.isChoice && q.prompt.trim().isNotEmpty &&
          (demo.isEmpty || !q.prompt.contains(demo))) {
        spoken = q.prompt.trim();
      } else if (spoken.isEmpty || (looksLikeEnglishAnswer && !spoken.endsWith('?'))) {
        spoken = (q?.isTranslate ?? false)
            ? (_englishOnlyTeacher
                ? 'Translate the Chinese on the board.'
                : '请把板书上的中文译成英文，本关不用开口。')
            : (_englishOnlyTeacher
                ? 'Choose the best option.'
                : '请看选项，选出正确答案。本关不用开口。');
      }
    }
    if (spoken.isEmpty || _speaking) {
      _dhLog(
        'narration',
        spoken.isEmpty
            ? '跳过：本段没有可念文本（kind=${seg.kind}）'
            : '跳过：上一句仍在播放中（_speaking=true）',
      );
      return;
    }
    _dhLog(
      'narration',
      '开讲 kind=${seg.kind} 字数=${spoken.length} '
      'demoAudio=${seg.demoAudioUrl.trim().isEmpty ? '-' : '有'}',
    );
    final int expectedGen = _speakGen + 1;
    try {
      // Baked clip for this exact line (narration ≠ demo take).
      final String baked = _bakedUrlFor(seg, spoken);
      await _speakUtterance(spoken, recordedUrl: baked.isEmpty ? null : baked);
    } catch (e, st) {
      _dhLog('narration', '播放抛错：$e\n${st.toString().split('\n').first}');
      return;
    }
    if (!chain || !mounted || expectedGen != _speakGen) return;
    await _continueAfterNarration(seg);
  }

  Future<void> _continueAfterNarration(DhSegment seg) async {
    if (!mounted || !identical(seg, _current)) return;

    final int narrationGen = _speakGen;
    final bool promisedDemo = seg.narration.contains('示范') ||
        seg.narration.contains('听我先') ||
        seg.narration.contains('请听我');
    bool playedDemo = false;
    if (_shouldAutoSpeakDemo(seg)) {
      await Future<void>.delayed(const Duration(milliseconds: 350));
      if (!mounted || !identical(seg, _current) || _speaking ||
          narrationGen != _speakGen || _state == DhGuideState.asking) return;
      await _speakDemo();
      if (_speakGen != narrationGen + 1) return;
      playedDemo = true;
    }

    if (!mounted || !identical(seg, _current)) return;

    final int turnGen = _speakGen;
    bool stillCurrent() => mounted &&
        identical(seg, _current) &&
        !_speaking &&
        turnGen == _speakGen &&
        (_state == DhGuideState.explaining || _state == DhGuideState.degraded);
    if (seg.needsResponse) {
      await Future<void>.delayed(const Duration(milliseconds: 450));
      if (!stillCurrent()) return;
      await _onPractice();
      return;
    }

    // 「听我先示范一遍」 must not stall on an explain node after the demo.
    if ((widget.materialType == 'tapbook' && seg.kind == 'explain' && seg.question == null) ||
        (promisedDemo && (playedDemo || seg.demoText.trim().isNotEmpty))) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      if (!stillCurrent()) return;
      await _advance();
    }
  }

  String _interactionCue(DhSegment seg) {
    if (seg.isExpressTurn) {
      return _englishOnlyTeacher
          ? 'Try English in your own words — awkward is fine; Chinese OK if stuck'
          : '试着用英语说说眼前的东西；说得不地道没关系，不会的用中文也行';
    }
    if (_englishOnlyTeacher) {
      if (seg.kind == 'shadow') {
        return 'Say this sentence after the teacher';
      }
      if (seg.kind == 'quiz' || seg.question != null) {
        final String prompt = seg.question?.prompt.trim() ?? '';
        if (prompt.isNotEmpty) return prompt;
        return 'Answer the teacher in English';
      }
      return 'Say one sentence in your own words';
    }
    if (seg.kind == 'shadow') {
      return '跟着老师把这句话说出来';
    }
    if (seg.kind == 'quiz' || seg.question != null) {
      final String prompt = seg.question?.prompt.trim() ?? '';
      if (prompt.isNotEmpty) return prompt;
      return '用英语回应老师刚才说的内容';
    }
    return '听完后，用自己的话跟老师说一句';
  }

  String _englishSpeakTarget(String raw) {
    final String text = raw.trim();
    if (text.isEmpty) return '';
    if (!RegExp(r'[\u4e00-\u9fff]').hasMatch(text)) return text;
    String best = '';
    for (final RegExpMatch match
        in RegExp(r"[A-Za-z][A-Za-z0-9'’\s,.\-?!]*").allMatches(text)) {
      final String chunk = match.group(0)?.trim() ?? '';
      if (chunk.length > best.length) best = chunk;
    }
    return best.isNotEmpty ? best : text;
  }

  Future<void> _presentPracticeScore({
    required double score,
    required bool passed,
    String channel = 'speech',
  }) async {
    final String line =
        _coachFeedbackLine(score, passed: passed, channel: channel);
    final CoachMotion reaction = coachFollowReadReactionForScore(
      score: score,
      passed: passed,
    );
    _playScoreReaction(passed: passed || score >= 70);
    // 先钉表情，再播反馈 TTS：弹窗盖住主脸时嘴里仍在动，关窗后表情已在脸上。
    _flashReaction(passed: passed, score: score);
    setState(() {
      _state = DhGuideState.feedback;
      _lastScoreLabel = line;
    });
    final LearningSettingsState settings = ref.read(learningSettingsProvider);
    final DigitalHumanPersona persona = settings.selectedDigitalHuman;
    final bool useCartoon =
        settings.cartoonDigitalHuman && persona.hasMotionAtlas;
    unawaited(_speakUtterance(line));
    await showGuidedLessonScoreCelebration(
      context,
      score: score,
      passed: passed,
      teacherLine: line,
      persona: persona,
      cartoonEnabled: useCartoon,
      reactionMotion: reaction,
    );
    if (!mounted) return;
    // 关窗后再续一次，确保学员看见主头像上的对错表情。
    _flashReaction(passed: passed, score: score);
    await _abortSpeech();
    await _advance(score: score, passed: passed);
  }

  Future<void> _onChoiceQuiz(DhSegment seg, DhQuestion q) async {
    final List<String> choices = q.choices.isNotEmpty
        ? q.choices
        : <String>[
            if (q.reference.isNotEmpty) q.reference,
            ...seg.board.where((String s) => s.trim().isNotEmpty),
          ].take(4).toList(growable: false);
    if (choices.length < 2) {
      await _advance(passed: true);
      return;
    }
    final int correct = (q.correctIndex ?? 0).clamp(0, choices.length - 1);
    final String focusWord = () {
      for (final String line in seg.board) {
        final Match? m =
            RegExp(r"([A-Za-z][A-Za-z'-]{1,24})").firstMatch(line);
        if (m != null) return m.group(1)!;
      }
      final Match? fromDemo =
          RegExp(r"([A-Za-z][A-Za-z'-]{1,24})").firstMatch(seg.demoText);
      return fromDemo?.group(1) ?? '';
    }();
    final int? picked = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      backgroundColor: CompanionCourseTokens.cardSolid,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (BuildContext ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Center(
                  child: Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: CompanionCourseTokens.muted.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  _englishOnlyTeacher ? 'Choose one' : '选 · 四选一',
                  style: const TextStyle(
                    color: CompanionCourseTokens.muted,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                if (focusWord.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    focusWord,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: CompanionCourseTokens.star,
                      fontWeight: FontWeight.w900,
                      fontSize: 32,
                      height: 1.1,
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Text(
                  q.prompt.isNotEmpty
                      ? q.prompt
                      : (_englishOnlyTeacher
                          ? 'Pick the best option'
                          : '选出最贴近的一项'),
                  style: const TextStyle(
                    color: CompanionCourseTokens.text,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 14),
                for (int i = 0; i < choices.length; i++) ...<Widget>[
                  Material(
                    color: CompanionCourseTokens.pill,
                    borderRadius: BorderRadius.circular(16),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => Navigator.of(ctx).pop(i),
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(12, 14, 14, 14),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: CompanionCourseTokens.cyan
                                .withValues(alpha: 0.35),
                          ),
                        ),
                        child: Row(
                          children: <Widget>[
                            Container(
                              width: 28,
                              height: 28,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: CompanionCourseTokens.cardSolid,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: CompanionCourseTokens.mintCta
                                      .withValues(alpha: 0.7),
                                ),
                              ),
                              child: Text(
                                String.fromCharCode(65 + i),
                                style: const TextStyle(
                                  color: CompanionCourseTokens.mintCta,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                choices[i],
                                style: const TextStyle(
                                  color: CompanionCourseTokens.text,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 15,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (i < choices.length - 1) const SizedBox(height: 8),
                ],
              ],
            ),
          ),
        );
      },
    );
    if (!mounted) return;
    if (picked == null) {
      if (_state == DhGuideState.asking) {
        setState(() => _state = DhGuideState.explaining);
      }
      return;
    }
    final bool passed = picked == correct;
    await _presentPracticeScore(
      score: passed ? 100 : 40,
      passed: passed,
      channel: 'choice',
    );
  }

  Future<void> _onTranslateQuiz(DhSegment seg, DhQuestion q) async {
    final TextEditingController controller = TextEditingController();
    final String sourceCn = extractTranslateSourceCn(
      prompt: q.prompt,
      board: seg.board,
    );
    final String? answer = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: CompanionCourseTokens.cardSolid,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (BuildContext ctx) {
        return Padding(
          padding: EdgeInsets.only(
            left: 16,
            right: 16,
            top: 14,
            bottom: MediaQuery.viewInsetsOf(ctx).bottom + 18,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                _englishOnlyTeacher ? 'Translate into English' : '中译英',
                style: const TextStyle(
                  color: CompanionCourseTokens.muted,
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
                decoration: BoxDecoration(
                  color: CompanionCourseTokens.pill,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: CompanionCourseTokens.star.withValues(alpha: 0.55),
                    width: 1.4,
                  ),
                ),
                child: Text(
                  sourceCn.isNotEmpty
                      ? sourceCn
                      : (q.prompt.isNotEmpty
                          ? q.prompt
                          : (_englishOnlyTeacher
                              ? 'Translate this sentence'
                              : '请翻译下面的中文')),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: CompanionCourseTokens.star,
                    fontWeight: FontWeight.w900,
                    fontSize: 26,
                    height: 1.25,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _englishOnlyTeacher
                    ? 'Type the English below — do not copy any example aloud.'
                    : '把上面的中文译成英文（本关不需要开口）',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: CompanionCourseTokens.muted,
                  fontWeight: FontWeight.w600,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                autofocus: true,
                minLines: 2,
                maxLines: 4,
                style: const TextStyle(color: CompanionCourseTokens.text),
                decoration: InputDecoration(
                  hintText: _englishOnlyTeacher
                      ? 'Type your English answer'
                      : '输入英文译文',
                  filled: true,
                  fillColor: CompanionCourseTokens.pill,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              CompanionLimeButton(
                label: _englishOnlyTeacher ? 'Submit' : '提交',
                dense: true,
                onPressed: () =>
                    Navigator.of(ctx).pop(controller.text.trim()),
              ),
            ],
          ),
        );
      },
    );
    controller.dispose();
    if (!mounted) return;
    if (answer == null || answer.isEmpty) {
      if (_state == DhGuideState.asking) {
        setState(() => _state = DhGuideState.explaining);
      }
      return;
    }
    final String reference = (q.reference.isNotEmpty ? q.reference : seg.demoText)
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final String normalized = answer
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    double score = 30;
    if (normalized == reference && reference.isNotEmpty) {
      score = 100;
    } else if (reference.isNotEmpty) {
      final List<String> refWords = reference
          .split(' ')
          .where((String w) => w.length > 1)
          .toList(growable: false);
      final Set<String> ansWords = normalized.split(' ').toSet();
      if (refWords.isNotEmpty) {
        final int hit = refWords.where(ansWords.contains).length;
        final double coverage = hit / refWords.length;
        // Require nearly all content words — partial overlap must not pass.
        score = (30 + (70.0 * coverage)).clamp(30, 98);
        if (coverage < 0.85 || hit < refWords.length) {
          score = score.clamp(30, 69);
        }
      }
    }
    final int gate = q.passScore > 0 ? q.passScore : 85;
    final bool passed = score >= gate &&
        (normalized == reference || score >= 90);
    await _presentPracticeScore(
      score: score,
      passed: passed,
      channel: 'translate',
    );
  }

  Future<void> _onExpressPractice(DhSegment seg) async {
    final bool chinese = !_englishOnlyTeacher;
    final String? uttered = await showPhotoExpressSheet(
      context,
      loop: _loop(),
      focusWords: widget.words,
      chineseTeacher: chinese,
    );
    if (!mounted) {
      return;
    }
    if (uttered == null || uttered.trim().isEmpty) {
      if (_state == DhGuideState.asking) {
        setState(() => _state = DhGuideState.explaining);
      }
      return;
    }
    final String focus = widget.words
        .map((String w) => w.trim())
        .where((String w) => w.isNotEmpty)
        .take(8)
        .join(', ');
    setState(() {
      _scoreReaction = CoachMotion.thinking;
      _lastScoreLabel = chinese ? '老师正在帮你改成地道说法…' : 'Polishing your line…';
    });
    String coachReply = '';
    String idiomatic = '';
    try {
      final Map<String, dynamic> res = await _loop().askTutor(
        message: chinese
            ? '【拍照识物·自由表达纠错】\n'
                '焦点词：$focus\n'
                '学员说：${uttered.trim()}\n'
                '规则：学员可以中英夹杂；不会的词用中文很正常。'
                '请先肯定敢开口，只挑最关键的一处语法/用词问题轻纠，'
                '再给出一句地道英文表达。回复末尾必须单独一行：EN: <idiomatic english>\n'
                '不要列一堆语法点，不要嘲讽。'
            : '[Photo vocab · free expression rewrite]\n'
                'Focus words: $focus\n'
                'Learner said: ${uttered.trim()}\n'
                'Rules: English + Chinese mix is OK. Affirm the attempt, '
                'fix only the most important issue, then give one idiomatic '
                'English line. End with a single line: EN: <idiomatic english>',
        materialId: widget.materialId,
        materialType: widget.materialType.isEmpty ? 'photo' : widget.materialType,
        companionMode: 'daily_lesson',
        withTts: false,
        tutorVoiceStyle: chinese ? 'cn_teacher' : 'en_teacher',
      );
      coachReply = '${res['reply'] ?? res['text'] ?? res['answer'] ?? ''}'.trim();
      if (coachReply.isEmpty) {
        coachReply = '${res['message'] ?? ''}'.trim();
      }
      idiomatic = extractIdiomaticEnLine(coachReply) ?? '';
      if (idiomatic.isEmpty) {
        // Some tutors put the rewrite in example / board fields.
        idiomatic = '${res['example'] ?? res['demo_text'] ?? ''}'.trim();
      }
    } catch (_) {
      coachReply = '';
    }
    if (!mounted) {
      return;
    }
    final String groundedFallback = photoGroundedFallbackLine(widget.words);
    if (coachReply.isEmpty) {
      coachReply = chinese
          ? '你敢开口就很好。可以这样说：$groundedFallback'
          : 'Nice try. You can say: $groundedFallback';
      idiomatic = idiomatic.isEmpty ? groundedFallback : idiomatic;
      if (!coachReply.contains('EN:')) {
        coachReply = '$coachReply\nEN: $idiomatic';
      }
    }
    if (idiomatic.isEmpty) {
      idiomatic = extractIdiomaticEnLine(coachReply) ?? groundedFallback;
    }
    // Rewrite board + convert this node into a shadow turn so CTA becomes
    // "跟读地道说法" (not another free-expression sheet).
    _promoteExpressToShadow(
      uttered: uttered.trim(),
      idiomatic: idiomatic,
      chinese: chinese,
    );
    final String speakBody = coachReply
        .replaceAll(RegExp(r'^\s*EN:\s*.+$', multiLine: true), '')
        .trim();
    final String invite = chinese
        ? '可以这样说：$idiomatic。来，跟着老师把这句读准，读对再继续。'
        : 'You can say: $idiomatic. Now shadow it until it sounds right.';
    final String toSpeak = speakBody.isEmpty
        ? invite
        : (speakBody.contains(idiomatic)
            ? '$speakBody ${chinese ? '来，跟着老师把这句读准。' : 'Now shadow this line.'}'
            : '$speakBody ${chinese ? '地道说法是' : 'Say'}：$idiomatic。'
                '${chinese ? '来，跟着老师把这句读准。' : ' Now shadow it.'}');
    try {
      await _speakUtterance(toSpeak);
    } catch (_) {}
    if (!mounted) {
      return;
    }
    await _shadowUntilPassed(
      target: idiomatic,
      passScore: 80,
      episodeSuffix: 'express-shadow',
    );
  }

  /// After free-expression rewrite, turn the current node into a shadow drill.
  void _promoteExpressToShadow({
    required String uttered,
    required String idiomatic,
    required bool chinese,
  }) {
    final DhScript? script = _script;
    if (script == null || _index < 0 || _index >= script.segments.length) {
      return;
    }
    final List<DhSegment> segs = List<DhSegment>.from(script.segments);
    final DhSegment cur = segs[_index];
    segs[_index] = DhSegment(
      nodeId: cur.nodeId,
      kind: 'shadow',
      title: chinese ? '跟读地道说法' : 'Shadow the line',
      narration: chinese
          ? '请跟读这句地道英文，读准再继续：$idiomatic'
          : 'Shadow this idiomatic line until it sounds right: $idiomatic',
      board: <String>[
        if (uttered.isNotEmpty)
          chinese ? '你说：$uttered' : 'You said: $uttered',
        chinese ? '地道说法：$idiomatic' : 'Idiomatic: $idiomatic',
        chinese ? '跟读直到读对' : 'Shadow until you pass',
        ...cur.board.take(3),
      ],
      demoText: idiomatic,
      demoAudioUrl: cur.demoAudioUrl,
      videoUrl: cur.videoUrl,
      microphoneEnabled: true,
      question: DhQuestion(
        prompt: chinese ? '请跟读地道说法' : 'Shadow the idiomatic line',
        reference: idiomatic,
        scoreMode: 'pronunciation',
        passScore: 80,
      ),
      nextAction: cur.nextAction,
    );
    setState(() {
      _script = DhScript(
        scriptId: script.scriptId,
        title: script.title,
        materialType: script.materialType,
        materialId: script.materialId,
        version: script.version,
        segments: List<DhSegment>.unmodifiable(segs),
      );
      _scoreReaction = CoachMotion.listening;
      _lastScoreLabel = chinese ? '请跟读地道说法' : 'Shadow the idiomatic line';
      _state = DhGuideState.asking;
    });
  }

  /// Repeat pronunciation assessment on [target] until the learner passes.
  Future<void> _shadowUntilPassed({
    required String target,
    int passScore = 80,
    String episodeSuffix = 'shadow',
  }) async {
    final String speakTarget = _englishSpeakTarget(target);
    final PronunciationAssessmentTarget assessmentTarget =
        PronunciationAssessmentTarget.wordOnly(speakTarget);
    if (speakTarget.isEmpty || assessmentTarget.validationError != null) {
      final bool? skip = await showDialog<bool>(
        context: context,
        builder: (BuildContext dialogContext) => AlertDialog(
          title: Text(_englishOnlyTeacher ? 'Unable to score' : '本题暂不可评测'),
          content: Text(
            _englishOnlyTeacher
                ? 'This exercise has no valid speaking prompt.'
                : '本题缺少有效的跟读文本，可以跳过本题。',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(_englishOnlyTeacher ? 'Cancel' : '取消'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(_englishOnlyTeacher ? 'Skip' : '跳过'),
            ),
          ],
        ),
      );
      if (!mounted) return;
      if (skip == true) {
        await _advance();
        return;
      }
      // Cancel / dismiss — leave asking so the learner is not soft-locked.
      setState(() => _state = DhGuideState.explaining);
      return;
    }
    final DhSegment? seg = _current;
    final String nodeId = seg?.nodeId ?? 'express';
    while (mounted) {
      setState(() {
        _state = DhGuideState.asking;
        _scoreReaction = CoachMotion.listening;
        _lastScoreLabel = _englishOnlyTeacher
            ? 'Shadow: $speakTarget'
            : '跟读：$speakTarget';
      });
      try {
        await _speakUtterance(speakTarget);
      } catch (_) {}
      if (!mounted) {
        return;
      }
      final PronunciationAssessmentResult? result =
          await showPronunciationAssessmentDialog(
        context,
        target: assessmentTarget,
        episodeId: 'dh:${_script?.scriptId ?? ''}:$nodeId:$episodeSuffix',
        // Keep the full score card visible until the learner taps continue.
        autoCloseOnScore: false,
      );
      if (!mounted) {
        return;
      }
      if (result == null) {
        // Dismissed without a score — stay on this shadow node for another try.
        setState(() {
          _state = DhGuideState.explaining;
          _lastScoreLabel = _englishOnlyTeacher
              ? 'Tap to shadow again until you pass'
              : '点下方按钮继续跟读，读对再继续';
        });
        return;
      }
      final double score = result.suggestedScore ?? result.accuracy ?? 0;
      if (score >= passScore) {
        await _presentPracticeScore(score: score, passed: true);
        return;
      }
      _playScoreReaction(passed: false);
      _flashReaction(passed: false, score: score);
      final List<String> weak = result.weakWords.take(3).toList(growable: false);
      final String weakHint = weak.isEmpty
          ? speakTarget
          : weak.join(', ');
      final String retryLine = _englishOnlyTeacher
          ? 'Almost — say these again carefully: $weakHint'
          : '还差一点。请把读错的再念一遍：$weakHint';
      setState(() {
        _lastScoreLabel = retryLine;
        _scoreReaction = CoachMotion.encouraging;
      });
      try {
        await _speakUtterance(retryLine);
        if (weak.isNotEmpty) {
          await _speakUtterance(weak.join('. '));
        } else {
          await _speakUtterance(speakTarget);
        }
      } catch (_) {}
      // Loop: demo + assess again until pass.
    }
  }

  Future<void> _onPractice() async {
    final DhSegment? seg = _current;
    if (seg == null ||
        !seg.needsResponse ||
        _speaking ||
        _state == DhGuideState.asking) {
      return;
    }
    final DhQuestion? q = seg.question;
    setState(() => _state = DhGuideState.asking);

    if (seg.isExpressTurn || (q?.isExpress ?? false)) {
      await _onExpressPractice(seg);
      return;
    }
    if (q != null && q.isChoice) {
      await _onChoiceQuiz(seg, q);
      return;
    }
    if (q != null && q.isTranslate) {
      await _onTranslateQuiz(seg, q);
      return;
    }

    final String rawTarget =
        (q?.reference.isNotEmpty ?? false) ? q!.reference : seg.demoText;

    // Spoken shadow: keep the full score card open, and retry until pass so
    // misread words (e.g. stove) are caught instead of auto-advancing.
    await _shadowUntilPassed(
      target: rawTarget,
      passScore: q?.passScore ?? 80,
      episodeSuffix: 'spoken',
    );
  }

  Future<void> _onDuplexSubmit() async {
    final String text = _duplexInput.text.trim();
    if (text.isEmpty) return;
    final Map<String, String> classified = await _client().classifyDuplex(
      text: text,
      materialTitle: _script?.title ?? widget.materialId,
    );
    if (!mounted) return;
    _duplexInput.clear();
    final String action = classified['action'] ?? '';
    if (action == 'pullback') {
      setState(() {
        _pullbackHint = classified['reply']?.isNotEmpty ?? false
            ? classified['reply']!
            : '我们先继续当前素材。';
      });
      return;
    }
    if (action == 'handoff_tutor') {
      unawaited(_abortSpeech());
      Navigator.of(context).pop();
      unawaited(
        context.push(
          '/ai-tutor?material=${Uri.encodeComponent(widget.materialId)}'
          '&type=${Uri.encodeComponent(widget.materialType)}',
        ),
      );
      return;
    }
    if (action == 'repeat') {
      setState(() => _pullbackHint = '好，继续听当前示范句。');
      unawaited(_speakDemo());
      return;
    }
    // answer / default: actually reply (e.g. 「什么是 stove」).
    setState(() {
      _pullbackHint = _englishOnlyTeacher ? 'Answering…' : '老师正在回答…';
      _scoreReaction = CoachMotion.thinking;
    });
    String reply = (classified['reply'] ?? '').trim();
    if (reply.isEmpty) {
      try {
        final Map<String, dynamic> res = await _loop().askTutor(
          message: _englishOnlyTeacher
              ? 'In this photo vocab lesson, answer briefly in English: $text'
              : '拍照识物课中，请用简洁中文回答学员问题（必要时给英文词）：$text',
          materialId: widget.materialId,
          materialType:
              widget.materialType.isEmpty ? 'photo' : widget.materialType,
          companionMode: 'daily_lesson',
          withTts: false,
          tutorVoiceStyle:
              _englishOnlyTeacher ? 'en_teacher' : 'cn_teacher',
        );
        reply = '${res['reply'] ?? res['text'] ?? res['answer'] ?? ''}'.trim();
        if (reply.isEmpty) {
          reply = '${res['message'] ?? ''}'.trim();
        }
      } catch (_) {
        reply = '';
      }
    }
    if (!mounted) return;
    if (reply.isEmpty) {
      reply = _englishOnlyTeacher
          ? 'I am not sure from this photo — let’s keep the current sentence.'
          : '这张照片里我暂时确定不了，我们先继续当前句子。';
    }
    setState(() {
      _pullbackHint = reply;
      _scoreReaction = null;
    });
    try {
      await _speakUtterance(reply);
    } catch (_) {}
  }

  void _openTutor() {
    final String materialId =
        _current?.nextAction?.materialId.isNotEmpty ?? false
            ? _current!.nextAction!.materialId
            : widget.materialId;
    unawaited(_abortSpeech());
    Navigator.of(context).pop();
    unawaited(
      context.push(
        '/ai-tutor?material=${Uri.encodeComponent(materialId)}'
        '&type=${Uri.encodeComponent(widget.materialType)}',
      ),
    );
  }

  /// Prefer photo focus words, then word-material id, then board English lemma.
  String get _clipWordHint {
    for (final String raw in widget.words) {
      final String lemma = _englishLemma(raw);
      if (lemma.isNotEmpty) return lemma;
    }
    if (widget.materialType.trim().toLowerCase() == 'word') {
      for (final String part in widget.materialId.split(RegExp(r'[+,]'))) {
        final String mid = _englishLemma(part);
        if (mid.isNotEmpty && !mid.contains(':') && !mid.contains('_')) {
          return mid;
        }
      }
    }
    final DhSegment? seg = _current;
    if (seg == null) return '';
    for (final String line in seg.board) {
      final String lemma = _boardLemma(line);
      if (lemma.isNotEmpty) return lemma;
    }
    final String demoLemma = _boardLemma(seg.demoText);
    if (demoLemma.isNotEmpty) return demoLemma;
    return '';
  }

  static String _englishLemma(String raw) {
    final String direct = normalizeWord(raw);
    if (direct.isNotEmpty &&
        RegExp(r"^[a-z]+(?:['-][a-z]+)?$").hasMatch(direct)) {
      return direct;
    }
    // "tree 树" / "photo:apple" → first Latin token
    return _boardLemma(raw);
  }

  static String _boardLemma(String line) {
    final String t = line.trim();
    // "tree (树)" / "tree · 树" / bare "tree"
    final Match? m = RegExp(r"([A-Za-z][A-Za-z'-]{1,24})").firstMatch(t);
    if (m == null) return '';
    return normalizeWord(m.group(1)!);
  }

  String get _episodeId =>
      'guided:${_script?.scriptId.isNotEmpty == true ? _script!.scriptId : widget.materialId}';

  bool _isWordFavorited(String lemma) {
    if (lemma.isEmpty) return false;
    if (_favoritedWords.contains(lemma)) return true;
    return ref.read(wordBookProvider).any(
          (WordEntry e) => e.favorite && e.word == lemma,
        );
  }

  bool _isSentenceFavorited(String english) {
    final String en = normalizeLexeme(english);
    if (en.isEmpty) return false;
    if (_favoritedSentences.contains(en)) return true;
    return ref.read(wordBookProvider.notifier).containsFavoriteSentence(
          english: en,
          episodeId: _episodeId,
        );
  }

  void _favoriteBoardWord(String line) {
    final String lemma = _boardLemma(line);
    if (lemma.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('这条板书没有可收藏的英文词')),
      );
      return;
    }
    final DhSegment? seg = _current;
    final String sentence = (seg?.demoText.trim().isNotEmpty ?? false)
        ? seg!.demoText.trim()
        : lemma;
    final bool ok = ref.read(wordBookProvider.notifier).addFavoriteWord(
          rawWord: lemma,
          episodeId: _episodeId,
          course: '伴学互动课',
          episode: shortCompanionHook(
            _script?.title ?? '',
            fallback: widget.materialId,
          ),
          time: DateTime.now().toIso8601String(),
          lineKey: 'guided:${seg?.nodeId ?? _index}:$lemma',
          sentence: sentence,
          chinese: line.contains('（') || line.contains('(')
              ? line
              : '',
          generatedDefinition: line != lemma ? line : null,
        );
    if (!mounted) return;
    if (ok) {
      setState(() => _favoritedWords.add(lemma));
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(ok ? '已收藏「$lemma」到单词本' : '无法收藏「$lemma」')),
    );
  }

  void _favoriteDemoSentence() {
    final DhSegment? seg = _current;
    final String demo = (seg?.demoText ?? '').trim();
    if (demo.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('当前没有可收藏的示范句')),
      );
      return;
    }
    if (_isSentenceFavorited(demo)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('该句子已在句子库')),
      );
      return;
    }
    final bool ok = ref.read(wordBookProvider.notifier).addFavoriteWord(
          rawWord: demo,
          episodeId: _episodeId,
          course: '伴学互动课',
          episode: shortCompanionHook(
            _script?.title ?? '',
            fallback: widget.materialId,
          ),
          time: DateTime.now().toIso8601String(),
          lineKey: 'guided:${seg?.nodeId ?? _index}:demo',
          sentence: demo,
          chinese: '',
          cardKind: VocabCardKind.pattern,
        );
    if (!mounted) return;
    if (ok) {
      setState(() => _favoritedSentences.add(normalizeLexeme(demo)));
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(ok ? '已收藏示范句到句子库' : '无法收藏该句子')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF1A1240),
      child: CompanionScenicShell(
        showBottomBrand: false,
        topBar: Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 12, 0),
          child: Row(
            children: <Widget>[
              IconButton(
                onPressed: _closeLayer,
                icon: const Icon(
                  Icons.close_rounded,
                  color: CompanionCourseTokens.text,
                ),
              ),
              const CompanionTopLogoBadge(),
              const Spacer(),
            ],
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (_script != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: (_index + 1) / _script!.segments.length,
                    minHeight: 5,
                    backgroundColor:
                        CompanionCourseTokens.pill.withValues(alpha: 0.8),
                    color: CompanionCourseTokens.mintCta,
                  ),
                ),
              ),
            Expanded(child: _buildBody()),
          ],
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_state == DhGuideState.loading) {
      final bool generating =
          widget.preferGenerated && (widget.scriptId ?? '').trim().isEmpty;
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: const LinearProgressIndicator(
                  minHeight: 8,
                  backgroundColor: CompanionCourseTokens.pill,
                  color: CompanionCourseTokens.cyan,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                generating ? '正在生成专属精讲课件…' : '数字人准备中…',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: CompanionCourseTokens.muted,
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
              ),
              if (generating) ...<Widget>[
                const SizedBox(height: 8),
                Text(
                  '编排讲解 · 跟读 · 四选一 · 中译英',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: CompanionCourseTokens.muted.withValues(alpha: 0.85),
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }
    if (_state == DhGuideState.pendingAnchor) {
      final bool quota = (_error ?? '').contains('次数') ||
          (_error ?? '').contains('暂未开通');
      return _MessagePane(
        title: quota ? '今日次数已用完' : '暂无讲解脚本',
        body: _error ?? '请先在内容页选择已配置的素材。',
        actionLabel: '返回',
        onAction: () => Navigator.of(context).pop(),
      );
    }
    if (_state == DhGuideState.finished) {
      final Map<String, dynamic>? today = _todayAfter;
      final String todayLine = today == null
          ? '刚才都是和老师的语音互动。可以回去继续学内容，或接着和伴学开口聊。'
          : '今日一起练了 ${today['dh_nodes'] ?? 0} 段，'
              '完成 ${today['dh_sessions'] ?? 0} 次对话。'
              '${today['guided_done'] == true ? ' 口语轨道已推进。' : ''}';
      return _MessagePane(
        title: '这节课先到这里',
        body: todayLine,
        actionLabel: '继续和伴学语音聊',
        onAction: _openTutor,
        secondaryLabel: '先结束',
        onSecondary: () => Navigator.of(context).pop(),
      );
    }
    final DhSegment? seg = _current;
    if (seg == null) {
      return _MessagePane(
        title: '讲解异常',
        body: '无法加载当前节点。',
        actionLabel: '关闭',
        onAction: () => Navigator.of(context).pop(),
      );
    }
    final bool interactive = seg.needsResponse;
    final String cue = _interactionCue(seg);
    final LearningSettingsState settings =
        ref.watch(learningSettingsProvider);
    final DigitalHumanPersona persona = settings.selectedDigitalHuman;
    final bool useCartoonLips =
        settings.cartoonDigitalHuman && persona.hasMotionAtlas;
    final bool listening = _state == DhGuideState.asking;
    final String stageCaption = reactionCaption(_scoreReaction) ??
        (_speaking
            ? '老师讲解中'
            : (_state == DhGuideState.asking
                ? '轮到你'
                : persona.displayName));
    final CoachMotion? reaction = _scoreReaction;
    final CoachMotion stageMotion = reaction ??
        (_speaking
            ? CoachMotion.speaking
            : listening
                ? CoachMotion.listening
                : CoachMotion.idle);
    final bool compactStage = interactive && !_speaking && reaction == null;
    final double stageDiameter = compactStage ? 44 : 72;
    final bool animate = !MediaQuery.disableAnimationsOf(context);
    final Widget fallbackFace = ValueListenableBuilder<CoachViseme>(
      valueListenable: _coachMouth,
      builder: (_, mouth, child) => CompanionDhFace(
        persona: persona,
        motion: stageMotion,
        // 对错反应优先；否则用讲解文案意图（提问/赞许/规律），避免全程 demo。
        expressionOverride: _reactionFace ?? _speechFaceHint,
        // 反馈 TTS 也要张嘴；以前 reaction!=null 时强制闭口，看起来像冻住。
        viseme: animate ? mouth : CoachViseme.closed,
        cartoonEnabled: useCartoonLips,
        // 大尺寸下保留呼吸/眨眼/表情，表情仍用 220ms 交叉淡入而不是硬切
        // （硬切在格与格之间就是"整张脸跳一下"）；mid 帧在这个尺寸仍会
        // 读成整脸闪白，所以继续关掉。
        motionEnabled: animate,
        blinkEnabled: animate,
        frameCrossfade: true,
        useMidFrames: false,
        motionScale: 0.4,
      ),
    );
    final Widget face = animate && persona.id == 'mia'
        ? MiaFace(speech: _mia, motion: stageMotion, fallback: fallbackFace)
        : fallbackFace;
    final Widget stage = CompanionCircularStage(
      diameter: stageDiameter,
      caption: compactStage ? null : stageCaption,
      captionGap: compactStage ? 0 : 6,
      ringWidth: compactStage ? 1.6 : 3,
      ringColor: reaction != null
          ? (reaction == CoachMotion.celebrating
              ? CompanionCourseTokens.gold
              : CompanionCourseTokens.lavender)
          : _speaking
              ? CompanionCourseTokens.lime
              : listening
                  ? CompanionCourseTokens.mintCta
                  : CompanionCourseTokens.cyan,
      child: face,
    );
    final Widget avatarStage = stage;
    final Widget avatar = Center(child: avatarStage);
    // 作答态：44px 圆贴到任务卡头部，与状态文案同排。
    final Widget headerCore = compactStage
        ? Row(
            children: <Widget>[
              avatarStage,
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  stageCaption,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: CompanionCourseTokens.muted,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          )
        : avatar;
    // 尺寸切换在 260ms 内插值，两个形态之间不硬跳。
    final Widget stageHeader = AnimatedSize(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: headerCore,
    );

    final DhQuestion? practiceQ = seg.question;
    final bool choiceTurn = practiceQ?.isChoice ?? false;
    final bool translateTurn = practiceQ?.isTranslate ?? false;
    final bool expressTurn = seg.isExpressTurn;
    final String practiceLabel = _englishOnlyTeacher
        ? (expressTurn
            ? 'Say it your way'
            : choiceTurn
                ? 'Choose one'
                : translateTurn
                    ? 'Translate'
                    : (seg.kind == 'shadow' ? 'Say it aloud' : 'Answer aloud'))
        : (expressTurn
            ? '用自己的话说'
            : choiceTurn
                ? '四选一作答'
                : translateTurn
                    ? '中译英作答'
                    : (seg.kind == 'shadow' ? '开口跟老师说' : '开口回应老师'));
    final IconData practiceIcon = choiceTurn
        ? Icons.checklist_rounded
        : translateTurn
            ? Icons.translate_rounded
            : Icons.mic_rounded;
    final Widget primaryCta = interactive
        ? CompanionLimeButton(
            label: practiceLabel,
            icon: practiceIcon,
            dense: true,
            onPressed: _speaking ? null : () => unawaited(_onPractice()),
          )
        : CompanionLimeButton(
            label: _englishOnlyTeacher ? 'Next →' : '继续听下一段 →',
            icon: Icons.arrow_forward_rounded,
            dense: true,
            onPressed: () => unawaited(_advance()),
          );

    // Dense single-screen teach: DH + one scene card + sticky CTAs (no scroll).
    return Column(
      children: <Widget>[
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                stageHeader,
                SizedBox(height: compactStage ? 4 : 6),
                if (_degraded || _state == DhGuideState.degraded) ...<Widget>[
                  Text(
                    '语音板书模式'
                    '${_playbackMode.isEmpty ? '' : ' · $_playbackMode'}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: CompanionCourseTokens.muted,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                ],
                Flexible(
                  child: SingleChildScrollView(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      child: _LessonSceneCard(
                        key: ValueKey<String>(seg.nodeId),
                        segment: seg,
                        englishOnly: _englishOnlyTeacher,
                        lessonTitle: shortCompanionHook(
                          _script?.title ?? '',
                          fallback:
                              _englishOnlyTeacher ? 'Guided lesson' : '数字人精讲',
                        ),
                        progressLabel: _script == null
                            ? ''
                            : '${_index + 1}/${_script!.segments.length}',
                        status: _speaking
                            ? (_englishOnlyTeacher ? 'Teaching' : '讲解中')
                            : interactive
                                ? (_englishOnlyTeacher
                                    ? (translateTurn
                                        ? 'Translate'
                                        : choiceTurn
                                            ? 'Choose'
                                            : expressTurn
                                                ? 'Speak'
                                                : 'Shadow')
                                    : (translateTurn
                                        ? '中译英'
                                        : choiceTurn
                                            ? '四选一'
                                            : expressTurn
                                                ? '自由说'
                                                : '跟读'))
                                : (_englishOnlyTeacher ? 'Listen' : '听讲'),
                        fallback: cue,
                        compact: true,
                        hideDemo: choiceTurn || translateTurn,
                        heroBoard: translateTurn
                            ? extractTranslateSourceCn(
                                prompt: practiceQ?.prompt ?? '',
                                board: seg.board,
                              )
                            : '',
                        boardFavorited: (String lemma) =>
                            _isWordFavorited(lemma),
                        onFavoriteBoard: _favoriteBoardWord,
                        demoFavorited: _isSentenceFavorited(seg.demoText),
                        onFavoriteDemo: seg.demoText.trim().isEmpty
                            ? null
                            : _favoriteDemoSentence,
                        onWordClip: _clipWordHint.isNotEmpty
                            ? () => unawaited(
                                  launchWordClipForCard(
                                    context,
                                    ref,
                                    word: _clipWordHint,
                                  ),
                                )
                            : null,
                        clipWord: _clipWordHint,
                      ),
                    ),
                  ),
                ),
                if (_lastScoreLabel != null) ...<Widget>[
                  const SizedBox(height: 4),
                  Text(
                    _lastScoreLabel!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: CompanionCourseTokens.mintCta,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                ],
                if (_pullbackHint.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 2),
                  Text(
                    _pullbackHint,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: CompanionCourseTokens.gold,
                      fontWeight: FontWeight.w600,
                      fontSize: 12,
                    ),
                  ),
                ],
                if (widget.mode == 'duplex') ...<Widget>[
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 40,
                    child: TextField(
                      controller: _duplexInput,
                      style: const TextStyle(
                        color: CompanionCourseTokens.text,
                        fontSize: 13,
                      ),
                      decoration: InputDecoration(
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        hintText: '课中插话…',
                        filled: true,
                        fillColor: CompanionCourseTokens.pill,
                        hintStyle: TextStyle(
                          color: CompanionCourseTokens.muted
                              .withValues(alpha: 0.7),
                          fontSize: 12,
                        ),
                        suffixIcon: IconButton(
                          icon: const Icon(Icons.send_rounded, size: 18),
                          color: CompanionCourseTokens.cyan,
                          onPressed: () => unawaited(_onDuplexSubmit()),
                        ),
                      ),
                      onSubmitted: (_) => unawaited(_onDuplexSubmit()),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        // Sticky action bar — always visible on one screen.
        Material(
          color: CompanionCourseTokens.cardSolid.withValues(alpha: 0.94),
          elevation: 8,
          shadowColor: Colors.black54,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _speaking
                              ? () => unawaited(_abortSpeech())
                              : () =>
                                  unawaited(_speakNarration(chain: false)),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: _speaking
                                ? CompanionCourseTokens.coral
                                : CompanionCourseTokens.text,
                            side: BorderSide(
                              color: _speaking
                                  ? CompanionCourseTokens.coral
                                  : CompanionCourseTokens.cyan
                                      .withValues(alpha: 0.45),
                              width: 1.2,
                            ),
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(vertical: 8),
                          ),
                          icon: Icon(
                            _speaking
                                ? Icons.stop_circle_outlined
                                : Icons.hearing_rounded,
                            size: 18,
                          ),
                          label: Text(
                            _speaking ? '停下' : '再听',
                            style: const TextStyle(fontSize: 13),
                          ),
                        ),
                      ),
                      if (seg.demoText.isNotEmpty &&
                          seg.demoText != seg.narration &&
                          !choiceTurn &&
                          !translateTurn) ...<Widget>[
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _speaking
                                ? null
                                : () => unawaited(_speakDemo()),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: CompanionCourseTokens.cyan,
                              side: BorderSide(
                                color: CompanionCourseTokens.cyan
                                    .withValues(alpha: 0.7),
                                width: 1.2,
                              ),
                              visualDensity: VisualDensity.compact,
                              padding:
                                  const EdgeInsets.symmetric(vertical: 8),
                            ),
                            icon: const Icon(
                              Icons.record_voice_over_outlined,
                              size: 18,
                            ),
                            label: const Text(
                              '示范',
                              style: TextStyle(fontSize: 13),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (_clipWordHint.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 6),
                    OutlinedButton.icon(
                      onPressed: () => unawaited(
                        launchWordClipForCard(
                          context,
                          ref,
                          word: _clipWordHint,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: CompanionCourseTokens.cyan,
                        side: BorderSide(
                          color: CompanionCourseTokens.cyan
                              .withValues(alpha: 0.55),
                        ),
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(vertical: 8),
                      ),
                      icon: const Icon(Icons.movie_filter_outlined, size: 18),
                      label: Text(
                        '影视例句 · $_clipWordHint',
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                  ],
                  const SizedBox(height: 6),
                  primaryCta,
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

String? reactionCaption(CoachMotion? motion) {
  return switch (motion) {
    CoachMotion.celebrating => '惊喜！',
    CoachMotion.encouraging => '加油！',
    _ => null,
  };
}

class _LessonSceneCard extends StatelessWidget {
  const _LessonSceneCard({
    required this.segment,
    required this.status,
    required this.fallback,
    this.lessonTitle = '',
    this.progressLabel = '',
    this.compact = false,
    this.englishOnly = false,
    this.hideDemo = false,
    this.heroBoard = '',
    this.demoFavorited = false,
    this.onFavoriteDemo,
    this.boardFavorited,
    this.onFavoriteBoard,
    this.onWordClip,
    this.clipWord = '',
    super.key,
  });

  final DhSegment segment;
  final String status;
  final String fallback;
  final String lessonTitle;
  final String progressLabel;
  final bool compact;
  final bool englishOnly;
  final bool hideDemo;
  final String heroBoard;
  final bool demoFavorited;
  final VoidCallback? onFavoriteDemo;
  final bool Function(String lemma)? boardFavorited;
  final void Function(String line)? onFavoriteBoard;
  final VoidCallback? onWordClip;
  final String clipWord;

  @override
  Widget build(BuildContext context) {
    final String hook = shortCompanionHook(
      segment.title,
      fallback: englishOnly
          ? switch (segment.kind) {
              'shadow' => 'Say it with me',
              'quiz' => 'Your turn',
              'summary' => 'Wrap-up',
              _ => 'Meet the word',
            }
          : switch (segment.kind) {
              'shadow' => '跟我念这句',
              'quiz' => '开口练一练',
              'summary' => '小结一下',
              _ => '从这棵树说起',
            },
    );
    final String focusLine =
        segment.board.isNotEmpty ? segment.board.first : '';
    final Match? focusMatch =
        RegExp(r"([A-Za-z][A-Za-z'-]{1,24})").firstMatch(focusLine);
    final String focusWord = (focusMatch?.group(1) ?? '').trim();
    final bool wordStarred = focusWord.isNotEmpty &&
        (boardFavorited?.call(focusWord.toLowerCase()) ?? false);
    final String title = lessonTitle.trim();
    final String progress = progressLabel.trim();
    // 音素提示只在有明确目标词时出现：clipWord 优先，其次是板第一条里的词。
    final String phonemeWord =
        clipWord.trim().isNotEmpty ? clipWord.trim() : focusWord;
    // Kid-readable type: compact teach still uses larger body/lemma than lobby.
    final double hookSize = compact ? 14 : 13;
    final double lemmaSize = compact ? 30 : 28;
    final double bodySize = compact ? 17 : 15;
    final double exampleSize = compact ? 16 : 15;
    final int narrationLines = compact ? 4 : 5;
    final Widget card = CompanionGlassCard(
      padding: compact
          ? const EdgeInsets.fromLTRB(14, 12, 14, 12)
          : const EdgeInsets.fromLTRB(16, 14, 16, 14),
      radius: compact ? 18 : 22,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (title.isNotEmpty || progress.isNotEmpty) ...<Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                if (title.isNotEmpty)
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: CompanionCourseTokens.text,
                        fontSize: compact ? 16 : 15,
                        height: 1.25,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  )
                else
                  const Spacer(),
                if (progress.isNotEmpty) ...<Widget>[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: CompanionCourseTokens.pill,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: CompanionCourseTokens.mintCta
                            .withValues(alpha: 0.55),
                      ),
                    ),
                    child: Text(
                      progress,
                      style: const TextStyle(
                        color: CompanionCourseTokens.mintCta,
                        fontSize: 13,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            SizedBox(height: compact ? 8 : 10),
          ],
          Row(
            children: <Widget>[
              Flexible(
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: compact ? 10 : 10,
                    vertical: compact ? 4 : 4,
                  ),
                  decoration: BoxDecoration(
                    color: CompanionCourseTokens.pill,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color:
                          CompanionCourseTokens.cyan.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Text(
                    hook,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: CompanionCourseTokens.cyan,
                      fontSize: hookSize,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                status,
                style: TextStyle(
                  color: CompanionCourseTokens.muted,
                  fontSize: compact ? 12 : 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (onFavoriteDemo != null || focusWord.isNotEmpty)
                IconButton(
                  tooltip: demoFavorited || wordStarred ? '已收藏' : '收藏',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: BoxConstraints(
                    minWidth: compact ? 32 : 32,
                    minHeight: compact ? 32 : 32,
                  ),
                  onPressed: focusWord.isNotEmpty && onFavoriteBoard != null
                      ? () => onFavoriteBoard!(focusWord)
                      : onFavoriteDemo,
                  icon: Icon(
                    (demoFavorited || wordStarred)
                        ? Icons.star_rounded
                        : Icons.star_border_rounded,
                    color: (demoFavorited || wordStarred)
                        ? CompanionCourseTokens.star
                        : CompanionCourseTokens.muted,
                    size: compact ? 22 : 22,
                  ),
                ),
            ],
          ),
          if (heroBoard.trim().isNotEmpty) ...<Widget>[
            SizedBox(height: compact ? 10 : 12),
            Container(
              width: double.infinity,
              padding: EdgeInsets.fromLTRB(
                compact ? 12 : 14,
                compact ? 14 : 16,
                compact ? 12 : 14,
                compact ? 14 : 16,
              ),
              decoration: BoxDecoration(
                color: CompanionCourseTokens.pill,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: CompanionCourseTokens.star.withValues(alpha: 0.55),
                  width: 1.4,
                ),
              ),
              child: Text(
                heroBoard.trim(),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: CompanionCourseTokens.star,
                  fontSize: compact ? 24 : 22,
                  height: 1.25,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ] else if (focusWord.isNotEmpty) ...<Widget>[
            SizedBox(height: compact ? 8 : 10),
            Text(
              focusWord,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: CompanionCourseTokens.star,
                fontSize: lemmaSize,
                height: 1.1,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
          if (phonemeWord.isNotEmpty) ...<Widget>[
            SizedBox(height: compact ? 6 : 8),
            WordPhonemeHint(
              word: phonemeWord,
              surface: 'guided_lesson',
              compact: true,
              cardSize: compact ? 44 : 52,
            ),
          ],
          SizedBox(height: compact ? 8 : 8),
          Text(
            segment.narration.isEmpty ? fallback : segment.narration,
            maxLines: narrationLines,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: CompanionCourseTokens.text,
              fontSize: bodySize,
              height: 1.4,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (!hideDemo && segment.demoText.trim().isNotEmpty) ...<Widget>[
            SizedBox(height: compact ? 10 : 10),
            InkWell(
              onTap: onFavoriteDemo,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                width: double.infinity,
                padding: EdgeInsets.fromLTRB(
                  compact ? 12 : 12,
                  compact ? 10 : 10,
                  compact ? 10 : 10,
                  compact ? 10 : 10,
                ),
                decoration: BoxDecoration(
                  color: CompanionCourseTokens.pill.withValues(alpha: 0.9),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: CompanionCourseTokens.cyan.withValues(alpha: 0.28),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        '例：${segment.demoText}',
                        maxLines: compact ? 3 : 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: CompanionCourseTokens.cyan,
                          fontSize: exampleSize,
                          height: 1.35,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (onFavoriteDemo != null) ...<Widget>[
                      const SizedBox(width: 6),
                      Icon(
                        demoFavorited
                            ? Icons.star_rounded
                            : Icons.star_border_rounded,
                        size: 18,
                        color: demoFavorited
                            ? CompanionCourseTokens.star
                            : CompanionCourseTokens.muted,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
          if (onWordClip != null && clipWord.isNotEmpty) ...<Widget>[
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: onWordClip,
                style: TextButton.styleFrom(
                  foregroundColor: CompanionCourseTokens.cyan,
                  padding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const Icon(Icons.movie_filter_outlined, size: 16),
                label: Text(
                  '影视例句 · $clipWord',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
    if (!compact) return card;
    return Align(alignment: Alignment.topCenter, child: card);
  }
}

class _MessagePane extends StatelessWidget {
  const _MessagePane({
    required this.title,
    required this.body,
    required this.actionLabel,
    required this.onAction,
    this.secondaryLabel,
    this.onSecondary,
  });

  final String title;
  final String body;
  final String actionLabel;
  final VoidCallback onAction;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(28),
      child: CompanionGlassCard(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w900,
                color: CompanionCourseTokens.text,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              body,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 15,
                height: 1.45,
                color: CompanionCourseTokens.muted,
              ),
            ),
            const SizedBox(height: 24),
            CompanionLimeButton(
              label: actionLabel,
              onPressed: onAction,
            ),
            if (secondaryLabel != null && onSecondary != null) ...<Widget>[
              const SizedBox(height: 10),
              TextButton(
                onPressed: onSecondary,
                style: TextButton.styleFrom(
                  foregroundColor: CompanionCourseTokens.cyan,
                ),
                child: Text(secondaryLabel!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}


// A book has many lessons. Numeric keys also keep IDs out of vocabulary extraction.
String guidedPageKey(String book, String page) => sha256
    .convert(utf8.encode(jsonEncode([book, page])))
    .bytes.take(16).map((b) => b.toString().padLeft(3, '0')).join();
