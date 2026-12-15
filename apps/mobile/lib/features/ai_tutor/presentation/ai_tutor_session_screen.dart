import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../../authentication/presentation/auth_session.dart';
import '../../digital_human/data/digital_human_catalog.dart';
import '../../digital_human/domain/coach_animation_timeline.dart';
import '../../digital_human/domain/mia_speech.dart';
import '../../digital_human/domain/coach_explain_style.dart';
import '../../digital_human/presentation/coach_explain_style_provider.dart';
import '../../digital_human/presentation/widgets/coach_avatar_stage.dart';
import '../../player/domain/pronunciation_assessment.dart';
import '../../player/presentation/widgets/pronunciation_assessment_dialog.dart';
import '../../learn_loop/data/learn_loop_client.dart';
import '../../membership/domain/module_access.dart';
import '../../membership/presentation/premium_gate.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../shared/presentation/coach_overlay_gate.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../words/presentation/word_clip_launch.dart';
import '../data/corpus_client.dart';
import '../data/video_kp_sidecar_loader.dart';
import '../domain/companion_explain_cache.dart';
import '../domain/companion_mode.dart';
import '../domain/companion_teach_policy.dart';
import '../domain/companion_voice_intent.dart';
import '../domain/corpus_teach_pack.dart';
import '../domain/line_teachability.dart';
import '../domain/tutor_focus_material.dart';
import '../domain/tutor_reply_audio.dart';
import '../domain/video_kp_sidecar.dart';
import 'companion_proactive_teach.dart';
import 'immersive_tutor_launch.dart';
import 'tutor_audio_overview_sheet.dart';
import 'tutor_papermorph_screen.dart';
import 'tutor_quiz_sheet.dart';

class _ChatTurn {
  const _ChatTurn({required this.role, required this.text});
  final String role; // user | assistant | system
  final String text;
}

/// Fused session: DH stage + chat (Pencil confirm-ai-tutor-session).
/// Actions: 精讲 / 追问 / 练习 only — no 学习目标.
class AiTutorSessionScreen extends ConsumerStatefulWidget {
  const AiTutorSessionScreen({
    this.materialId = '',
    this.materialType = '',
    this.initialMode = 'guided',
    this.companionModeRaw = '',
    this.contextExcerpt = '',
    this.contextPassage = '',
    this.timedMediaId = '',
    this.timeSeconds,
    this.autoExplain = false,
    this.embedded = false,
    this.proactiveTeach = false,
    this.explainPrompt = '',
    this.skipAutoExplainHint = '',
    this.offerTeachPack = false,
    this.discussionQuestions = const <Map<String, String>>[],
    super.key,
  });

  static const String route = '/ai-tutor/session';

  final String materialId;
  final String materialType;

  /// Legacy session query: `guided` | `ask`
  final String initialMode;

  /// Optional explicit `companion=` (`ask_anytime` | `daily_lesson`).
  final String companionModeRaw;
  final String contextExcerpt;
  final String contextPassage;
  final String timedMediaId;
  final double? timeSeconds;
  final bool autoExplain;

  /// When true (in-player / in-reader sheet), hide nav rail and show「返回素材」.
  final bool embedded;

  /// 伴学：auto-explain knowledge points; honor 懂了 / 停止讲解.
  final bool proactiveTeach;

  /// Override auto-explain prompt (defaults to [kBanxueExplainPrompt]).
  final String explainPrompt;

  /// When auto-explain was withheld (filler cue), show this local reply.
  final String skipAutoExplainHint;

  /// Show「我不懂」entry for the paid teach pack (unified companion contract).
  final bool offerTeachPack;

  /// 绘本 / 小说读完后的讨论题。空则回落到语料检索。
  final List<Map<String, String>> discussionQuestions;

  @override
  ConsumerState<AiTutorSessionScreen> createState() =>
      _AiTutorSessionScreenState();
}

