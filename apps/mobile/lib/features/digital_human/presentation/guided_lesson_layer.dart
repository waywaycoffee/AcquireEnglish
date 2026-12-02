import 'dart:async';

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
import '../../shared/data/word_pronunciation_service.dart';
import '../../words/domain/vocab_card_kind.dart';
import '../../words/presentation/word_book_provider.dart';
import '../../words/presentation/word_clip_launch.dart';
import '../data/digital_human_catalog.dart';
import '../data/guided_lesson_client.dart';
import '../domain/coach_animation_timeline.dart';
import '../domain/coach_explain_style.dart';
import '../domain/guided_lesson.dart';
import 'coach_explain_style_provider.dart';
import 'guided_lesson_score_celebration.dart';
import 'widgets/cartoon_coach_sprite.dart';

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

class _GuidedLessonLayerState extends ConsumerState<GuidedLessonLayer>
    with SingleTickerProviderStateMixin {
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
  bool _pulseWanted = false;
  Map<String, dynamic>? _todayAfter;
  final Set<String> _favoritedWords = <String>{};
  final Set<String> _favoritedSentences = <String>{};

  late final AnimationController _pulse;
  CoachViseme _coachMouth = CoachViseme.closed;
  CoachAnimationTimeline? _mouthTimeline;
  DateTime? _mouthClockStart;
  Timer? _mouthTicker;
  int _speakGen = 0;

  @override
  void initState() {
    super.initState();
    // Idle atlas is still — only breathe while speaking/listening.
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
    unawaited(_boot());
  }

  void _syncPulse({required bool active}) {
    if (active) {
      if (!_pulse.isAnimating) _pulse.repeat(reverse: true);
      return;
    }
    if (_pulse.isAnimating) {
      _pulse.stop();
      _pulse.value = 0;
    }
  }

  @override
  void dispose() {
    _mouthTicker?.cancel();
    _pulse.dispose();
    _duplexInput.dispose();
    super.dispose();
  }

  /// Drive closed/wide mouth beats while TTS speaks (~4–5 fps).
  void _beginDigitalMouth(String text, {Duration? estimated}) {
    final String speak = text.trim();
    if (speak.isEmpty) return;
    final Duration dur =
        estimated ??
        Duration(milliseconds: (speak.length * 55).clamp(800, 12000));
    _mouthTimeline = CoachAnimationTimeline.estimate(speak, dur);
    _mouthClockStart = DateTime.now();
    _mouthTicker?.cancel();
    setState(() => _coachMouth = CoachViseme.open);
    _mouthTicker = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (!mounted || _mouthTimeline == null || _mouthClockStart == null) {
        return;
      }
      final CoachViseme next = _mouthTimeline!.mouthAt(
        DateTime.now().difference(_mouthClockStart!),
        playing: true,
      );
      final CoachViseme stable = next == CoachViseme.closed
          ? CoachViseme.closed
          : CoachViseme.open;
      if (stable != _coachMouth) {
        setState(() => _coachMouth = stable);
      }
    });
  }

  void _endDigitalMouth() {
    _mouthTicker?.cancel();
    _mouthTicker = null;
    _mouthTimeline = null;
    _mouthClockStart = null;
    if (!mounted) {
      _coachMouth = CoachViseme.closed;
      return;
    }
    if (_coachMouth != CoachViseme.closed) {
      setState(() => _coachMouth = CoachViseme.closed);
    }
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
        materialId: mid.isEmpty ? 'guided' : mid,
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
            ? '素材 $mtype/$mid 的数字人精讲；请围绕真实学习内容出课，不要用与素材无关的通用套话。'
            : context,
        forceRegenerate: false,
        withTts: true,
        startSession: false,
        explainStyle: style.storageValue,
      );
      final String sid =
          '${lesson['script_id'] ?? lesson['lesson_id'] ?? ''}'.trim();
      return sid.isEmpty ? null : sid;
    } catch (_) {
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
      setState(() {
        _script = result.script;
        _session = result.session;
        _index = 0;
        _degraded = result.degraded;
        _playbackMode = result.playbackMode;
        _state = result.degraded ? DhGuideState.degraded : DhGuideState.explaining;
      });
      unawaited(_speakNarration());
    } on GuidedLessonQuotaException catch (e) {
      if (!mounted) return;
      setState(() {
        _state = DhGuideState.pendingAnchor;
        _error = e.message;
      });
    } catch (_) {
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
        unawaited(_speakNarration());
      }
    }
  }

  bool get _englishOnlyTeacher =>
      !ref.read(coachExplainStyleProvider).speaksChinese;

  String _coachFeedbackLine(double score, {bool? passed}) {
    final bool en = _englishOnlyTeacher;
    if (passed == true || score >= 85) {
      return en
          ? 'That sounded natural — nice work! Let’s keep going.'
          : '老师听到了，说得很自然，我们继续下一段。';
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

  Future<void> _speakUtterance(String text, {String? recordedUrl}) async {
    final String spoken = text.trim();
    if (spoken.isEmpty) return;
    final int gen = ++_speakGen;
    _beginDigitalMouth(spoken);
    try {
      await ref.read(wordPronunciationServiceProvider).speak(
            spoken,
            language: _ttsLanguageFor(spoken),
            recordedUrl: (recordedUrl == null || recordedUrl.trim().isEmpty)
                ? null
                : recordedUrl.trim(),
          );
    } finally {
      if (gen == _speakGen) {
        _endDigitalMouth();
      }
    }
  }

  bool _shouldAutoSpeakDemo(DhSegment seg) {
    final String demo = seg.demoText.trim();
    if (demo.isEmpty) return false;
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
    setState(() => _speaking = true);
    try {
      await _speakUtterance(text, recordedUrl: seg?.demoAudioUrl);
    } catch (_) {
      // Local TTS may be unavailable; text board remains usable.
    } finally {
      if (mounted) setState(() => _speaking = false);
    }
  }

  /// Voice-first segment driver: narration → demo (if promised/available) →
  /// open mic for shadow/quiz, or auto-advance after a 示范 handoff.
  Future<void> _speakNarration({bool chain = true}) async {
    final DhSegment? seg = _current;
    if (seg == null) return;
    final String spoken = seg.narration.trim().isNotEmpty
        ? seg.narration.trim()
        : (seg.question?.prompt.trim().isNotEmpty ?? false)
            ? seg.question!.prompt.trim()
            : seg.demoText.trim();
    if (spoken.isEmpty || _speaking) return;
    setState(() => _speaking = true);
    try {
      // Lecture/summary: prefer pregenerated OSS audio on demo_audio_url.
      final String? recorded = (seg.kind == 'explain' || seg.kind == 'summary') &&
              seg.demoAudioUrl.trim().isNotEmpty
          ? seg.demoAudioUrl.trim()
          : null;
      await _speakUtterance(spoken, recordedUrl: recorded);
    } catch (_) {
    } finally {
      if (mounted) setState(() => _speaking = false);
    }
    if (!chain || !mounted) return;
    await _continueAfterNarration(seg);
  }

  Future<void> _continueAfterNarration(DhSegment seg) async {
    if (!mounted || !identical(seg, _current)) return;

    final bool promisedDemo = seg.narration.contains('示范') ||
        seg.narration.contains('听我先') ||
        seg.narration.contains('请听我');
    bool playedDemo = false;
    if (_shouldAutoSpeakDemo(seg)) {
      await Future<void>.delayed(const Duration(milliseconds: 350));
      if (!mounted || !identical(seg, _current) || _speaking ||
          _state == DhGuideState.asking) return;
      await _speakDemo();
      playedDemo = true;
    }

    if (!mounted || !identical(seg, _current)) return;

    if (seg.needsResponse) {
      await Future<void>.delayed(const Duration(milliseconds: 450));
      if (!mounted || !identical(seg, _current) || _speaking) return;
      await _onPractice();
      return;
    }

    // 「听我先示范一遍」 must not stall on an explain node after the demo.
    if (promisedDemo && (playedDemo || seg.demoText.trim().isNotEmpty)) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      if (!mounted || !identical(seg, _current) || _speaking) return;
      await _advance();
    }
  }

  String _interactionCue(DhSegment seg) {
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

  Future<void> _onPractice() async {
    final DhSegment? seg = _current;
    if (seg == null ||
        !seg.needsResponse ||
        _speaking ||
        _state == DhGuideState.asking) {
      return;
    }
    final DhQuestion? q = seg.question;
    final String target =
        (q?.reference.isNotEmpty ?? false) ? q!.reference : seg.demoText;
    if (target.isEmpty) {
      await _advance(passed: true);
      return;
    }
    setState(() => _state = DhGuideState.asking);
    PronunciationAssessmentResult? scored;
    await showPronunciationAssessmentDialog(
      context,
      target: PronunciationAssessmentTarget.wordOnly(target),
      episodeId: 'dh:${_script?.scriptId ?? ''}:${seg.nodeId}',
      onResult: (PronunciationAssessmentResult result) {
        scored = result;
      },
    );
    if (!mounted) return;
    final PronunciationAssessmentResult? result = scored;
    if (result == null) {
      if (_state == DhGuideState.asking) {
        setState(() => _state = DhGuideState.explaining);
      }
      return;
    }
    final double score = result.suggestedScore ?? result.accuracy ?? 0;
    final bool passed = score >= (q?.passScore ?? 80);
    final String line = _coachFeedbackLine(score, passed: passed);
    setState(() {
      _state = DhGuideState.feedback;
      _lastScoreLabel = line;
    });
    final LearningSettingsState settings = ref.read(learningSettingsProvider);
    final DigitalHumanPersona persona = settings.selectedDigitalHuman;
    // Oral-class style: happy teacher voice + stars + SFX + big encourage dialog.
    unawaited(_speakUtterance(line));
    await showGuidedLessonScoreCelebration(
      context,
      score: score,
      passed: passed,
      teacherLine: line,
      teacherAsset: persona.assetPath,
    );
    if (!mounted) return;
    await _abortSpeech();
    await _advance(score: score, passed: passed);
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
      return;
    }
    setState(() => _pullbackHint = '已记下你的问题，讲解结束后可去随时问伴读深挖。');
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

  /// Prefer word-material id; else first single-token English board line.
  String get _clipWordHint {
    if (widget.materialType.trim().toLowerCase() == 'word') {
      final String mid = normalizeWord(
        widget.materialId.split(RegExp(r'[+,]')).first,
      );
      if (mid.isNotEmpty) return mid;
    }
    final DhSegment? seg = _current;
    if (seg == null) return '';
    for (final String line in seg.board) {
      final String lemma = _boardLemma(line);
      if (lemma.isNotEmpty) return lemma;
    }
    return '';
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
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  shortCompanionHook(
                    _script?.title ?? '',
                    fallback: '数字人精讲',
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: CompanionCourseTokens.text,
                  ),
                ),
              ),
              if (_script != null)
                Text(
                  '${_index + 1}/${_script!.segments.length}',
                  style: const TextStyle(
                    color: CompanionCourseTokens.muted,
                    fontWeight: FontWeight.w700,
                  ),
                ),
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
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const CircularProgressIndicator(color: CompanionCourseTokens.cyan),
            const SizedBox(height: 16),
            Text(
              widget.preferGenerated && (widget.scriptId ?? '').trim().isEmpty
                  ? '正在生成专属精讲课件…'
                  : '数字人准备中…',
              style: const TextStyle(
                color: CompanionCourseTokens.muted,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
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
        settings.cartoonDigitalHuman && persona.hasCartoonAtlas;
    final bool listening = _state == DhGuideState.asking;
    final bool wantPulse = _speaking || listening;
    if (wantPulse != _pulseWanted) {
      _pulseWanted = wantPulse;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncPulse(active: _pulseWanted);
      });
    }
    final String stageCaption = _speaking
        ? (useCartoonLips ? '老师正在讲解…' : '老师在说…')
        : (_state == DhGuideState.asking
            ? '轮到你开口…'
            : (useCartoonLips
                ? '${persona.displayName} · 数字人'
                : persona.displayName));
    final CoachViseme mouth = !_speaking
        ? CoachViseme.closed
        : (_mouthTimeline != null ? _coachMouth : CoachViseme.open);
    final Widget face = useCartoonLips
        ? ColoredBox(
            color: const Color(0xFF18122A),
            child: CartoonCoachSprite(
              asset: persona.cartoonAssetPath,
              mouth: mouth,
              phase: 0,
              transitionDuration: Duration.zero,
              motion: _speaking
                  ? CoachMotion.speaking
                  : listening
                      ? CoachMotion.listening
                      : CoachMotion.idle,
            ),
          )
        : Image.asset(
            persona.assetPath,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => ColoredBox(
              color: CompanionCourseTokens.pill,
              child: Icon(
                Icons.face_retouching_natural_rounded,
                color: CompanionCourseTokens.cyan.withValues(alpha: 0.9),
                size: 52,
              ),
            ),
          );
    final Widget avatar = Center(
      child: AnimatedBuilder(
        animation: _pulse,
        builder: (BuildContext context, Widget? child) {
          final double scale = _speaking
              ? 1.0 + (_pulse.value * 0.03)
              : listening
                  ? 1.0 + (_pulse.value * 0.015)
                  : 1.0;
          return Transform.scale(scale: scale, child: child);
        },
        child: CompanionCircularStage(
          diameter: 128,
          caption: stageCaption,
          ringColor: _speaking
              ? CompanionCourseTokens.lime
              : listening
                  ? CompanionCourseTokens.mintCta
                  : CompanionCourseTokens.cyan,
          child: face,
        ),
      ),
    );

    final Widget primaryCta = interactive
        ? CompanionLimeButton(
            label: seg.kind == 'shadow' ? '开口跟老师说' : '开口回应老师',
            icon: Icons.mic_rounded,
            onPressed: _speaking ? null : () => unawaited(_onPractice()),
          )
        : CompanionLimeButton(
            label: '继续听下一段 →',
            icon: Icons.arrow_forward_rounded,
            onPressed: () => unawaited(_advance()),
          );

    return Column(
      children: <Widget>[
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            children: <Widget>[
              avatar,
              const SizedBox(height: 10),
              if (_degraded || _state == DhGuideState.degraded) ...<Widget>[
                CompanionGlassCard(
                  padding: const EdgeInsets.all(10),
                  borderColor:
                      CompanionCourseTokens.lavender.withValues(alpha: 0.55),
                  child: Text(
                    '老师正在用语音板书陪你练（视频暂未命中'
                    '${_playbackMode.isEmpty ? '' : ' · $_playbackMode'}）。'
                    '全程请听我说、再开口。',
                    style: const TextStyle(
                      color: CompanionCourseTokens.muted,
                      fontSize: 12,
                      height: 1.3,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: _LessonSceneCard(
                  key: ValueKey<String>(seg.nodeId),
                  segment: seg,
                  status: _speaking
                      ? '老师正在讲解'
                      : interactive
                          ? '开口练习'
                          : '听老师讲',
                  fallback: cue,
                  boardFavorited: (String lemma) => _isWordFavorited(lemma),
                  onFavoriteBoard: _favoriteBoardWord,
                  demoFavorited: _isSentenceFavorited(seg.demoText),
                  onFavoriteDemo: seg.demoText.trim().isEmpty
                      ? null
                      : _favoriteDemoSentence,
                ),
              ),
              if (seg.board.isNotEmpty) ...<Widget>[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: seg.board
                      .map(
                        (String line) {
                          final String lemma = _boardLemma(line);
                          final bool clipable = lemma.isNotEmpty &&
                              wordClipBadgeVisible(lemma);
                          final bool favorited =
                              lemma.isNotEmpty && _isWordFavorited(lemma);
                          return Material(
                            color: CompanionCourseTokens.pill,
                            borderRadius: BorderRadius.circular(999),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(999),
                              onTap: lemma.isNotEmpty
                                  ? () => _favoriteBoardWord(line)
                                  : null,
                              onLongPress: clipable
                                  ? () => unawaited(
                                        launchWordClipForCard(
                                          context,
                                          ref,
                                          word: lemma,
                                        ),
                                      )
                                  : null,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: favorited
                                        ? CompanionCourseTokens.star
                                        : CompanionCourseTokens.cyan
                                            .withValues(alpha: 0.4),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    Text(
                                      line,
                                      style: const TextStyle(
                                        color: CompanionCourseTokens.muted,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    if (lemma.isNotEmpty) ...<Widget>[
                                      const SizedBox(width: 4),
                                      Icon(
                                        favorited
                                            ? Icons.star_rounded
                                            : Icons.star_border_rounded,
                                        size: 14,
                                        color: favorited
                                            ? CompanionCourseTokens.star
                                            : CompanionCourseTokens.muted,
                                      ),
                                    ],
                                    if (clipable) ...<Widget>[
                                      const SizedBox(width: 4),
                                      const Icon(
                                        Icons.movie_filter_outlined,
                                        size: 13,
                                        color: CompanionCourseTokens.cyan,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      )
                      .toList(growable: false),
                ),
              ],
              if (_clipWordHint.isNotEmpty &&
                  wordClipBadgeVisible(_clipWordHint)) ...<Widget>[
                const SizedBox(height: 8),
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
                      color: CompanionCourseTokens.cyan.withValues(alpha: 0.55),
                    ),
                    backgroundColor: CompanionCourseTokens.pill,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                  icon: const Icon(Icons.movie_filter_outlined, size: 18),
                  label: Text('看影视例句 · $_clipWordHint'),
                ),
              ],
              if (_lastScoreLabel != null) ...<Widget>[
                const SizedBox(height: 8),
                Text(
                  _lastScoreLabel!,
                  style: const TextStyle(
                    color: CompanionCourseTokens.mintCta,
                    fontWeight: FontWeight.w700,
                    height: 1.35,
                    fontSize: 13,
                  ),
                ),
              ],
              if (_pullbackHint.isNotEmpty) ...<Widget>[
                const SizedBox(height: 6),
                Text(
                  _pullbackHint,
                  style: const TextStyle(
                    color: CompanionCourseTokens.gold,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
              ],
              if (interactive) ...<Widget>[
                const SizedBox(height: 10),
                CompanionGlassCard(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  borderColor:
                      CompanionCourseTokens.lavender.withValues(alpha: 0.55),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const Text(
                        '轮到你了',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: CompanionCourseTokens.lavender,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        cue,
                        style: const TextStyle(
                          fontSize: 15,
                          height: 1.35,
                          fontWeight: FontWeight.w700,
                          color: CompanionCourseTokens.text,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (widget.mode == 'duplex') ...<Widget>[
                const SizedBox(height: 12),
                TextField(
                  controller: _duplexInput,
                  style: const TextStyle(color: CompanionCourseTokens.text),
                  decoration: InputDecoration(
                    labelText: '课中插话（仍围绕本课）',
                    hintText: '用口语问老师一句与当前素材相关的话',
                    filled: true,
                    fillColor: CompanionCourseTokens.pill,
                    labelStyle: const TextStyle(
                      color: CompanionCourseTokens.muted,
                    ),
                    hintStyle: TextStyle(
                      color: CompanionCourseTokens.muted.withValues(alpha: 0.7),
                    ),
                  ),
                  onSubmitted: (_) => unawaited(_onDuplexSubmit()),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: () => unawaited(_onDuplexSubmit()),
                  child: const Text('跟老师说这句'),
                ),
              ],
              const SizedBox(height: 48),
            ],
          ),
        ),
        // Sticky action bar — stop teacher / demo / continue.
        Material(
          color: CompanionCourseTokens.cardSolid.withValues(alpha: 0.92),
          elevation: 8,
          shadowColor: Colors.black54,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _speaking
                            ? () => unawaited(_abortSpeech())
                            : () => unawaited(_speakNarration(chain: false)),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: _speaking
                              ? CompanionCourseTokens.coral
                              : CompanionCourseTokens.text,
                          side: BorderSide(
                            color: _speaking
                                ? CompanionCourseTokens.coral
                                : CompanionCourseTokens.cyan
                                    .withValues(alpha: 0.45),
                            width: 1.3,
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 11),
                        ),
                        icon: Icon(
                          _speaking
                              ? Icons.stop_circle_outlined
                              : Icons.hearing_rounded,
                        ),
                        label: Text(_speaking ? '老师停下' : '再听老师说'),
                      ),
                    ),
                    if (seg.demoText.isNotEmpty &&
                        seg.demoText != seg.narration) ...<Widget>[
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
                              width: 1.3,
                            ),
                            padding:
                                const EdgeInsets.symmetric(vertical: 11),
                          ),
                          icon: const Icon(Icons.record_voice_over_outlined),
                          label: const Text('听示范句'),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 8),
                primaryCta,
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _LessonSceneCard extends StatelessWidget {
  const _LessonSceneCard({
    required this.segment,
    required this.status,
    required this.fallback,
    this.demoFavorited = false,
    this.onFavoriteDemo,
    this.boardFavorited,
    this.onFavoriteBoard,
    super.key,
  });

  final DhSegment segment;
  final String status;
  final String fallback;
  final bool demoFavorited;
  final VoidCallback? onFavoriteDemo;
  final bool Function(String lemma)? boardFavorited;
  final void Function(String line)? onFavoriteBoard;

  @override
  Widget build(BuildContext context) {
    final String hook = shortCompanionHook(
      segment.title,
      fallback: switch (segment.kind) {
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
    return CompanionGlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: CompanionCourseTokens.pill,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: CompanionCourseTokens.cyan.withValues(alpha: 0.45),
                  ),
                ),
                child: Text(
                  hook,
                  style: const TextStyle(
                    color: CompanionCourseTokens.cyan,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const Spacer(),
              Text(
                status,
                style: const TextStyle(
                  color: CompanionCourseTokens.muted,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (onFavoriteDemo != null || focusWord.isNotEmpty)
                IconButton(
                  tooltip: demoFavorited || wordStarred ? '已收藏' : '收藏',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 32,
                    minHeight: 32,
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
                    size: 22,
                  ),
                ),
            ],
          ),
          if (focusWord.isNotEmpty) ...<Widget>[
            const SizedBox(height: 10),
            Text(
              focusWord,
              style: const TextStyle(
                color: CompanionCourseTokens.star,
                fontSize: 28,
                height: 1.1,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            segment.narration.isEmpty ? fallback : segment.narration,
            maxLines: 5,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: CompanionCourseTokens.text,
              fontSize: 14,
              height: 1.4,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (segment.demoText.trim().isNotEmpty) ...<Widget>[
            const SizedBox(height: 10),
            InkWell(
              onTap: onFavoriteDemo,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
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
                        style: const TextStyle(
                          color: CompanionCourseTokens.cyan,
                          fontSize: 15,
                          height: 1.3,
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
          if (focusWord.isNotEmpty && onFavoriteBoard != null) ...<Widget>[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => onFavoriteBoard!(focusWord),
                style: TextButton.styleFrom(
                  foregroundColor: CompanionCourseTokens.star,
                  padding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                ),
                icon: Icon(
                  wordStarred ? Icons.star_rounded : Icons.star_border_rounded,
                  size: 18,
                ),
                label: Text(
                  wordStarred ? '$focusWord ★ 已收藏' : '$focusWord ★ 收藏',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ],
      ),
    );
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
