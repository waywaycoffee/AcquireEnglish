import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../ai_tutor/presentation/companion_ball_controller.dart';
import '../../ai_tutor/presentation/companion_proactive_teach.dart';
import '../../ai_tutor/presentation/immersive_tutor_launch.dart';
import '../../ai_tutor/presentation/page_companion.dart';
import '../../digital_human/data/digital_human_catalog.dart';
import '../../digital_human/data/oral_coach_pipeline_client.dart';
import '../../digital_human/presentation/guided_lesson_layer.dart';
import '../../membership/domain/oral_doc_library.dart';
import '../../membership/domain/oral_explore_entitlements.dart';
import '../../player/data/pronunciation_providers.dart';
import '../../player/domain/pronunciation_assessment.dart';
import '../../player/presentation/widgets/pronunciation_assessment_dialog.dart';
import '../../digital_human/data/companion_voice.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../shared/data/word_pronunciation_service.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../data/reading_coach_context.dart';
import '../domain/reading_doc.dart';
import 'reading_page_quiz.dart';

class _ChatBubble {
  const _ChatBubble({required this.role, required this.text});

  final String role; // user | coach
  final String text;
}

/// Draggable digital-human orb on the reading page; tap to voice-ask the coach.
class ReadingDigitalHumanBallHost extends ConsumerStatefulWidget {
  const ReadingDigitalHumanBallHost({
    required this.doc,
    required this.child,
    this.focusedSentence = '',
    this.pagePassage = '',
    this.onPauseForTeach,
    this.onResumeAfterTeach,
    this.onPreparePageQuiz,
    this.onOpenPageQuiz,
    super.key,
  });

  final ReadingDoc doc;
  final Widget child;
  final String focusedSentence;
  /// Current page (or doc window) for banxue / immersive launch.
  final String pagePassage;
  /// Pause TTS before teach (e.g. reader `_pauseReadingForLookup`).
  final Future<void> Function()? onPauseForTeach;
  /// Resume TTS after 懂了/停止讲解 when teach was started during continuous read.
  final Future<void> Function()? onResumeAfterTeach;
  /// Build quiz while the companion sheet stays open.
  final Future<ReadingPageQuizBundle?> Function()? onPreparePageQuiz;
  /// Called after the sheet closes with a ready quiz bundle.
  final Future<void> Function(ReadingPageQuizBundle bundle)? onOpenPageQuiz;

  @override
  ConsumerState<ReadingDigitalHumanBallHost> createState() =>
      _ReadingDigitalHumanBallHostState();
}