class _AiTutorSessionScreenState extends ConsumerState<AiTutorSessionScreen>
    with SingleTickerProviderStateMixin {
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final List<_ChatTurn> _turns = <_ChatTurn>[];

  late TutorFocusMaterial _focus;
  late List<TutorFocusMaterial> _chips;
  late AnimationController _pulse;
  late CompanionMode _companionMode;
  String? _tutorSessionId;
  bool _busy = false;
  bool _askMode = false;
  List<String> _quickReplies = const <String>[
    '再讲细一点',
    '给我举个例子',
  ];
  static const List<String> _banxueQuickReplies = <String>[
    '懂了',
    '再讲细一点',
    '给我举个例子',
  ];
  bool _voiceDialogue = true;
  /// `cn_teacher` | `native_teacher`
  String _tutorVoiceStyle = 'cn_teacher';
  bool _captionsExpanded = false;
  bool _holdPressed = false;
  bool _recording = false;
  String? _recordingPath;
  final AudioRecorder _recorder = AudioRecorder();
  final _speech = MiaSpeech();
  final TutorReplyAudio _replyAudio = TutorReplyAudio();
  bool _tutorSpeaking = false;
  StreamSubscription<bool>? _replyPlaying;
  StreamSubscription<Duration>? _replyPosition;
  CoachAnimationTimeline? _replyTimeline;
  Duration _replyDuration = Duration.zero;
  CoachViseme _replyMouth = CoachViseme.closed;
  String _spokenText = '';
  bool _pulseWanted = false;
  bool _stagePaused = false;
  CoachMotion? _reaction;
  Timer? _reactionTimer;
  int _nodeIndex = 2;
  static const int _nodeTotal = 4;
  late final String _contextExcerpt;
  late final String _contextPassage;
  late final String _timedMediaId;
  double? _timeSeconds;

  LearnLoopClient _loop() => LearnLoopClient(
        apiBaseUrl: ref.read(learningSettingsProvider).resolvedCloudApiBaseUrl,
        authToken: ref.read(authSessionProvider).accessToken,
      );

  CorpusClient _corpus() => CorpusClient(
        apiBaseUrl: ref.read(learningSettingsProvider).resolvedCloudApiBaseUrl,
        authToken: ref.read(authSessionProvider).accessToken,
      );

  @override
  void initState() {
    super.initState();
    unawaited(MiaDictionary.warm());
    _replyPlaying = _replyAudio.playing.listen((bool playing) {
      if (!mounted) return;
      setState(() {
        if (playing && !_tutorSpeaking) {
          _speech.prepare(_spokenText);
        } else if (!playing) {
          _speech.stop();
        }
        _tutorSpeaking = playing;
        if (!playing) _replyMouth = CoachViseme.closed;
      });
      if (!playing && !_stagePaused && !_holdPressed && !_recording && _reaction == null) {
        _showReaction(CoachMotion.listening, const Duration(milliseconds: 1500));
      }
    });
    _replyPosition = _replyAudio.position.listen((Duration position) {
      if (!mounted || !_tutorSpeaking || _recording || _stagePaused) return;
      final Duration duration = _replyAudio.duration;
      if (duration <= Duration.zero) return;
      if (_replyTimeline == null || duration != _replyDuration) {
        _replyDuration = duration;
        _speech.duration(duration);
        _replyTimeline = CoachAnimationTimeline.estimate(_spokenText, duration);
      }
      _speech.position(position);
      final CoachViseme mouth = _replyTimeline!.mouthAt(position, playing: true);
      if (mouth != _replyMouth) setState(() => _replyMouth = mouth);
    });
    _contextExcerpt = widget.contextExcerpt.trim();
    _contextPassage = widget.contextPassage.trim();
    _timedMediaId = widget.timedMediaId.trim();
    _timeSeconds = widget.timeSeconds;
    _focus = TutorFocusMaterial.resolve(
      materialId: widget.materialId.isNotEmpty
          ? widget.materialId
          : (_timedMediaId.isNotEmpty ? _timedMediaId : ''),
      materialType: widget.materialType.isNotEmpty
          ? widget.materialType
          : (_contextExcerpt.isNotEmpty ? 'episode' : ''),
      label: _contextExcerpt.isNotEmpty ? '字幕 · 当前句' : null,
    );
    _chips = <TutorFocusMaterial>[
      _focus,
      ...TutorFocusMaterial.catalog.where(
        (TutorFocusMaterial m) => m.materialId != _focus.materialId,
      ),
    ].take(3).toList(growable: false);
    _companionMode = CompanionModeX.parse(
      mode: widget.initialMode,
      companion: widget.companionModeRaw,
    );
    // Content excerpt (subtitle/passage) defaults to anytime companion.
    if (_contextExcerpt.isNotEmpty && widget.companionModeRaw.trim().isEmpty) {
      _companionMode = CompanionMode.askAnytime;
    }
    _askMode = _companionMode.isAskAnytime || _contextExcerpt.isNotEmpty;
    if (widget.proactiveTeach) {
      _askMode = true;
      _companionMode = CompanionMode.askAnytime;
      _quickReplies = _banxueQuickReplies;
    }
    // Idle atlas stays still — pulse only while tutor speaks / learner records.
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_boot());
    });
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

  void _stopTeachAndClose() {
    unawaited(_replyAudio.stop());
    if (!mounted) return;
    if (widget.embedded && Navigator.of(context).canPop()) {
      Navigator.of(context).pop(CompanionTeachSessionResult.stopped);
      return;
    }
    if (context.canPop()) {
      context.pop(CompanionTeachSessionResult.stopped);
    }
  }

  @override
  void dispose() {
    _reactionTimer?.cancel();
    unawaited(_replyPlaying?.cancel());
    unawaited(_replyPosition?.cancel());
    _pulse.dispose();
    _input.dispose();
    _scroll.dispose();
    unawaited(_recorder.dispose());
    _speech.stop();
    unawaited(_replyAudio.dispose());
    super.dispose();
  }

  Future<void> _boot() async {
    try {
      final Map<String, dynamic> started = await _loop().startTutorSession(
        materialId: _focus.materialId,
        intent: _focus.materialType,
      );
      _tutorSessionId = '${started['session_id'] ?? ''}'.trim();
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      final String excerptPreview = _contextExcerpt.length > 160
          ? '${_contextExcerpt.substring(0, 160)}…'
          : _contextExcerpt;
      _turns
        ..clear()
        ..add(
          _ChatTurn(
            role: 'assistant',
            text: _contextExcerpt.isNotEmpty
                ? '你好，我是你的伴读～随时问就行。\n'
                    '已挂上当前字幕/段落：\n「$excerptPreview」\n\n'
                    '${_companionMode.greetingHint}\n'
                    '直接打字/按住说话，或点快捷追问；我会边讲边读给你听。'
                : _askMode
                    ? '你好，我是随时问伴读～像懂英语的朋友帮你解惑。\n'
                        '${_companionMode.greetingHint}\n'
                        '默认语音：按住下方麦克风开口，我会读给你听。\n'
                        '焦点：${_focus.focusLine}'
                    : '你好，今天上「每天一节课」——一起把 ${_focus.materialId} 练透～\n'
                        '${_companionMode.greetingHint}\n'
                        '${_focus.subtitle.isEmpty ? '先听精讲示范，再开口练；随时可切到问答。' : _focus.subtitle}',
          ),
        );
      if (!_askMode) {
        _turns.add(
          const _ChatTurn(
            role: 'system',
            text: '课堂节奏：目标 → 讲解 → 练习 → 反馈纠错 → 再试 · 也可随时切到「随时问伴读」',
          ),
        );
      }
    });

    if (widget.autoExplain && _contextExcerpt.isNotEmpty) {
      // Legacy/debug: no user chip — sheet opened already intending explain.
      await _runAutoExplain(visibleUserText: '');
    } else if (widget.skipAutoExplainHint.trim().isNotEmpty) {
      setState(() {
        _turns.add(
          _ChatTurn(
            role: 'assistant',
            text: widget.skipAutoExplainHint.trim(),
          ),
        );
        _quickReplies = widget.proactiveTeach
            ? const <String>['懂了', '继续看']
            : const <String>['这句话怎么说', '给我举个例子'];
      });
      _scrollToEnd();
    } else if (widget.offerTeachPack && _contextExcerpt.isNotEmpty) {
      setState(() {
        _turns.add(
          const _ChatTurn(
            role: 'assistant',
            text: '我在。想短问就直接说；'
                '要系统讲解知识点，点「我不懂」（高级功能）。',
          ),
        );
        _quickReplies = const <String>['我不懂', '这句话怎么说', '给我举个例子'];
      });
      _scrollToEnd();
    } else if (!_askMode) {
      await Future<void>.delayed(const Duration(milliseconds: 350));
      if (!mounted) return;
      // Dynamic opener via ECS tutor (DeepTutor / DeepSeek) — avoids the same
      // hard-coded greeting every entry when the private tutor is online.
      await _requestDailyLessonOpener();
      if (!mounted) return;
      await _openGuided(announce: false);
    }
  }

  /// Explain with teachability gate + same-cue cache (no surprise token burn).
  Future<void> _runAutoExplain({
    String visibleUserText = '请讲解这句',
  }) async {
    final LineTeachability teach = assessLineTeachability(
      _contextExcerpt,
      chinese: '',
    );
    if (!teach.shouldAutoExplain) {
      final String tip =
          teach.localSkipReply.trim().isNotEmpty
              ? teach.localSkipReply.trim()
              : kLineTeachSkipReply;
      if (!mounted) return;
      setState(() {
        if (visibleUserText.trim().isNotEmpty) {
          _turns.add(_ChatTurn(role: 'user', text: visibleUserText.trim()));
        }
        _turns.add(_ChatTurn(role: 'assistant', text: tip));
        _quickReplies = widget.proactiveTeach || widget.offerTeachPack
            ? const <String>['懂了', '继续看']
            : const <String>['再讲细一点'];
      });
      _scrollToEnd();
      return;
    }

    final CompanionExplainCacheEntry? cached = CompanionExplainCache.lookup(
      materialId: _focus.materialId,
      excerpt: _contextExcerpt,
      timeSeconds: _timeSeconds,
    );
    if (cached != null && cached.reply.trim().isNotEmpty) {
      if (!mounted) return;
      setState(() {
        if (visibleUserText.trim().isNotEmpty) {
          _turns.add(_ChatTurn(role: 'user', text: visibleUserText.trim()));
        }
        _turns.add(
          const _ChatTurn(
            role: 'system',
            text: '这句刚讲过 · 直接复用，未再请求云端',
          ),
        );
        _turns.add(_ChatTurn(role: 'assistant', text: cached.reply.trim()));
        _quickReplies = widget.proactiveTeach || widget.offerTeachPack
            ? const <String>['懂了', '再讲细一点', '给我举个例子']
            : const <String>['再讲细一点', '给我举个例子'];
      });
      _scrollToEnd();
      if (_voiceDialogue && cached.hasAudio) {
        await _playTutorReply(
          text: cached.reply,
          audioBase64: cached.audioBase64,
          audioUrl: cached.audioUrl,
        );
      }
      return;
    }

    final String prompt = widget.explainPrompt.trim().isNotEmpty
        ? widget.explainPrompt.trim()
        : (teach.preferLightPrompt
            ? kBanxueLightExplainPrompt
            : (widget.proactiveTeach || widget.offerTeachPack
                ? kBanxueExplainPrompt
                : '请用中文简要讲解这句，并给一个生活例句。'));
    // Visible chip stays short; full prompt goes to ECS only.
    await _sendExplain(
      visibleUserText: visibleUserText,
      prompt: prompt,
    );
  }

  /// Paid teach pack: gate → preset KP sidecar → local skip / cache / ECS.
  Future<void> _requestTeachPack() async {
    if (_busy) return;
    if (_contextExcerpt.trim().isEmpty) {
      _showSnack('当前没有可讲解的句子');
      return;
    }
    _input.clear();
    final bool entitled = await resolveModuleUnlocked(ref, 'digital_human');
    if (!mounted) return;
    if (!entitled) {
      setState(() {
        _turns.add(const _ChatTurn(role: 'user', text: '我不懂'));
      });
      _scrollToEnd();
      await showAdvancedMembershipGate(
        context,
        kind: PremiumGateKind.generic,
      );
      return;
    }
    final String? preset = await _resolvePresetTeachPack();
    if (!mounted) return;
    if (preset != null && preset.trim().isNotEmpty) {
      setState(() {
        _turns.add(const _ChatTurn(role: 'user', text: '我不懂'));
        _turns.add(
          const _ChatTurn(
            role: 'system',
            text: '预置知识点 · 未调用讲解模型',
          ),
        );
        _turns.add(_ChatTurn(role: 'assistant', text: preset.trim()));
        _quickReplies = widget.proactiveTeach || widget.offerTeachPack
            ? const <String>['懂了', '再讲细一点', '给我举个例子']
            : const <String>['再讲细一点', '给我举个例子'];
      });
      _scrollToEnd();
      return;
    }
    await _runAutoExplain(visibleUserText: '我不懂');
  }

  Future<String?> _resolvePresetTeachPack() async {
    final String material = _focus.materialId.trim().isNotEmpty
        ? _focus.materialId.trim()
        : (_timedMediaId.trim().isNotEmpty
            ? _timedMediaId.trim()
            : widget.materialId.trim());
    final String materialType = _focus.materialType.trim();
    if (materialType == 'reading' || materialType == 'tapbook') {
      final String? discussion =
          formatDiscussionTeachPack(widget.discussionQuestions);
      if (discussion != null && discussion.trim().isNotEmpty) return discussion;
    }
    final VideoKpSidecar? sidecar = materialType == 'reading' ||
            materialType == 'tapbook'
        ? null
        : await videoKpSidecarLoader.loadForEpisodeId(material);
    final double? t = _timeSeconds;
    final int? startMs = t == null ? null : (t * 1000).round();
    final int? endMs = startMs == null ? null : startMs + 4000;
    final String? preset = sidecar?.formatTeachPack(
      excerpt: _contextExcerpt,
      lineStartMs: startMs,
      lineEndMs: endMs,
    );
    if (preset != null && preset.trim().isNotEmpty) return preset;

    // 侧车未命中：统一检索出口取 seed 语料包，仍未命中再交 LLM 兜底。
    try {
      final Map<String, dynamic> pack = await _corpus().retrieve(
        materialType: _focus.materialType.trim().isEmpty
            ? 'episode'
            : _focus.materialType.trim(),
        materialId: material,
        excerpt: _contextExcerpt,
        atoms: extractAtoms(_contextExcerpt),
        sourceRefPointer: material,
      );
      return formatCorpusTeachPack(pack);
    } catch (_) {
      return null;
    }
  }

  Future<void> _sendExplain({
    required String visibleUserText,
    required String prompt,
  }) async {
    if (_busy) return;
    final String visible = visibleUserText.trim();
    setState(() {
      _busy = true;
      _askMode = true;
      _companionMode = CompanionMode.askAnytime;
      if (visible.isNotEmpty) {
        _turns.add(_ChatTurn(role: 'user', text: visible));
      }
    });
    _scrollToEnd();
    final List<Map<String, String>> history = _turns
        .where((_ChatTurn t) => t.role == 'user' || t.role == 'assistant')
        .map(
          (_ChatTurn t) => <String, String>{
            'role': t.role,
            'content': t.text,
          },
        )
        .toList(growable: false);
    final int historyCut = visible.isNotEmpty && history.isNotEmpty
        ? history.length - 1
        : history.length;
    try {
      final Map<String, dynamic> res = await _loop().askTutor(
        message: prompt,
        sessionId: _tutorSessionId ?? '',
        materialId: _focus.materialId,
        materialType: _focus.materialType,
        history: historyCut > 0
            ? history.sublist(0, historyCut)
            : const <Map<String, String>>[],
        contextExcerpt: _contextExcerpt,
        contextPassage: _contextPassage.isNotEmpty
            ? _contextPassage
            : _contextExcerpt,
        timedMediaId: _timedMediaId,
        timeSeconds: _timeSeconds,
        withTts: _voiceDialogue,
        tutorVoiceStyle: _tutorVoiceStyle,
        companionMode: _companionMode.apiValue,
      );
      final String reply = '${res['reply'] ?? ''}'.trim();
      final String sid = '${res['session_id'] ?? ''}'.trim();
      if (sid.isNotEmpty) _tutorSessionId = sid;
      if (!mounted) return;
      final String source = '${res['source'] ?? ''}'.trim();
      final String audioB64 = '${res['audio_base64'] ?? ''}'.trim();
      final String audioUrl = '${res['audio_url'] ?? ''}'.trim();
      final String finalReply =
          reply.isEmpty ? '评测服务暂未开通，请稍后重试。' : reply;
      if (CompanionExplainCache.isAutoExplainPrompt(prompt) &&
          reply.isNotEmpty &&
          source != 'fallback') {
        CompanionExplainCache.putLookup(
          materialId: _focus.materialId,
          excerpt: _contextExcerpt,
          timeSeconds: _timeSeconds,
          reply: reply,
          audioUrl: audioUrl,
          audioBase64: audioB64,
        );
      }
      setState(() {
        _turns.add(_ChatTurn(role: 'assistant', text: finalReply));
        _quickReplies = widget.proactiveTeach || widget.offerTeachPack
            ? const <String>['懂了', '再讲细一点', '给我举个例子']
            : const <String>['再讲细一点', '给我举个例子'];
        _busy = false;
      });
      if (_voiceDialogue && (audioB64.isNotEmpty || audioUrl.isNotEmpty)) {
        await _playTutorReply(
          text: finalReply,
          audioBase64: audioB64,
          audioUrl: audioUrl,
        );
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _turns.add(
          const _ChatTurn(
            role: 'assistant',
            text: '评测服务暂未开通或网络异常，请稍后重试。',
          ),
        );
        _busy = false;
      });
    }
    _scrollToEnd();
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  /// Ask the cloud companion for a fresh daily-lesson opener (not a template).
  Future<void> _requestDailyLessonOpener() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final String prompt =
          '请用中文开场今天的「每天一节课」（素材 ${_focus.materialId} / ${_focus.materialType}）。'
          '要求：1) 一句个性化寒暄；2) 今天的小目标；3) 一句可跟读英文示范；'
          '4) 末尾邀请我开口跟读。不要重复千篇一律的固定套话。';
      final Map<String, dynamic> res = await _loop().askTutor(
        message: prompt,
        sessionId: _tutorSessionId ?? '',
        materialId: _focus.materialId,
        materialType: _focus.materialType,
        history: const <Map<String, String>>[],
        contextExcerpt: _contextExcerpt,
        contextPassage: _contextPassage.isNotEmpty
            ? _contextPassage
            : _contextExcerpt,
        withTts: _voiceDialogue,
        tutorVoiceStyle: _tutorVoiceStyle,
        companionMode: CompanionMode.dailyLesson.apiValue,
      );
      if (!mounted) return;
      final String reply = '${res['reply'] ?? ''}'.trim();
      final String sid = '${res['session_id'] ?? ''}'.trim();
      if (sid.isNotEmpty) _tutorSessionId = sid;
      final String source = '${res['source'] ?? ''}'.trim();
      if (reply.isEmpty) return;
      setState(() {
        if (source == 'deeptutor') {
          _turns.add(
            const _ChatTurn(
              role: 'system',
              text: '私教引擎已开场 · 可继续语音课或追问',
            ),
          );
        } else if (source == 'fallback' || source.isEmpty) {
          _turns.add(
            const _ChatTurn(
              role: 'system',
              text: '云端伴学暂未接通，以下为本地开场；登录且服务开通后会换成 AI 生成课',
            ),
          );
        }
        _turns.add(_ChatTurn(role: 'assistant', text: reply));
      });
      if (_voiceDialogue) {
        unawaited(
          _playTutorReply(
            text: reply,
            audioBase64: '${res['audio_base64'] ?? ''}',
            audioUrl: '${res['audio_url'] ?? ''}',
          ),
        );
      }
      _scrollToEnd();
    } catch (_) {
      // Keep the static greeting already shown.
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent + 80,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _send([String? preset]) async {
    final String text = (preset ?? _input.text).trim();
    if (text.isEmpty || _busy) return;
    if (text == '我不懂' || text.contains('我不懂')) {
      await _requestTeachPack();
      return;
    }
    final CompanionVoiceIntent intent = parseCompanionVoiceIntent(text);
    if (widget.proactiveTeach && intent.endsTeachSession) {
      setState(() {
        _turns.add(_ChatTurn(role: 'user', text: text));
        _turns.add(
          const _ChatTurn(
            role: 'assistant',
            text: '好的，先停在这里。继续看素材吧～',
          ),
        );
      });
      _input.clear();
      _scrollToEnd();
      await Future<void>.delayed(const Duration(milliseconds: 280));
      if (mounted) _stopTeachAndClose();
      return;
    }
    final String message =
        (widget.proactiveTeach ? intent.teachPromptOverride : null) ?? text;
    setState(() {
      _busy = true;
      _askMode = true;
      _companionMode = CompanionMode.askAnytime;
      _reaction = null;
      _turns.add(_ChatTurn(role: 'user', text: text));
    });
    _input.clear();
    _scrollToEnd();

    final List<Map<String, String>> history = _turns
        .where((_ChatTurn t) => t.role == 'user' || t.role == 'assistant')
        .map(
          (_ChatTurn t) => <String, String>{
            'role': t.role,
            'content': t.text,
          },
        )
        .toList(growable: false);

    try {
      final Map<String, dynamic> res = await _loop().askTutor(
        message: message,
        sessionId: _tutorSessionId ?? '',
        materialId: _focus.materialId,
        materialType: _focus.materialType,
        history: history.length > 1
            ? history.sublist(0, history.length - 1)
            : const <Map<String, String>>[],
        contextExcerpt: _contextExcerpt,
        contextPassage: _contextPassage.isNotEmpty
            ? _contextPassage
            : _contextExcerpt,
        timedMediaId: _timedMediaId,
        timeSeconds: _timeSeconds,
        withTts: _voiceDialogue,
        tutorVoiceStyle: _tutorVoiceStyle,
        companionMode: _companionMode.apiValue,
      );
      final String reply = '${res['reply'] ?? ''}'.trim();
      final String sid = '${res['session_id'] ?? ''}'.trim();
      if (sid.isNotEmpty) _tutorSessionId = sid;
      if (!mounted) return;
      final String source = '${res['source'] ?? ''}'.trim();
      final List<String> followups = (res['followups'] as List<dynamic>?)
              ?.map((dynamic e) => '$e'.trim())
              .where((String s) => s.isNotEmpty)
              .take(2)
              .toList(growable: false) ??
          const <String>['再讲细一点', '给我举个例子'];
      final String audioB64 = '${res['audio_base64'] ?? ''}'.trim();
      final String audioUrl = '${res['audio_url'] ?? ''}'.trim();
      final String finalReply =
          reply.isEmpty ? '评测服务暂未开通，请稍后重试。' : reply;
      if (CompanionExplainCache.isAutoExplainPrompt(message) &&
          reply.isNotEmpty &&
          source != 'fallback') {
        CompanionExplainCache.putLookup(
          materialId: _focus.materialId,
          excerpt: _contextExcerpt,
          timeSeconds: _timeSeconds,
          reply: reply,
          audioUrl: audioUrl,
          audioBase64: audioB64,
        );
      }
      setState(() {
        if (source == 'deeptutor') {
          _turns.add(
            const _ChatTurn(
              role: 'system',
              text: '私教引擎已作答 · 有问题继续追问就好',
            ),
          );
        }
        _turns.add(
          _ChatTurn(
            role: 'assistant',
            text: finalReply,
          ),
        );
        _quickReplies = widget.proactiveTeach
            ? <String>[
                '懂了',
                ...followups.where((String s) => !isCompanionStopPhrase(s)),
              ].take(3).toList(growable: false)
            : followups;
        _busy = false;
      });
      if (_voiceDialogue && (audioB64.isNotEmpty || audioUrl.isNotEmpty)) {
        await _playTutorReply(
          text: finalReply,
          audioBase64: audioB64,
          audioUrl: audioUrl,
        );
      }
      if (intent == CompanionVoiceIntent.understood) {
        _showReaction(CoachMotion.encouraging, const Duration(milliseconds: 1200));
      }

    } catch (_) {
      if (!mounted) return;
      setState(() {
        _turns.add(
          const _ChatTurn(
            role: 'assistant',
            text: '评测服务暂未开通或网络异常，请稍后重试。也可先继续精讲跟读。',
          ),
        );
        _busy = false;
      });
    }
    _scrollToEnd();
  }

  void _showReaction(CoachMotion motion, Duration duration) {
    if (!mounted) return;
    _reactionTimer?.cancel();
    setState(() => _reaction = motion);
    _reactionTimer = Timer(duration, () {
      if (mounted) setState(() => _reaction = null);
    });
  }

  Future<void> _playTutorReply({
    required String text,
    String audioBase64 = '',
    String audioUrl = '',
  }) async {
    final String base =
        ref.read(learningSettingsProvider).resolvedCloudApiBaseUrl;
    if (!mounted || _stagePaused || _holdPressed || _recording) return;
    _spokenText = text;
    // A track replacement can retain playing=true throughout the transition.
    _speech.prepare(text);
    _replyTimeline = null;
    try {
      await _replyAudio.playReply(
        audioBase64: audioBase64,
        audioUrl: audioUrl,
        apiBase: base,
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('语音播放失败，可展开字幕阅读')),
        );
      }
    }
  }

  Future<void> _onVoiceHoldStart() async {
    _holdPressed = true;
    if (_busy || _recording) return;
    await _replyAudio.stop();
    if (!await _recorder.hasPermission()) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('需要麦克风权限才能语音对话')),
      );
      _holdPressed = false;
      return;
    }
    final Directory dir = await getTemporaryDirectory();
    final String path =
        '${dir.path}/tutor-voice-${DateTime.now().millisecondsSinceEpoch}.m4a';
    await _recorder.start(
      const RecordConfig(encoder: AudioEncoder.aacLc),
      path: path,
    );
    if (!mounted) return;
    setState(() {
      _recording = true;
      _recordingPath = path;
      _askMode = true;
    });
    if (!_holdPressed) {
      await _onVoiceHoldEnd();
    }
  }

  Future<void> _onVoiceHoldEnd() async {
    _holdPressed = false;
    if (!_recording) return;
    final String? recorded = await _recorder.stop();
    final String filePath = (recorded ?? _recordingPath ?? '').trim();
    setState(() {
      _recording = false;
      _recordingPath = null;
    });
    if (filePath.isEmpty || !File(filePath).existsSync()) return;
    final List<int> bytes = await File(filePath).readAsBytes();
    if (bytes.length < 256) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('录音太短，按住多说一会儿')),
      );
      return;
    }
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final Map<String, dynamic> asr = await _loop().transcribeTutorVoice(
        bytes: bytes,
        filename: 'tutor.m4a',
      );
      final String text = '${asr['text'] ?? ''}'.trim();
      if (text.isEmpty) {
        if (!mounted) return;
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('没听清，请靠近麦克风再说一次')),
        );
        return;
      }
      setState(() => _busy = false);
      await _send(text);
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('语音识别暂不可用，可改用打字')),
      );
    }
  }

  Future<void> _openGuided({bool announce = true}) async {
    // Generate basic lesson → open paid Papermorph WebBook (quota on /play).
    String scriptId = '';
    Map<String, dynamic>? papermorph;
    try {
      final CoachExplainStyle style = ref.read(coachExplainStyleProvider);
      final Map<String, dynamic> lesson = await _loop().createBasicLesson(
        materialType: _focus.materialType.isNotEmpty
            ? _focus.materialType
            : 'chunk',
        materialId: _focus.materialId.isNotEmpty
            ? _focus.materialId
            : 'daily_lesson',
        words: _focus.materialType == 'word' && _focus.materialId.isNotEmpty
            ? <String>[_focus.materialId]
            : const <String>[],
        extraContext: _contextPassage.isNotEmpty
            ? _contextPassage
            : (_contextExcerpt.isNotEmpty
                ? _contextExcerpt
                : _focus.focusLine),
        forceRegenerate: false,
        withTts: true,
        startSession: false,
        explainStyle: style.storageValue,
      );
      scriptId = '${lesson['script_id'] ?? lesson['lesson_id'] ?? ''}'.trim();
      final Object? pm = lesson['papermorph'];
      if (pm is Map) {
        papermorph = Map<String, dynamic>.from(pm);
      }
      if (!mounted) return;
      final bool cached = lesson['cached'] == true;
      final String source = '${lesson['source'] ?? ''}'.trim();
      setState(() {
        _turns.add(
          _ChatTurn(
            role: 'system',
            text: cached
                ? '已加载今日伴学课件（缓存）· 打开 Papermorph'
                : (source == 'fallback'
                    ? '课件降级生成 · 仍可播放'
                    : '已生成今日伴学课件 · 打开 Papermorph'),
          ),
        );
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _turns.add(
          const _ChatTurn(
            role: 'assistant',
            text: '课件暂时生成不了。请确认已登录，稍后在伴学首页再点「每天一节课」。',
          ),
        );
      });
      _scrollToEnd();
      return;
    }

    if (!mounted || scriptId.isEmpty) return;
    await context.push(
      '/ai-tutor/papermorph',
      extra: TutorPapermorphArgs(
        lessonId: scriptId,
        lesson: papermorph,
      ),
    );
    if (!mounted) return;
    setState(() {
      _askMode = false;
      _nodeIndex = (_nodeIndex % _nodeTotal) + 1;
      if (announce) {
        _turns.add(
          const _ChatTurn(
            role: 'system',
            text: '课件播放结束 · 可以继续开口聊，或让我再带你练一句',
          ),
        );
      }
    });
    _scrollToEnd();
  }

  Future<void> _tutorOralSentence() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final Map<String, dynamic> res = await _loop().fetchTutorOralPractice(
        sessionId: _tutorSessionId ?? '',
        materialId: _focus.materialId,
        words: _focus.materialType == 'word'
            ? <String>[_focus.materialId]
            : const <String>[],
        context: _contextPassage.isNotEmpty
            ? _contextPassage
            : _contextExcerpt,
        theme: _focus.materialType,
      );
      final Map<String, dynamic> practice = Map<String, dynamic>.from(
        (res['practice'] as Map?) ?? const <String, dynamic>{},
      );
      final String sentence = '${practice['sentence'] ?? ''}'.trim();
      final String hint = '${practice['hint_zh'] ?? ''}'.trim();
      if (!mounted) return;
      if (sentence.isEmpty) {
        setState(() {
          _turns.add(
            const _ChatTurn(
              role: 'assistant',
              text: '口语句生成暂不可用，请稍后重试。',
            ),
          );
          _busy = false;
        });
        return;
      }
      setState(() {
        _turns.add(
          _ChatTurn(
            role: 'assistant',
            text: hint.isEmpty
                ? '跟读这句：$sentence'
                : '跟读这句：$sentence\n（$hint）',
          ),
        );
        _busy = false;
      });
      await showPronunciationAssessmentDialog(
        context,
        target: PronunciationAssessmentTarget.wordOnly(sentence),
        readingPractice: true,
        onResult: (PronunciationAssessmentResult result) {
          final double? score = result.suggestedScore;
          if (score == null) return;
          _showReaction(
            coachFollowReadReactionMotion(passed: score >= 75),
            const Duration(milliseconds: 1200),
          );
          unawaited(
            _loop().postEvent(
              module: 'tutor',
              eventType: 'dh_read_score',
              payload: <String, Object?>{
                'score': score.round(),
                'material_id': _focus.materialId,
              },
            ),
          );
        },
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _turns.add(
          const _ChatTurn(
            role: 'assistant',
            text: '伴学口语句需要云端伴学与口语评测，当前暂不可用。',
          ),
        );
        _busy = false;
      });
    }
    _scrollToEnd();
  }

  Future<void> _openListenOverview() async {
    final String passage = _contextPassage.isNotEmpty
        ? _contextPassage
        : _contextExcerpt;
    if (passage.trim().length < 12) return;
    await showTutorAudioOverviewSheet(
      context: context,
      ref: ref,
      passage: passage,
      materialId: _focus.materialId,
      title: _focus.label,
      sessionId: _tutorSessionId ?? '',
    );
  }

  Future<void> _generateQuiz() async {
    if (_busy) return;
    setState(() => _busy = true);
    final String passage = _contextPassage.isNotEmpty
        ? _contextPassage
        : _contextExcerpt.isNotEmpty
            ? _contextExcerpt
            : 'Material: ${_focus.materialId} (${_focus.materialType}). '
                '${_focus.subtitle}\n${_focus.focusLine}';
    try {
      final Map<String, dynamic> res = await _loop().generateTutorQuiz(
        sessionId: _tutorSessionId ?? '',
        materialId: _focus.materialId,
        materialType: _focus.materialType,
        passage: passage,
        count: 3,
      );
      final List<dynamic> items =
          (res['items'] as List<dynamic>?) ?? const <dynamic>[];
      if (!mounted) return;
      final List<Map<String, dynamic>> parsed = items
          .whereType<Map<dynamic, dynamic>>()
          .map((Map<dynamic, dynamic> m) => Map<String, dynamic>.from(m))
          .where((Map<String, dynamic> m) => '${m['stem'] ?? ''}'.trim().isNotEmpty)
          .toList(growable: false);
      setState(() => _busy = false);
      if (parsed.isEmpty) {
        setState(() {
          _turns.add(
            const _ChatTurn(
              role: 'assistant',
              text: '出题服务暂不可用，请稍后再试。',
            ),
          );
        });
      } else {
        setState(() {
          _turns.add(
            _ChatTurn(
              role: 'assistant',
              text: '出了 ${parsed.length} 道题，直接在弹层里作答即可。',
            ),
          );
        });
        await showTutorQuizSheet(
          context: context,
          ref: ref,
          items: parsed,
          materialId: _focus.materialId,
        );
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _turns.add(
          const _ChatTurn(
            role: 'assistant',
            text: '出题需要连接爱快英语伴学服务，当前暂不可用。',
          ),
        );
        _busy = false;
      });
    }
    _scrollToEnd();
  }

  Future<void> _startVoiceChallenge() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _loop().saveQuizItem(
        sourceMaterialId: _focus.materialId,
        stem: '开口互动：向伴学解释「${_focus.materialId}」并用它说一句生活里的英文。',
        answer: _focus.materialId,
        itemType: 'open',
      );
      if (!mounted) return;
      setState(() {
        _turns.add(
          _ChatTurn(
            role: 'assistant',
            text: '来，像上课一样开口：用自己的话跟我解释「${_focus.materialId}」，'
                '再造一句你会真用到的英文。别当试卷，说给我听就行。',
          ),
        );
        _busy = false;
      });
      await _openGuided(announce: false);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _turns.add(
          const _ChatTurn(
            role: 'assistant',
            text: '这轮互动暂时开不了，请先登录后再试。我们仍可以继续语音聊。',
          ),
        );
      });
    }
    _scrollToEnd();
  }

  Future<void> _markContextHardWord([String? rawWord]) async {
    String word = (rawWord ?? '').trim();
    if (word.isEmpty) {
      final RegExp token = RegExp(r"[A-Za-z][A-Za-z'\-]*");
      word = token.firstMatch(_contextExcerpt)?.group(0) ?? _focus.materialId;
    }
    if (word.isEmpty) return;
    final bool ok = await markTutorHardWordFromRef(
      ref,
      word: word,
      materialId: _focus.materialId,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok ? '已记录难词「$word」' : '请先登录后再记难词',
        ),
      ),
    );
  }

  void _selectChip(TutorFocusMaterial item) {
    if (item.materialId == _focus.materialId) return;
    setState(() {
      _focus = item;
      _turns.add(
        _ChatTurn(role: 'system', text: '已切换共用焦点：${item.label}'),
      );
    });
    _scrollToEnd();
  }

  @override
  Widget build(BuildContext context) =>
      CoachSurface(child: _buildCoachScreen(context));

  Widget _buildCoachScreen(BuildContext context) {
    final DigitalHumanPersona persona =
        ref.watch(learningSettingsProvider).selectedDigitalHuman;
    final String personaName =
        tutorPersonaDisplayName(persona.id, persona.displayName);

    final Widget sessionBody = ColoredBox(
      color: AppDesignTokens.softWhite,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 16, 0),
              child: Row(
                children: <Widget>[
                  IconButton(
                    tooltip: widget.embedded ? '返回素材' : '返回',
                    onPressed: () {
                      if (context.canPop()) {
                        context.pop();
                      } else {
                        context.go('/ai-tutor');
                      }
                    },
                    icon: Icon(
                      Icons.arrow_back_ios_new_rounded,
                      size: 18,
                      color: AppDesignTokens.textPrimary,
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          widget.embedded
                              ? '伴读 · 返回素材可继续'
                              : _companionMode.railTitle,
                          style: TextStyle(
                            color: AppDesignTokens.textPrimary,
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          '${_companionMode.shortLabel} · ${_focus.focusLine}',
                          style: TextStyle(
                            color: AppDesignTokens.textSecondary,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (widget.proactiveTeach)
                    TextButton(
                      onPressed: _stopTeachAndClose,
                      child: Text(
                        '停止讲解',
                        style: TextStyle(
                          color: AppDesignTokens.dangerText,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  if (widget.embedded)
                    TextButton(
                      onPressed: () {
                        if (context.canPop()) {
                          context.pop(CompanionTeachSessionResult.dismissed);
                        }
                      },
                      child: Text(
                        '返回素材',
                        style: TextStyle(
                          color: AppDesignTokens.navAccent,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Builder(
                builder: (BuildContext context) {
                  final bool wantPulse = _tutorSpeaking || _recording ||
                      _reaction == CoachMotion.listening;
                  if (wantPulse != _pulseWanted) {
                    _pulseWanted = wantPulse;
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) _syncPulse(active: _pulseWanted);
                    });
                  }
                  return _DhStage(
                    pulse: _pulse,
                    persona: persona,
                    personaName: personaName,
                    cartoonEnabled: ref
                        .watch(learningSettingsProvider)
                        .cartoonDigitalHuman,
                    focus: _focus,
                    nodeIndex: _nodeIndex,
                    nodeTotal: _nodeTotal,
                    paused: _stagePaused,
                    motion: companionCoachMotion(
                      recording: _recording,
                      tutorSpeaking: _tutorSpeaking,
                      thinking: _busy && !_tutorSpeaking && !_recording,
                    ),
                    reaction: _reaction,
                    mouth: _replyMouth,
                    speech: _speech,
                    expressionLabel: widget.proactiveTeach || widget.embedded,
                    onTogglePause: () {
                      setState(() => _stagePaused = !_stagePaused);
                      if (_stagePaused) unawaited(_replyAudio.stop());
                    },
                    onShadow: () => unawaited(_openGuided()),
                    onBoardFallback: () {
                      setState(() {
                        _turns.add(
                          const _ChatTurn(
                            role: 'system',
                            text: '已切文字板书降级 · 可继续在下方文字答疑',
                          ),
                        );
                        _askMode = true;
                      });
                      _scrollToEnd();
                    },
                  );
                },
              ),
            ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
                child: Row(
                  children: <Widget>[
                    _ModeTab(
                      label: _askMode ? '每天一节课' : '每天一节课 ✓',
                      selected: !_askMode,
                      onTap: () {
                        setState(() {
                          _askMode = false;
                          _companionMode = CompanionMode.dailyLesson;
                        });
                        unawaited(_openGuided());
                      },
                    ),
                    const SizedBox(width: 16),
                    _ModeTab(
                      label: _askMode ? '随时问进行中' : '随时问伴读',
                      selected: _askMode,
                      onTap: () => setState(() {
                        _askMode = true;
                        _companionMode = CompanionMode.askAnytime;
                      }),
                    ),
                    const Spacer(),
                    if (_contextPassage.isNotEmpty || _contextExcerpt.isNotEmpty)
                      _OutlineChip(
                        label: '听概要',
                        selected: false,
                        onTap: () => unawaited(_openListenOverview()),
                      ),
                    if (_contextPassage.isNotEmpty || _contextExcerpt.isNotEmpty)
                      const SizedBox(width: 8),
                    _OutlineChip(
                      label: '出题巩固',
                      selected: false,
                      onTap: () {
                        if (_busy) return;
                        unawaited(_generateQuiz());
                      },
                    ),
                    if (_contextExcerpt.isNotEmpty) ...<Widget>[
                      const SizedBox(width: 8),
                      _OutlineChip(
                        label: '讲解这句',
                        selected: false,
                        onTap: () => unawaited(
                          _send('请结合这句台词，用简明中英讲解重点词汇和语法。'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      _OutlineChip(
                        label: '记难词',
                        selected: false,
                        onTap: () => unawaited(_markContextHardWord()),
                      ),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    for (final TutorFocusMaterial chip in _chips)
                      _OutlineChip(
                        label: chip.focusLine,
                        selected: chip.materialId == _focus.materialId,
                        onTap: () => _selectChip(chip),
                      ),
                    if (_focus.materialType == 'word' &&
                        wordClipBadgeVisible(_focus.materialId))
                      _OutlineChip(
                        label: '看影视例句',
                        selected: false,
                        onTap: () => unawaited(
                          launchWordClipForCard(
                            context,
                            ref,
                            word: _focus.materialId,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (_voiceDialogue && !_captionsExpanded)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppDesignTokens.appWhite,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppDesignTokens.borderGray),
                    ),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          _tutorSpeaking
                              ? Icons.graphic_eq_rounded
                              : Icons.subtitles_outlined,
                          color: AppDesignTokens.navAccent,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _tutorSpeaking
                                ? '老师在说…'
                                : (_turns.reversed
                                        .firstWhere(
                                          (_ChatTurn t) => t.role == 'assistant',
                                          orElse: () => const _ChatTurn(
                                            role: 'assistant',
                                            text: '像口语课堂：中英都能说，按住问我',
                                          ),
                                        )
                                        .text)
                                    .replaceAll('\n', ' ')
                                    .trim(),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppDesignTokens.textSecondary,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () => setState(
                            () => _captionsExpanded = true,
                          ),
                          child: const Text('展开字幕'),
                        ),
                      ],
                    ),
                  ),
                ),
              if (!_voiceDialogue || _captionsExpanded)
                Expanded(
                  child: ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                    itemCount: _turns.length,
                    itemBuilder: (BuildContext context, int index) {
                      return _Bubble(
                        turn: _turns[index],
                        personaAsset: persona.assetPath,
                      );
                    },
                  ),
                )
              else
                const Spacer(),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                child: Row(
                  children: <Widget>[
                    _OutlineChip(
                      label: _voiceDialogue ? '语音对话 ✓' : '语音对话',
                      selected: _voiceDialogue,
                      onTap: () => setState(() {
                        _voiceDialogue = true;
                        _askMode = true;
                      }),
                    ),
                    const SizedBox(width: 8),
                    _OutlineChip(
                      label: !_voiceDialogue ? '打字答疑 ✓' : '打字答疑',
                      selected: !_voiceDialogue,
                      onTap: () => setState(() {
                        _voiceDialogue = false;
                        _captionsExpanded = true;
                        _askMode = true;
                      }),
                    ),
                    const Spacer(),
                    if (_voiceDialogue && _captionsExpanded)
                      TextButton(
                        onPressed: () => setState(
                          () => _captionsExpanded = false,
                        ),
                        child: const Text('收起字幕'),
                      ),
                  ],
                ),
              ),
              if (_voiceDialogue)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                  child: Row(
                    children: <Widget>[
                      _OutlineChip(
                        label: _tutorVoiceStyle == 'cn_teacher'
                            ? '中教腔 ✓'
                            : '中教腔',
                        selected: _tutorVoiceStyle == 'cn_teacher',
                        onTap: () => setState(
                          () => _tutorVoiceStyle = 'cn_teacher',
                        ),
                      ),
                      const SizedBox(width: 8),
                      _OutlineChip(
                        label: _tutorVoiceStyle == 'native_teacher'
                            ? '外教腔 ✓'
                            : '外教腔',
                        selected: _tutorVoiceStyle == 'native_teacher',
                        onTap: () => setState(
                          () => _tutorVoiceStyle = 'native_teacher',
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '像口语课堂：中英都能说',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppDesignTokens.textSecondary,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              if (_voiceDialogue && _askMode)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                  child: Material(
                    color: AppDesignTokens.navAccent,
                    borderRadius: BorderRadius.circular(18),
                    child: Listener(
                      behavior: HitTestBehavior.opaque,
                      onPointerDown: _busy
                          ? null
                          : (_) => unawaited(_onVoiceHoldStart()),
                      onPointerUp: (_) => unawaited(_onVoiceHoldEnd()),
                      onPointerCancel: (_) => unawaited(_onVoiceHoldEnd()),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 16,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: <Widget>[
                            Icon(
                              _recording
                                  ? Icons.graphic_eq_rounded
                                  : Icons.mic_rounded,
                              color: AppDesignTokens.onAccent,
                            ),
                            const SizedBox(width: 10),
                            Text(
                              _recording
                                  ? '松开发送给老师'
                                  : (_busy
                                      ? '老师思考中…'
                                      : '按住说话 · 中英课堂答疑'),
                              style: TextStyle(
                                color: AppDesignTokens.onAccent,
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              if (_quickReplies.isNotEmpty && _askMode)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: <Widget>[
                        for (final String chip in _quickReplies)
                          _OutlineChip(
                            label: chip,
                            selected: false,
                            onTap: () {
                              if (_busy) return;
                              unawaited(_send(chip));
                            },
                          ),
                      ],
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _busy ? null : () => unawaited(_openGuided()),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppDesignTokens.navAccent,
                      foregroundColor: AppDesignTokens.onAccent,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text(
                      '继续语音课',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 2, 8, 0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => unawaited(
                                _send(
                                  '请用口语风格简要讲解 ${_focus.materialId} 的核心用法，并给我一句可以马上开口说的例句。',
                                ),
                              ),
                      style: TextButton.styleFrom(
                        foregroundColor: AppDesignTokens.textSecondary,
                        visualDensity: VisualDensity.compact,
                      ),
                      child: const Text(
                        '文字追问',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    Text(
                      '·',
                      style: TextStyle(
                        color: AppDesignTokens.textSecondary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => unawaited(_startVoiceChallenge()),
                      style: TextButton.styleFrom(
                        foregroundColor: AppDesignTokens.textSecondary,
                        visualDensity: VisualDensity.compact,
                      ),
                      child: const Text(
                        '开口互动',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ),
              if (!_voiceDialogue)
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 12, 10),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border(
                          top: BorderSide(color: AppDesignTokens.borderGray),
                        ),
                      ),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: TextField(
                              controller: _input,
                              minLines: 1,
                              maxLines: 4,
                              enabled: !_busy,
                              style: TextStyle(
                                color: AppDesignTokens.textPrimary,
                              ),
                              decoration: InputDecoration(
                                hintText: '打字追问老师…',
                                hintStyle: TextStyle(
                                  color: AppDesignTokens.textSecondary,
                                ),
                                filled: false,
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                  vertical: 10,
                                ),
                              ),
                              onSubmitted: (_) => unawaited(_send()),
                            ),
                          ),
                          TextButton(
                            onPressed:
                                _busy ? null : () => unawaited(_send()),
                            style: TextButton.styleFrom(
                              foregroundColor: AppDesignTokens.textSecondary,
                              visualDensity: VisualDensity.compact,
                            ),
                            child: const Text(
                              '发送',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                    child: Text(
                      '语音为主 · 也可点「打字答疑」或在下方点快捷追问',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: AppDesignTokens.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
          ],
        ),
      ),
    );

    if (widget.embedded) {
      return Scaffold(
        backgroundColor: AppDesignTokens.softWhite,
        body: sessionBody,
      );
    }

    return PadScaffold(
      currentDestination: AppNavDestination.aiTutor,
      showContinueLearning: false,
      backgroundColor: AppDesignTokens.softWhite,
      body: sessionBody,
    );
  }
}

class _DhStage extends StatelessWidget {
  const _DhStage({
    required this.pulse,
    required this.persona,
    required this.personaName,
    required this.cartoonEnabled,
    required this.focus,
    required this.nodeIndex,
    required this.nodeTotal,
    required this.paused,
    required this.motion,
    this.reaction,
    required this.mouth,
    required this.speech,
    required this.onTogglePause,
    required this.onShadow,
    required this.onBoardFallback,
    this.expressionLabel = false,
  });

  final Animation<double> pulse;
  final DigitalHumanPersona persona;
  final String personaName;
  final bool cartoonEnabled;
  final TutorFocusMaterial focus;
  final int nodeIndex;
  final int nodeTotal;
  final bool paused;
  final CoachMotion motion;
  final CoachMotion? reaction;
  final CoachViseme mouth;
  final MiaSpeech speech;
  final bool expressionLabel;
  final VoidCallback onTogglePause;
  final VoidCallback onShadow;
  final VoidCallback onBoardFallback;

  @override
  Widget build(BuildContext context) {
    final bool useCartoon =
        cartoonEnabled && persona.hasMotionAtlas && !paused;
    final CoachMotion liveMotion = paused
        ? CoachMotion.idle
        : motion == CoachMotion.idle ? (reaction ?? motion) : motion;
    final String stageLabel = paused
        ? '已暂停 · $personaName'
        : (expressionLabel || useCartoon
            ? '$personaName · 伴读表情'
            : personaName);
    return AspectRatio(
      aspectRatio: 16 / 10,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            const ColoredBox(color: Color(0xff17394c)),
            Positioned.fill(
              top: 32, bottom: 44,
              child: CoachAvatarStage(
              pulse: pulse,
              speaking: liveMotion == CoachMotion.speaking,
              listening: liveMotion == CoachMotion.listening,
              thinking: liveMotion == CoachMotion.thinking,
              encouraging: liveMotion == CoachMotion.encouraging,
              celebrating: liveMotion == CoachMotion.celebrating,
              label: '',
              imageAsset: persona.assetPath,
              spriteAsset:
                  useCartoon ? persona.motionAtlasPath : null,
              displayName: personaName,
              speech: speech,
              mouth: paused ? CoachViseme.closed : mouth,
              paused: paused,
              ),
            ),
            Positioned(
              left: 16,
              right: 16,
              top: 8,
              child: Center(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    expressionLabel ? stageLabel : '$stageLabel · $nodeIndex/$nodeTotal',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                color: Colors.black.withValues(alpha: 0.62),
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Row(
                  children: <Widget>[
                    Icon(
                      Icons.volume_up_rounded,
                      size: 18,
                      color: Colors.white.withValues(alpha: 0.9),
                    ),
                    const Spacer(),
                    TextButton.icon(
                      onPressed: onTogglePause,
                      icon: Icon(
                        paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                        size: 16,
                        color: Colors.white,
                      ),
                      label: Text(
                        paused ? '继续' : '暂停',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: onShadow,
                      icon: const Icon(
                        Icons.record_voice_over_rounded,
                        size: 16,
                        color: Colors.white,
                      ),
                      label: const Text(
                        '跟读',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: onBoardFallback,
                      icon: const Icon(
                        Icons.view_agenda_outlined,
                        size: 16,
                        color: Colors.white,
                      ),
                      label: const Text(
                        '板书降级',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModeTab extends StatelessWidget {
  const _ModeTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(4),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: selected
                      ? AppDesignTokens.navAccent
                      : Colors.transparent,
                  width: 2,
                ),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Text(
                label,
                style: TextStyle(
                  color: selected
                      ? AppDesignTokens.navAccent
                      : AppDesignTokens.textSecondary,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  fontSize: 13,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _OutlineChip extends StatelessWidget {
  const _OutlineChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected
                  ? AppDesignTokens.navAccent.withValues(alpha: 0.55)
                  : AppDesignTokens.borderGray,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected
                  ? AppDesignTokens.navAccent
                  : AppDesignTokens.textSecondary,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
              fontSize: 12,
            ),
          ),
        ),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.turn, required this.personaAsset});

  final _ChatTurn turn;
  final String personaAsset;

  @override
  Widget build(BuildContext context) {
    final bool mine = turn.role == 'user';
    final bool system = turn.role == 'system';
    if (system) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Center(
          child: Text(
            turn.text,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppDesignTokens.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      );
    }

    final TextStyle bodyStyle = TextStyle(
      color: mine ? AppDesignTokens.textSecondary : AppDesignTokens.textPrimary,
      height: 1.5,
      fontSize: 14,
    );

    if (mine) {
      return Align(
        alignment: Alignment.centerRight,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 10, left: 36),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * 0.78,
            ),
            child: Text(
              turn.text,
              textAlign: TextAlign.right,
              style: bodyStyle,
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          ClipOval(
            child: Image.asset(
              personaAsset,
              width: 28,
              height: 28,
              fit: BoxFit.cover,
              errorBuilder:
                  (BuildContext context, Object error, StackTrace? st) {
                return CircleAvatar(
                  radius: 14,
                  backgroundColor: AppDesignTokens.navAccentSoft,
                  child: Icon(
                    Icons.person,
                    size: 16,
                    color: AppDesignTokens.navAccent,
                  ),
                );
              },
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              turn.text,
              style: bodyStyle,
            ),
          ),
        ],
      ),
    );
  }
}