class _ReadingDigitalHumanBallHostState
    extends ConsumerState<ReadingDigitalHumanBallHost> {
  Offset _offset = const Offset(18, 140);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncGlobalFocus());
  }

  @override
  void didUpdateWidget(covariant ReadingDigitalHumanBallHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.doc.id != widget.doc.id ||
        oldWidget.focusedSentence != widget.focusedSentence) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncGlobalFocus());
    }
  }

  void _syncGlobalFocus() {
    if (!mounted) return;
    if (!ref.read(companionBallEnabledProvider)) return;
    ref.read(companionBallProvider.notifier).rememberFocus(
          materialType: 'reading',
          materialId: widget.doc.id,
          title: widget.doc.title,
          excerpt: widget.focusedSentence,
        );
  }

  ImmersiveTutorLaunchContext _readingLaunch() {
    final String passage = widget.pagePassage.trim().isNotEmpty
        ? widget.pagePassage.trim()
        : widget.doc.plainText.trim();
    final String window = passage.length > 2400
        ? '${passage.substring(0, 2400)}…'
        : passage;
    return ImmersiveTutorLaunchContext.fromReading(
      docId: widget.doc.id,
      focusedSentence: widget.focusedSentence,
      pageOrDocPassage: window,
    );
  }

  Future<void> _openBanxueTeach() async {
    final ImmersiveTutorLaunchContext launch = _readingLaunch();
    if (launch.contextExcerpt.trim().isEmpty) return;
    final Future<void> Function()? pause = widget.onPauseForTeach;
    await openBanxueTeachForReading(
      context,
      ref,
      launch: launch,
      pauseReading: () async {
        if (pause != null) await pause();
      },
      resumeReading: widget.onResumeAfterTeach,
      force: true,
    );
  }

  Future<void> _openSheet() async {
    if (!mounted) return;
    if (ref.read(companionBallProvider).mode.shouldProactiveTeach) {
      await _openBanxueTeach();
      return;
    }
    final String? action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppDesignTokens.appWhite,
      showDragHandle: true,
      builder: (BuildContext ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  '本篇学习',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppDesignTokens.textPrimary,
                  ),
                ),
                const SizedBox(height: 12),
                ListTile(
                  leading: Icon(
                    Icons.record_voice_over_rounded,
                    color: AppDesignTokens.brandGreen,
                  ),
                  title: Text(
                    '数字人精讲',
                    style: TextStyle(color: AppDesignTokens.textPrimary),
                  ),
                  subtitle: Text(
                    '素材锚定讲解 · 跟读回写',
                    style: TextStyle(color: AppDesignTokens.textSecondary),
                  ),
                  onTap: () => Navigator.pop(ctx, 'guided'),
                ),
                ListTile(
                  leading: Icon(
                    Icons.psychology_alt_rounded,
                    color: AppDesignTokens.primaryBlue,
                  ),
                  title: Text(
                    '随时问伴读',
                    style: TextStyle(
                      color: AppDesignTokens.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: Text(
                    '精读问答 · 走云端伴读',
                    style: TextStyle(color: AppDesignTokens.textSecondary),
                  ),
                  onTap: () => Navigator.pop(ctx, 'tutor'),
                ),
                ListTile(
                  leading: Icon(
                    Icons.mic_rounded,
                    color: AppDesignTokens.brandGreen,
                  ),
                  title: Text(
                    '口语陪练',
                    style: TextStyle(color: AppDesignTokens.textPrimary),
                  ),
                  subtitle: Text(
                    '按住开口 · 数字人口语课堂',
                    style: TextStyle(color: AppDesignTokens.textSecondary),
                  ),
                  onTap: () => Navigator.pop(ctx, 'ask'),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (!mounted || action == null) return;
    if (action == 'guided') {
      final String passage = widget.doc.plainText.trim();
      final String focus = widget.focusedSentence.trim();
      final String excerpt = focus.isNotEmpty
          ? focus
          : (passage.length > 1200 ? '${passage.substring(0, 1200)}…' : passage);
      await showGuidedLessonLayer(
        context,
        materialType: 'reading',
        materialId: widget.doc.id,
        extraContext:
            '阅读精讲《${widget.doc.displayTitle}》。\n'
            '请根据下面原文生成讲解→跟读→轻提问→小结，不要用与本文无关的通用套话。\n'
            '$excerpt',
      );
      return;
    }
    if (action == 'tutor') {
      final Future<void> Function()? pause = widget.onPauseForTeach;
      if (pause != null) await pause();
      if (!mounted) return;
      final ImmersiveTutorLaunchContext launch = _readingLaunch();
      final String text = <String>[
        launch.contextExcerpt,
        launch.contextPassage,
      ].where((String line) => line.trim().isNotEmpty).join('\n');
      await openCompanionPassage(
        context,
        CompanionPassage(
          widget.doc.displayTitle,
          text,
          type: 'reading',
          id: widget.doc.id,
          page: CompanionPage(
            title: widget.doc.displayTitle,
            number: 1,
            total: 1,
          ),
        ),
      );
      return;
    }
    await _openAskSheet();
  }

  Future<void> _openAskSheet() async {
    final OralExploreSnapshot explore =
        await ref.read(oralExploreSnapshotProvider.future);
    final bool allowed = await OralDocLibraryStore.registerDoc(
      docId: widget.doc.id,
      limits: explore.docLibraries,
    );
    if (!allowed) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '口语文档库已达上限（${explore.docLibraries.limit} 个）。'
            '探索版请先移除其他文档再挂载。',
          ),
        ),
      );
      return;
    }
    if (!mounted) return;
    final ReadingPageQuizBundle? bundle =
        await showModalBottomSheet<ReadingPageQuizBundle>(
      context: context,
      backgroundColor: AppDesignTokens.appWhite,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (BuildContext ctx) {
        return ReadingCoachAskSheet(
          doc: widget.doc,
          focusedSentence: widget.focusedSentence,
          onPreparePageQuiz: widget.onPreparePageQuiz,
        );
      },
    );
    if (!mounted || bundle == null) return;
    final Future<void> Function(ReadingPageQuizBundle bundle)? open =
        widget.onOpenPageQuiz;
    if (open != null) {
      await open(bundle);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool globalBallOn = ref.watch(companionBallEnabledProvider);
    final DigitalHumanPersona persona =
        ref.watch(learningSettingsProvider).selectedDigitalHuman;
    final String avatar = persona.assetPath;

    // Avoid double orbs when the system companion ball is enabled.
    if (globalBallOn) {
      return widget.child;
    }

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        Positioned.fill(child: widget.child),
        Positioned(
          right: _offset.dx,
          bottom: _offset.dy,
          child: GestureDetector(
            onPanUpdate: (DragUpdateDetails d) {
              setState(() {
                _offset = Offset(
                  (_offset.dx - d.delta.dx).clamp(8, 280),
                  (_offset.dy - d.delta.dy).clamp(80, 640),
                );
              });
            },
            onTap: _openSheet,
            child: Material(
              color: Colors.transparent,
              elevation: 6,
              shape: const CircleBorder(),
              child: Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.95),
                    width: 2.5,
                  ),
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: AppDesignTokens.brandGreenDark.withValues(
                        alpha: 0.35,
                      ),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    Image.asset(
                      avatar,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => ColoredBox(
                        color: AppDesignTokens.brandGreenDark,
                        child: Center(
                          child: Text(
                            persona.displayName.isNotEmpty
                                ? persona.displayName[0]
                                : '?',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: 22,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.only(bottom: 3, top: 2),
                        color: Colors.black.withValues(alpha: 0.45),
                        child: const Text(
                          '问我',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            height: 1.1,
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
      ],
    );
  }
}

class ReadingCoachAskSheet extends ConsumerStatefulWidget {
  const ReadingCoachAskSheet({
    required this.doc,
    this.focusedSentence = '',
    this.onPreparePageQuiz,
    super.key,
  });

  final ReadingDoc doc;
  final String focusedSentence;
  final Future<ReadingPageQuizBundle?> Function()? onPreparePageQuiz;

  @override
  ConsumerState<ReadingCoachAskSheet> createState() =>
      _ReadingCoachAskSheetState();
}

class _ReadingCoachAskSheetState extends ConsumerState<ReadingCoachAskSheet> {
  static const int _maxRecordingBytes =
      Pcm16MonoAudio.expectedSampleRate * 2 * 45;

  final OralCoachPipelineClient _pipeline = OralCoachPipelineClient();
  final TextEditingController _text = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final List<_ChatBubble> _bubbles = <_ChatBubble>[];
  final Uint8List _recordingBuffer = Uint8List(_maxRecordingBytes);

  PronunciationMicrophone? _microphone;
  StreamSubscription<Uint8List>? _recordingSubscription;
  Timer? _recordingLimitTimer;
  Timer? _sceneQuestionTimer;
  bool _sceneConversation = false;
  bool _sceneQuestionAsked = false;
  OralCoachSession? _session;
  int _recordingBytesWritten = 0;
  bool _recordingActive = false;
  bool _busy = false;
  bool _greeted = false;
  /// Default off: opening the sheet must not auto-play AI/TTS voice.
  bool _coachVoiceEnabled = false;
  String _status = '按住麦克风提问';
  String? _error;

  @override
  void initState() {
    super.initState();
    _microphone = ref.read(pronunciationMicrophoneFactoryProvider)();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_ensureSessionAndGreet());
    });
  }

  @override
  void dispose() {
    _recordingLimitTimer?.cancel();
    _sceneQuestionTimer?.cancel();
    unawaited(_recordingSubscription?.cancel());
    unawaited(_microphone?.dispose() ?? Future<void>.value());
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOut,
      );
    });
  }

  OralCoachVideoContext _contextFor(LearningSettingsState settings) {
    final DigitalHumanPersona persona = settings.selectedDigitalHuman;
    return buildReadingCoachContext(
      doc: widget.doc,
      persona: persona,
      focusedSentence: widget.focusedSentence,
      ttsVoice: readingCoachVoiceForPersona(persona),
    );
  }

  Future<void> _ensureSessionAndGreet() async {
    final LearningSettingsState settings = ref.read(learningSettingsProvider);
    if (!settings.usesOralCoachPipeline) {
      setState(() {
        _error = '请先在设置中启用「视频陪练管线」';
        _status = '陪练未连接';
      });
      return;
    }
    try {
      setState(() {
        _busy = true;
        _status = '数字人准备中…';
        _error = null;
      });
      final OralCoachSession session = await _pipeline.createSession(
        rawBaseUrl: settings.oralCoachPipelineUrl,
        context: _contextFor(settings),
      );
      if (!mounted) return;
      _session = session;
      final DigitalHumanPersona persona = settings.selectedDigitalHuman;
      final String greet =
          '你好，我是 ${persona.displayName}。一起读《${widget.doc.title}》—— '
          '有不懂的词或句子，按住麦克风问我；'
          '也可以点下方「出阅读理解题」考考自己。';
      setState(() {
        _bubbles.add(_ChatBubble(role: 'coach', text: greet));
        _busy = false;
        _status = '按住麦克风提问';
        _greeted = true;
      });
      _scrollToEnd();
      // Never auto-play greeting voice (绿野仙踪等长篇打开伴读时最易“偷跑”).
      if (_coachVoiceEnabled) {
        await _speakCoach(greet, settings);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '连接失败：$error';
        _status = '稍后重试';
      });
    }
  }

  Future<void> _speakCoach(String text, LearningSettingsState settings) async {
    final String spoken = text.trim();
    if (spoken.isEmpty || !_coachVoiceEnabled) return;
    final DigitalHumanPersona persona = settings.selectedDigitalHuman;
    try {
      final url = await companionVoice.resolve(settings, spoken);
      if (!mounted || !_coachVoiceEnabled || _recordingActive ||
          ref.read(learningSettingsProvider).selectedDigitalHuman.id != persona.id) return;
      if (url.isNotEmpty) {
        await ref.read(wordPronunciationServiceProvider).playRecordingOnly(
              spoken,
              recordedUrl: url,
            );
        return;
      }
    } catch (_) {
      if (mounted && _coachVoiceEnabled) {
        setState(() => _error = '所选音色暂不可用，请稍后重试');
      }
    }
  }

  Future<void> _onHoldStart() async {
    if (_busy || _recordingActive) return;
    if (_session == null && !_greeted) {
      await _ensureSessionAndGreet();
      if (_session == null) return;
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
      if (!mounted) return;
      if (!allowed) {
        setState(() => _error = '需要麦克风权限');
        return;
      }
      final Stream<Uint8List> stream = await microphone.start();
      if (!mounted) {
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
          if (!mounted) return;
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
    if (!_recordingActive) return;
    _recordingLimitTimer?.cancel();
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
      setState(() {
        _busy = false;
        _status = '没听清，请再说一次';
      });
      return;
    }

    String? path;
    try {
      final Directory directory = await getTemporaryDirectory();
      path =
          '${directory.path}/reading-coach-${DateTime.now().microsecondsSinceEpoch}.wav';
      await File(path).writeAsBytes(audio.toWav(), flush: true);
      await _runVoiceTurn(audioPath: path);
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '$error';
          _status = '本回合失败';
        });
      }
    } finally {
      if (path != null) {
        try {
          final File file = File(path);
          if (file.existsSync()) await file.delete();
        } catch (_) {}
      }
    }
  }

  Future<void> _runVoiceTurn({required String audioPath}) async {
    final LearningSettingsState settings = ref.read(learningSettingsProvider);
    OralCoachSession? session = _session;
    if (session == null) {
      session = await _pipeline.createSession(
        rawBaseUrl: settings.oralCoachPipelineUrl,
        context: _contextFor(settings),
      );
      _session = session;
    } else {
      try {
        await _pipeline.updateContext(
          session: session,
          context: _contextFor(settings),
        );
      } catch (_) {}
    }
    if (!mounted) return;

    final DigitalHumanPersona persona = settings.selectedDigitalHuman;
    final OralCoachTurnResult turn = await _pipeline.turn(
      session: session,
      audioPath: audioPath,
      digitalHumanId: persona.id,
      ttsVoice: readingCoachVoiceForPersona(persona),
      replyLanguage: 'zh',
      textOnly: true,
    );
    if (!mounted) return;
    final String confirmed = turn.transcript.trim();
    if (confirmed.isEmpty) {
      setState(() {
        _busy = false;
        _status = '没听清，请再说一次';
      });
      return;
    }
    await _applyTurnReply(
      settings: settings,
      turn: turn,
      confirmed: confirmed,
    );
  }

  void _toggleSceneConversation(bool enabled) {
    _sceneQuestionTimer?.cancel();
    setState(() => _sceneConversation = enabled);
    if (!enabled || _sceneQuestionAsked) return;
    _sceneQuestionTimer = Timer.periodic(const Duration(seconds: 20), (Timer timer) {
      if (!mounted || !_sceneConversation) {
        timer.cancel();
        return;
      }
      if (_busy || _recordingActive || _text.text.trim().isNotEmpty ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
          ModalRoute.of(context)?.isCurrent != true ||
          !ref.read(learningSettingsProvider).usesOralCoachPipeline) {
        return;
      }
      timer.cancel();
      _sceneQuestionAsked = true;
      unawaited(_sendTyped(sceneQuestion: true));
    });
  }

  Future<void> _sendTyped({bool sceneQuestion = false}) async {
    final String question = sceneQuestion
        ? 'Act as a friendly English conversation coach. Based on the current reading passage, '
              'ask one short English question that connects its topic to my everyday life. '
              'Ask only the question and wait for my answer.'
        : _text.text.trim();
    if (question.isEmpty || _busy) return;
    final LearningSettingsState settings = ref.read(learningSettingsProvider);
    if (!settings.usesOralCoachPipeline) {
      setState(() => _error = '请先在设置中启用「视频陪练管线」');
      return;
    }
    setState(() {
      _busy = true;
      _status = '外教思考中…';
      _error = null;
      _text.clear();
    });
    String? path;
    try {
      OralCoachSession? session = _session;
      if (session == null) {
        session = await _pipeline.createSession(
          rawBaseUrl: settings.oralCoachPipelineUrl,
          context: _contextFor(settings),
        );
        _session = session;
      }
      // Tiny silence WAV so the server can create a draft; confirmed_text wins.
      final Pcm16MonoAudio silence = Pcm16MonoAudio(
        bytes: Uint8List((Pcm16MonoAudio.expectedSampleRate ~/ 5) & ~1),
        sampleRate: Pcm16MonoAudio.expectedSampleRate,
      );
      final Directory directory = await getTemporaryDirectory();
      path =
          '${directory.path}/reading-coach-text-${DateTime.now().microsecondsSinceEpoch}.wav';
      await File(path).writeAsBytes(silence.toWav(), flush: true);
      final OralCoachDraftResult draft = await _pipeline.createDraft(
        session: session,
        audioPath: path,
      );
      if (!mounted) return;
      await _confirmAndReply(
        settings: settings,
        session: session,
        draftId: draft.draftId,
        confirmed: question,
        showUserMessage: !sceneQuestion,
      );
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '$error';
          _status = '发送失败';
        });
      }
    } finally {
      if (path != null) {
        try {
          final File file = File(path);
          if (file.existsSync()) await file.delete();
        } catch (_) {}
      }
    }
  }

  Future<void> _confirmAndReply({
    required LearningSettingsState settings,
    required OralCoachSession session,
    required String draftId,
    required String confirmed,
    bool showUserMessage = true,
  }) async {
    final DigitalHumanPersona persona = settings.selectedDigitalHuman;
    setState(() {
      if (showUserMessage) _bubbles.add(_ChatBubble(role: 'user', text: confirmed));
      _busy = true;
      _status = '外教思考中…';
    });
    _scrollToEnd();

    final OralCoachTurnResult turn = await _pipeline.confirmDraft(
      session: session,
      draftId: draftId,
      confirmedText: confirmed,
      digitalHumanId: persona.id,
      ttsVoice: readingCoachVoiceForPersona(persona),
      replyLanguage: showUserMessage ? 'zh' : 'en',
      textOnly: true,
    );
    if (!mounted) return;
    await _applyTurnReply(
      settings: settings,
      turn: turn,
      confirmed: confirmed,
      showUserMessage: false, // already appended above when needed
      alreadyShowedUser: showUserMessage,
    );
  }

  Future<void> _applyTurnReply({
    required LearningSettingsState settings,
    required OralCoachTurnResult turn,
    required String confirmed,
    bool showUserMessage = true,
    bool alreadyShowedUser = false,
  }) async {
    if (showUserMessage && !alreadyShowedUser) {
      setState(() {
        _bubbles.add(_ChatBubble(role: 'user', text: confirmed));
        _busy = true;
        _status = '外教思考中…';
      });
      _scrollToEnd();
    }
    final String reply = turn.coachText.trim().isNotEmpty
        ? turn.coachText.trim()
        : turn.avatarText.trim();
    final String shown = reply.isEmpty ? '（教练暂时没有回复，请再试一次）' : reply;
    setState(() {
      _bubbles.add(_ChatBubble(role: 'coach', text: shown));
      _busy = false;
      _status = '按住麦克风提问';
    });
    _scrollToEnd();

    if (!_coachVoiceEnabled) return;
    await _speakCoach(shown, settings);
  }

  @override
  Widget build(BuildContext context) {
    final DigitalHumanPersona persona =
        ref.watch(learningSettingsProvider).selectedDigitalHuman;
    final double bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final String focus = widget.focusedSentence.trim();

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.72,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Row(
                children: <Widget>[
                  CircleAvatar(
                    radius: 22,
                    backgroundImage: AssetImage(
                      persona.assetPath,
                    ),
                    onBackgroundImageError: (_, __) {},
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          '${persona.displayName} · 阅读陪练',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                        ),
                        Text(
                          focus.isEmpty
                              ? '针对《${widget.doc.title}》随时提问'
                              : '当前句：${focus.length > 48 ? '${focus.substring(0, 48)}…' : focus}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFF6B6B76),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    children: <Widget>[
                      Icon(
                        _coachVoiceEnabled
                            ? Icons.volume_up_rounded
                            : Icons.volume_off_rounded,
                        size: 18,
                        color: const Color(0xFF6B6B76),
                      ),
                      Switch(
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        value: _coachVoiceEnabled,
                        onChanged: (bool v) {
                          setState(() => _coachVoiceEnabled = v);
                          if (!v) {
                            unawaited(
                              ref
                                  .read(wordPronunciationServiceProvider)
                                  .stop(),
                            );
                          }
                        },
                      ),
                      const Text(
                        '语音',
                        style: TextStyle(fontSize: 10, color: Color(0xFF6B6B76)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: FilterChip(
                  label: const Text('场景对话 · 教练可主动提问'),
                  selected: _sceneConversation,
                  onSelected: _busy || _recordingActive
                      ? null
                      : _toggleSceneConversation,
                ),
              ),
            ),
            if (RegExp('[A-Za-z]').hasMatch(widget.focusedSentence))
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _busy || _recordingActive
                      ? null
                      : () => showPronunciationAssessmentDialog(
                          context,
                          target: PronunciationAssessmentTarget.wordOnly(
                            widget.focusedSentence,
                          ),
                          readingPractice: true,
                        ),
                  icon: const Icon(Icons.record_voice_over_outlined),
                  label: const Text('跟读当前句'),
                ),
              ),
            if ((_error ?? '').isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Text(
                  _error!,
                  style: const TextStyle(color: Color(0xFFB42318), fontSize: 12),
                ),
              ),
            if (widget.onPreparePageQuiz != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.tonalIcon(
                    onPressed: _busy
                        ? null
                        : () async {
                            setState(() {
                              _busy = true;
                              _error = null;
                              _status = '正在出阅读理解题…';
                            });
                            try {
                              final ReadingPageQuizBundle? bundle =
                                  await widget.onPreparePageQuiz!();
                              if (!mounted) return;
                              if (bundle == null || bundle.quiz.isEmpty) {
                                setState(() {
                                  _error = '出题失败，请稍后重试或换一节内容更完整的页';
                                  _status = '按住麦克风提问';
                                });
                                return;
                              }
                              Navigator.of(context).pop(bundle);
                            } catch (error) {
                              if (!mounted) return;
                              final String message = error is StateError
                                  ? error.message
                                  : '出题失败，请检查登录与网络后重试';
                              setState(() {
                                _error = message;
                                _status = '按住麦克风提问';
                              });
                            } finally {
                              if (mounted) {
                                setState(() => _busy = false);
                              }
                            }
                          },
                    icon: _busy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.quiz_outlined),
                    label: Text(_busy ? '正在出题…' : 'AI 出本节阅读理解题'),
                  ),
                ),
              ),
            Expanded(
              child: ListView.builder(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                itemCount: _bubbles.length,
                itemBuilder: (BuildContext context, int index) {
                  final _ChatBubble bubble = _bubbles[index];
                  final bool mine = bubble.role == 'user';
                  return Align(
                    alignment:
                        mine ? Alignment.centerRight : Alignment.centerLeft,
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      constraints: BoxConstraints(
                        maxWidth: MediaQuery.sizeOf(context).width * 0.78,
                      ),
                      decoration: BoxDecoration(
                        color: mine
                            ? AppDesignTokens.brandGreenDark
                            : const Color(0xFFF2F2F5),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        bubble.text,
                        style: TextStyle(
                          color: mine ? Colors.white : const Color(0xFF2A2A32),
                          height: 1.4,
                          fontSize: 14.5,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                _status,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  color: _recordingActive
                      ? AppDesignTokens.brandGreenDark
                      : const Color(0xFF6B6B76),
                  fontWeight:
                      _recordingActive ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                0,
                16,
                MediaQuery.paddingOf(context).bottom + 12,
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      controller: _text,
                      enabled: !_busy && !_recordingActive,
                      minLines: 1,
                      maxLines: 3,
                      decoration: InputDecoration(
                        hintText: '或输入问题…',
                        filled: true,
                        fillColor: const Color(0xFFF7F7F9),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(22),
                          borderSide: BorderSide.none,
                        ),
                      ),
                      onSubmitted: (_) => unawaited(_sendTyped()),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: _busy || _recordingActive
                        ? null
                        : () => unawaited(_sendTyped()),
                    style: IconButton.styleFrom(
                      backgroundColor: const Color(0xFFE8F5E9),
                      foregroundColor: AppDesignTokens.brandGreenDark,
                    ),
                    icon: const Icon(Icons.send_rounded),
                  ),
                  const SizedBox(width: 6),
                  Listener(
                    onPointerDown: (_) => unawaited(_onHoldStart()),
                    onPointerUp: (_) => unawaited(_stopRecordingAndSend()),
                    onPointerCancel: (_) => unawaited(_stopRecordingAndSend()),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      width: 58,
                      height: 58,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _recordingActive
                            ? const Color(0xFFB42318)
                            : AppDesignTokens.brandGreenDark,
                        boxShadow: <BoxShadow>[
                          BoxShadow(
                            color: (_recordingActive
                                    ? const Color(0xFFB42318)
                                    : AppDesignTokens.brandGreenDark)
                                .withValues(alpha: 0.35),
                            blurRadius: 10,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: Icon(
                        _recordingActive
                            ? Icons.mic_rounded
                            : Icons.mic_none_rounded,
                        color: Colors.white,
                        size: 28,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
