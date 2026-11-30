import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../../../constants/feature_flags.dart';
import '../../../home/presentation/learning_dashboard_provider.dart';
import '../../../home/presentation/read_aloud_report_provider.dart';
import '../../../settings/data/pronunciation_credentials.dart';
import '../../../sync/data/acquire_api_client.dart';
import '../../data/pronunciation_audio_extractor.dart';
import '../../data/dub_session_store.dart';
import '../../data/pronunciation_providers.dart';
import '../../data/tencent_pronunciation_service.dart';
import '../../domain/pronunciation_assessment.dart';
import '../../../shared/presentation/pad/app_design_tokens.dart';
import 'pronunciation_phone_details.dart';
import 'shadowing_score_ring.dart';
import 'shadowing_word_legend.dart';

Future<void> showPronunciationAssessmentDialog(
  BuildContext context, {
  required PronunciationAssessmentTarget target,
  String? episodeId,
  bool readingPractice = false,
  ValueChanged<PronunciationAssessmentResult>? onResult,
}) {
  return showDialog<void>(
    context: context,
    useSafeArea: false,
    barrierColor: Colors.transparent,
    builder: (BuildContext context) => PronunciationAssessmentDialog(
      target: target,
      episodeId: episodeId,
      readingPractice: readingPractice,
      onResult: onResult,
    ),
  );
}

class PronunciationAssessmentDialog extends ConsumerStatefulWidget {
  const PronunciationAssessmentDialog({required this.target, this.episodeId, this.readingPractice = false, this.onResult, super.key});

  final String? episodeId;
  final bool readingPractice;
  final ValueChanged<PronunciationAssessmentResult>? onResult;

  final PronunciationAssessmentTarget target;

  @override
  ConsumerState<PronunciationAssessmentDialog> createState() =>
      _PronunciationAssessmentDialogState();
}

class _PronunciationAssessmentDialogState
    extends ConsumerState<PronunciationAssessmentDialog>
    with WidgetsBindingObserver {
  static const int _maxRecordingBytes =
      Pcm16MonoAudio.expectedSampleRate * 2 * 60;

  late final PronunciationMicrophone _microphone;
  late final PronunciationPreviewPlayer _previewPlayer;
  final Uint8List _recordingBuffer = Uint8List(_maxRecordingBytes);
  int _recordingBytesWritten = 0;
  StreamSubscription<Uint8List>? _recordingSubscription;
  Timer? _recordingRefreshTimer;
  Timer? _recordingLimitTimer;
  Stopwatch? _recordingStopwatch;
  PronunciationAudioSegment? _reference;
  Pcm16MonoAudio? _recording;
  PronunciationAssessmentResult? _result;
  String? _recordingPath;
  DateTime? _takeCreatedAt;
  String? _readAloudAttemptId;
  String? _message;
  String? _referenceError;
  bool _loadingReference = true;
  bool _recordingActive = false;
  bool _finishingRecording = false;
  bool _assessing = false;
  bool _resourcesReleased = false;
  bool _releasing = false;
  bool _closing = false;
  Future<void> Function()? _cancelExtraction;
  Future<void> Function()? _cancelAssessment;
  Future<void>? _releaseFuture;
  int _assessmentAttempt = 0;
  StreamSubscription<Duration>? _previewSubscription;
  int _previewPositionMs = 0;
  String? _playingPath;
  List<double> _referenceWaveform = const <double>[];
  List<double> _recordingWaveform = const <double>[];
  bool _highPrecisionMode = false;
  bool _waveformExpanded = true;

  static const Color _originalColor = Color(0xFF93E7FF);
  static const Color _ownColor = Color(0xFFFFB878);

  @override
  void initState() {
    super.initState();
    _microphone = ref.read(pronunciationMicrophoneFactoryProvider)();
    _previewPlayer = ref.read(pronunciationPreviewPlayerFactoryProvider)();
    _previewSubscription = _previewPlayer.position.listen((Duration position) {
      if (mounted && !_resourcesReleased && _playingPath != null) {
        setState(() => _previewPositionMs = position.inMilliseconds);
      }
    });
    WidgetsBinding.instance.addObserver(this);
    if (widget.target.videoSource.isNotEmpty) unawaited(_loadReferenceAudio());
    else _loadingReference = false;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      unawaited(_releaseResources(clearTemporaryFiles: true));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_releaseResources(clearTemporaryFiles: true));
    super.dispose();
  }

  Future<void> _loadReferenceAudio() async {
    final String? validationError = widget.target.validationError;
    if (validationError != null) {
      if (mounted) {
        setState(() {
          _loadingReference = false;
          _referenceError = validationError;
        });
      }
      return;
    }
    try {
      final PronunciationAudioSegment segment = await ref
          .read(pronunciationAudioExtractorProvider)
          .extract(
            source: widget.target.videoSource,
            startMs: widget.target.startMs,
            endMs: widget.target.endMs,
            videoDuration: widget.target.videoDuration,
            onCancelAvailable: _registerExtractionCancel,
          );
      _cancelExtraction = null;
      if (!mounted || _resourcesReleased) {
        await _deleteTemporaryPath(segment.path);
        return;
      }
      final Pcm16MonoAudio aligned = segment.audio.trimLeadingSilence();
      try {
        if (aligned.bytes.isEmpty) {
          throw const PronunciationAudioExtractionException('这段原声未检测到有效声音。');
        }
        if (!identical(aligned, segment.audio)) {
          await File(segment.path).writeAsBytes(aligned.toWav(), flush: true);
        }
      } catch (_) {
        await _deleteTemporaryPath(segment.path);
        rethrow;
      }
      if (!mounted || _resourcesReleased) {
        await _deleteTemporaryPath(segment.path);
        return;
      }
      setState(() {
        _referenceWaveform = aligned.waveform;
        _reference = PronunciationAudioSegment(
          path: segment.path,
          audio: aligned,
        );
        _loadingReference = false;
      });
    } on PronunciationAudioExtractionException catch (error) {
      if (!mounted || _resourcesReleased) return;
      setState(() {
        _loadingReference = false;
        _referenceError = error.message;
      });
    } catch (_) {
      if (!mounted || _resourcesReleased) return;
      setState(() {
        _loadingReference = false;
        _referenceError = '原声暂不可用。';
      });
    }
  }

  void _registerExtractionCancel(Future<void> Function() cancel) {
    if (_resourcesReleased) {
      unawaited(_runCleanup(cancel));
      return;
    }
    _cancelExtraction = cancel;
  }

  void _registerAssessmentCancel(Future<void> Function() cancel) {
    if (_resourcesReleased) {
      unawaited(_runCleanup(cancel));
      return;
    }
    _cancelAssessment = cancel;
  }

  Future<void> _startRecording() async {
    if (_resourcesReleased ||
        _recordingActive ||
        _finishingRecording ||
        _assessing) {
      return;
    }
    setState(() {
      _message = null;
      _result = null;
      _finishingRecording = true;
      _playingPath = null;
      _previewPositionMs = 0;
    });
    try {
      await _previewPlayer.stop();
      await _deleteRecordingFile();
      _recordingBuffer.fillRange(0, _recordingBytesWritten, 0);
      _recordingBytesWritten = 0;
      final bool allowed = await _microphone.requestPermission();
      if (!mounted || _resourcesReleased) return;
      if (!allowed) {
        setState(() {
          _message = '需要麦克风权限才能录制跟读。';
          _finishingRecording = false;
        });
        return;
      }
      final Stream<Uint8List> stream = await _microphone.start();
      if (!mounted || _resourcesReleased) {
        await _microphone.cancel();
        return;
      }
      _recordingBytesWritten = 0;
      _recording = null;
      _recordingStopwatch = Stopwatch()..start();
      setState(() {
        _recordingActive = true;
        _finishingRecording = false;
      });
      _recordingSubscription = stream.listen(
        (Uint8List chunk) {
          if (_recordingActive && !_resourcesReleased) {
            final int remaining = _maxRecordingBytes - _recordingBytesWritten;
            if (remaining > 0) {
              final int bytesToCopy = min(remaining, chunk.length);
              _recordingBuffer.setRange(
                _recordingBytesWritten,
                _recordingBytesWritten + bytesToCopy,
                chunk,
              );
              _recordingBytesWritten += bytesToCopy;
            }
            if (_recordingBytesWritten >= _maxRecordingBytes) {
              unawaited(_stopRecording(reachedLimit: true));
            }
          }
        },
        onError: (Object _) {
          if (mounted && !_resourcesReleased) {
            setState(() => _message = '录音中断，请重新录制。');
          }
          unawaited(_stopRecording(discard: true));
        },
      );
      _recordingRefreshTimer = Timer.periodic(
        const Duration(milliseconds: 220),
        (_) {
          if (mounted && _recordingActive) setState(() {});
        },
      );
      _recordingLimitTimer = Timer(
        const Duration(seconds: 60),
        () => unawaited(_stopRecording(reachedLimit: true)),
      );
    } catch (_) {
      if (!mounted || _resourcesReleased) return;
      setState(() {
        _recordingActive = false;
        _finishingRecording = false;
        _message = '无法启动录音，请检查麦克风权限。';
      });
    }
  }

  Future<void> _stopRecording({
    bool reachedLimit = false,
    bool discard = false,
  }) async {
    if (!_recordingActive || _finishingRecording) return;
    bool shouldDiscard = discard;
    setState(() {
      _finishingRecording = true;
    });
    _recordingLimitTimer?.cancel();
    _recordingRefreshTimer?.cancel();
    _recordingStopwatch?.stop();
    try {
      await _microphone.stop();
    } catch (_) {
      shouldDiscard = true;
    }
    await _recordingSubscription?.cancel();
    _recordingSubscription = null;
    if (shouldDiscard || _resourcesReleased) {
      _recordingBuffer.fillRange(0, _recordingBytesWritten, 0);
      _recordingBytesWritten = 0;
      if (mounted) {
        setState(() {
          _recordingActive = false;
          _finishingRecording = false;
          _recording = null;
        });
      }
      return;
    }
    final int audioLength = _recordingBytesWritten & ~1;
    final Uint8List audioBytes = _recordingBuffer.sublist(0, audioLength);
    final Pcm16MonoAudio audio = Pcm16MonoAudio(
      bytes: audioBytes,
      sampleRate: Pcm16MonoAudio.expectedSampleRate,
    ).trimLeadingSilence();
    _recordingBuffer.fillRange(0, _recordingBytesWritten, 0);
    _recordingBytesWritten = 0;
    if (!audio.hasSpeechEnergy) {
      if (mounted) {
        setState(() {
          _recordingActive = false;
          _finishingRecording = false;
          _recording = null;
          _message = '未检测到有效语音，请靠近麦克风后重录。';
        });
      }
      return;
    }
    String? path;
    try {
      final Directory directory = await getTemporaryDirectory();
      await directory.create(recursive: true);
      path =
          '${directory.path}/pronunciation-recording-${DateTime.now().microsecondsSinceEpoch}.wav';
      await File(path).writeAsBytes(audio.toWav(), flush: true);
      if (!mounted || _resourcesReleased) {
        await _deleteTemporaryPath(path);
        return;
      }
      setState(() {
        _recordingActive = false;
        _finishingRecording = false;
        _recording = audio;
        _recordingWaveform = audio.waveform;
        _recordingPath = path;
        _result = null;
        _message = reachedLimit ? '已达到 60 秒上限，录音已停止。' : null;
      });
      _takeCreatedAt = DateTime.now();
      _readAloudAttemptId = newReadAloudAttemptId();
      _recordReadAloud();
      if (widget.episodeId != null) {
        await _saveTake();
        if (mounted && !_resourcesReleased) await _score();
      }
    } catch (_) {
      if (path != null) await _deleteTemporaryPath(path);
      if (!mounted || _resourcesReleased) return;
      setState(() {
        _recordingActive = false;
        _finishingRecording = false;
        _message = '保存临时录音失败，请重试。';
      });
    }
  }

  void _recordReadAloud() {
    if (widget.episodeId == null && !widget.readingPractice) return;
    final String? id = _readAloudAttemptId;
    final DateTime? at = _takeCreatedAt;
    final int? duration = _recording?.durationMs;
    if (id == null || at == null || duration == null) return;
    unawaited(
      ref.read(readAloudReportProvider.notifier)
          .record(id: id, at: at, durationMs: duration,
              weakWords: _result?.weakWords ?? const {})
          .catchError((Object _) {}),
    );
  }

  Future<void> _saveTake() async {
    final String? episode = widget.episodeId;
    final String? path = _recordingPath;
    if (episode == null || path == null) return;
    final String lineId = '${widget.target.startMs}-${widget.target.endMs}';
    try {
      await DubSessionStore.instance.saveTake(DubTake(
        episodeId: episode,
        lineId: lineId,
        startMs: widget.target.startMs, endMs: widget.target.endMs,
        english: widget.target.text, userWavPath: path,
        createdAt: _takeCreatedAt ??= DateTime.now(),
        scorePercent: (_result?.suggestedScore ?? _result?.accuracy)?.round(),
        professionalScore: _highPrecisionMode && _result != null,
      ));
      ref.read(learningActivityProvider.notifier).recordShadowAttempt(
            sentenceKey: '$episode|$lineId',
          );
      if (mounted && !_resourcesReleased) setState(() => _message = '录音已保存，可在字幕句子中回听');
    } catch (_) {
      if (mounted && !_resourcesReleased) setState(() => _message = '录音保存失败，可先在此回听并重试');
    }
  }

  Future<void> _playLocalFile(String? path) async {
    if (_resourcesReleased ||
        _recordingActive ||
        _finishingRecording ||
        path == null) {
      return;
    }
    try {
      setState(() {
        _playingPath = path;
        _previewPositionMs = 0;
      });
      await _previewPlayer.playLocalFile(path);
    } catch (_) {
      if (mounted && !_resourcesReleased) {
        setState(() => _message = '无法播放这段音频。');
      }
    }
  }

  Future<void> _score() async {
    if (!pronunciationScoringEnabled ||
        _assessing ||
        _result != null ||
        _recordingActive ||
        _finishingRecording ||
        _resourcesReleased ||
        _recording == null) {
      return;
    }
    final String? validationError = widget.target.validationError;
    if (validationError != null) {
      setState(() => _message = validationError);
      return;
    }
    final Pcm16MonoAudio audio = _recording!;
    final int attempt = ++_assessmentAttempt;
    setState(() {
      _assessing = true;
      _message = null;
      _result = null;
    });
    try {
      PronunciationAssessmentResult? result;
      Object? cloudError;
      // Primary path: ECS /api/pronunciation/evaluate (server-side SOE keys).
      try {
        final Map<String, dynamic> response = await ref
            .read(acquireApiClientProvider)
            .evaluateRecording(widget.target.text, base64Encode(audio.bytes))
            .timeout(const Duration(seconds: 45));
        result = PronunciationAssessmentResult.tryParse(response);
        if (result == null) {
          cloudError = StateError('评测服务返回无法解析的结果');
        }
      } catch (error) {
        cloudError = error;
        debugPrint('Pronunciation cloud score failed: $error');
      }
      if (!mounted || _resourcesReleased || attempt != _assessmentAttempt) return;

      // Optional fallback: on-device Tencent keys from settings (dev / BYOK).
      if (result == null) {
        PronunciationCredentials credentials = const PronunciationCredentials();
        try {
          credentials = await ref
              .read(pronunciationCredentialsProvider.future)
              .timeout(const Duration(seconds: 5));
        } catch (_) {}
        if (!mounted || _resourcesReleased || attempt != _assessmentAttempt) {
          return;
        }
        if (credentials.isComplete) {
          result = await ref
              .read(tencentPronunciationServiceProvider)
              .evaluate(
                credentials: credentials,
                target: widget.target,
                audio: audio,
                onCancelAvailable: _registerAssessmentCancel,
              )
              .timeout(const Duration(seconds: 20));
        } else {
          throw PronunciationAssessmentException(
            _learnerFacingCloudError(cloudError),
          );
        }
      }
      final PronunciationAssessmentResult scored = result;
      _cancelAssessment = null;
      if (!mounted || _resourcesReleased || attempt != _assessmentAttempt) {
        return;
      }
      setState(() {
        _result = scored;
        _assessing = false;
      });
      _recordReadAloud();
      widget.onResult?.call(scored);
      await _saveTake();
    } on TimeoutException {
      final Future<void> Function()? cancel = _cancelAssessment;
      _cancelAssessment = null;
      if (cancel != null) unawaited(cancel().catchError((Object _) {}));
      if (mounted && !_resourcesReleased && attempt == _assessmentAttempt) {
        setState(() {
          _assessing = false;
          _message = '评分超时，录音已保留，可回放或重试评分。';
        });
      }
    } on PronunciationAssessmentException catch (error) {
      _cancelAssessment = null;
      if (!mounted || _resourcesReleased || attempt != _assessmentAttempt) {
        return;
      }
      setState(() {
        _assessing = false;
        _message = error.message;
      });
    } catch (_) {
      _cancelAssessment = null;
      if (!mounted || _resourcesReleased || attempt != _assessmentAttempt) {
        return;
      }
      setState(() {
        _assessing = false;
        _message = '评分失败，请稍后重试。';
      });
    }
  }

  String _learnerFacingCloudError(Object? error) {
    final String raw = '$error';
    if (raw.contains('401') ||
        raw.toLowerCase().contains('not authenticated') ||
        raw.contains('未登录') ||
        raw.contains('Unauthorized')) {
      return '请先登录后再评分';
    }
    if (raw.contains('429') || raw.contains('太频繁')) {
      return '评分太频繁，请稍后再试';
    }
    if (raw.contains('尚未配置') || raw.contains('503')) {
      return '评测服务暂未开通，请稍后再试或联系管理员';
    }
    if (raw.contains('Timeout') || raw.contains('超时')) {
      return '评分超时，请稍后重试';
    }
    return '评测暂时不可用，请稍后重试';
  }

  Future<void> _deleteRecordingFile() async {
    final String? path = _recordingPath;
    _recordingPath = null;
    if (path == null) return;
    await _deleteTemporaryPath(path);
  }

  Future<void> _deleteTemporaryPath(String path) async {
    try {
      final File file = File(path);
      if (file.existsSync()) await file.delete();
    } catch (_) {
      debugPrint('Pronunciation temporary audio cleanup failed.');
    }
  }

  Future<void> _runCleanup(Future<void> Function() cleanup) async {
    try {
      await cleanup();
    } catch (_) {
      debugPrint('Pronunciation session cleanup failed.');
    }
  }

  Future<void> _releaseResources({required bool clearTemporaryFiles}) {
    return _releaseFuture ??= _releaseResourcesNow(
      clearTemporaryFiles: clearTemporaryFiles,
    );
  }

  Future<void> _releaseResourcesNow({required bool clearTemporaryFiles}) async {
    if (_releasing) return;
    _releasing = true;
    _resourcesReleased = true;
    _assessmentAttempt++;
    await _previewSubscription?.cancel();
    _recordingLimitTimer?.cancel();
    _recordingRefreshTimer?.cancel();
    await _recordingSubscription?.cancel();
    _recordingSubscription = null;
    _recordingBuffer.fillRange(0, _recordingBytesWritten, 0);
    _recordingBytesWritten = 0;
    if (_recordingActive) {
      try {
        await _microphone.cancel();
      } catch (_) {}
    }
    _recordingActive = false;
    final Future<void> Function()? cancelAssessment = _cancelAssessment;
    _cancelAssessment = null;
    if (cancelAssessment != null) {
      try {
        await cancelAssessment();
      } catch (_) {}
    }
    final Future<void> Function()? cancelExtraction = _cancelExtraction;
    _cancelExtraction = null;
    if (cancelExtraction != null) {
      try {
        await cancelExtraction();
      } catch (_) {}
    }
    try {
      await _previewPlayer.stop();
      await _previewPlayer.dispose();
    } catch (_) {}
    try {
      await _microphone.dispose();
    } catch (_) {}
    if (clearTemporaryFiles) {
      final PronunciationAudioSegment? reference = _reference;
      _reference = null;
      if (reference != null) {
        await _deleteTemporaryPath(reference.path);
      }
      await _deleteRecordingFile();
    }
    if (mounted && !_closing) {
      setState(() {
        _recording = null;
        _result = null;
        _assessing = false;
        _recordingActive = false;
        _loadingReference = false;
        _message = '应用进入后台，录音与临时音频已清理。请关闭后重新打开此评测窗口。';
      });
    }
  }

  Pcm16MonoAudio? get _liveRecording {
    if (_recordingBytesWritten < 2) return null;
    final int audioLength = _recordingBytesWritten & ~1;
    return Pcm16MonoAudio(
      bytes: Uint8List.sublistView(_recordingBuffer, 0, audioLength),
      sampleRate: Pcm16MonoAudio.expectedSampleRate,
    ).trimLeadingSilence();
  }

  KeyEventResult _handleRecordingShortcut(FocusNode _, KeyEvent event) {
    if (event.logicalKey != LogicalKeyboardKey.space ||
        HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isAltPressed ||
        HardwareKeyboard.instance.isMetaPressed ||
        HardwareKeyboard.instance.isShiftPressed) {
      return KeyEventResult.ignored;
    }
    // Consume key-up and repeat too, so focused buttons cannot activate an
    // unrelated action and holding Space never toggles recording repeatedly.
    if (event is KeyDownEvent &&
        !_resourcesReleased &&
        !_closing &&
        !_assessing &&
        !_finishingRecording) {
      unawaited(_recordingActive ? _stopRecording() : _startRecording());
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final bool compact = MediaQuery.sizeOf(context).width < 600;
  final EdgeInsets sheetPadding = EdgeInsets.fromLTRB(
      compact ? 16 : 24,
      0,
      compact ? 16 : 24,
      24 + MediaQuery.viewPaddingOf(context).bottom,
    );
    return PopScope<void>(
      onPopInvokedWithResult: (bool didPop, Object? _) {
        if (didPop) {
          _closing = true;
          unawaited(_releaseResources(clearTemporaryFiles: true));
        }
      },
      child: Focus(
        autofocus: true,
        skipTraversal: true,
        onKeyEvent: _handleRecordingShortcut,
        child: Dialog.fullscreen(
          key: const ValueKey<String>('pronunciation-assessment-dialog'),
          backgroundColor: Colors.transparent,
          child: ClipRect(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
              child: ColoredBox(
                color: AppDesignTokens.isDark
                    ? const Color(0xB3080A0E)
                    : const Color(0x99000000),
                child: SafeArea(
                  child: Column(
                    children: <Widget>[
                      const Spacer(),
                      Flexible(
                        child: Padding(
                          padding: sheetPadding,
                          child: Material(
                            color: AppDesignTokens.appWhite,
                            elevation: 12,
                            shadowColor: Colors.black45,
                            borderRadius: BorderRadius.circular(24),
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.fromLTRB(20, 16, 12, 20),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  _buildHeader(context),
                                  const SizedBox(height: 12),
                                  _buildReferenceBox(),
                                  if (pronunciationScoringEnabled) ...<Widget>[
                                    const SizedBox(height: 14),
                                    _buildScoringModeToggle(),
                                  ],
                                  const SizedBox(height: 16),
                                  _buildPrimaryActions(),
                                  if (_message != null) ...<Widget>[
                                    const SizedBox(height: 12),
                                    Text(
                                      _message!,
                                      key: const ValueKey<String>(
                                        'pronunciation-message',
                                      ),
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: AppDesignTokens.dangerText,
                                        height: 1.45,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ],
                                  if (pronunciationScoringEnabled &&
                                      _result != null) ...<Widget>[
                                    const SizedBox(height: 20),
                                    _buildResult(_result!),
                                  ],
                                  const SizedBox(height: 8),
                                  _buildWaveformExpansion(compact),
                                  if (!compact) ...<Widget>[
                                    const SizedBox(height: 6),
                                    Text(
                                      '空格键：开始 / 停止录音',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: AppDesignTokens.textSecondary,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                  const SizedBox(height: 8),
                                  Text(
                                    pronunciationScoringEnabled
                                        ? '录音在本地处理；评分经爱快英语服务器完成，无需填写密钥。'
                                        : '录音与波形仅在本机处理，可反复录制并与原声对照。',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: AppDesignTokens.textSecondary,
                                      fontSize: 11,
                                      height: 1.5,
                                    ),
                                  ),
                                ],
                              ),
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
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) => Row(
    children: <Widget>[
      Expanded(
        child: Text(
          '跟读发音打分',
          style: TextStyle(
            color: AppDesignTokens.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      IconButton(
        key: const ValueKey<String>('pronunciation-dialog-close'),
        tooltip: '关闭',
        onPressed: () => Navigator.of(context).pop(),
        icon: Icon(Icons.close_rounded, color: AppDesignTokens.textSecondary),
      ),
    ],
  );

  Widget _buildReferenceBox() => Container(
    width: double.infinity,
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
    decoration: BoxDecoration(
      color: AppDesignTokens.purpleLight,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          '参考文本',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: AppDesignTokens.textSecondary,
          ),
        ),
        const SizedBox(height: 8),
        SelectableText(
          widget.target.text,
          key: const ValueKey<String>('pronunciation-frozen-text'),
          style: TextStyle(
            fontSize: 20,
            height: 1.4,
            fontWeight: FontWeight.w700,
            color: AppDesignTokens.textPrimary,
          ),
        ),
        if (widget.target.hasVideoClip) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            '视频时间段 ${_formatVideoPosition(widget.target.startMs)} – ${_formatVideoPosition(widget.target.endMs)}',
            style: TextStyle(
              fontSize: 11,
              color: AppDesignTokens.textSecondary,
            ),
          ),
        ],
      ],
    ),
  );

  Widget _buildScoringModeToggle() => DecoratedBox(
    decoration: BoxDecoration(
      color: AppDesignTokens.softGray,
      borderRadius: BorderRadius.circular(24),
    ),
    child: Padding(
      padding: const EdgeInsets.all(4),
      child: Row(
        children: <Widget>[
          Expanded(
            child: _ModeChip(
              label: '标准（免费）',
              selected: !_highPrecisionMode,
              onTap: _assessing || _recordingActive
                  ? null
                  : () => setState(() => _highPrecisionMode = false),
            ),
          ),
          Expanded(
            child: _ModeChip(
              label: '专业（高精）',
              selected: _highPrecisionMode,
              onTap: _assessing || _recordingActive
                  ? null
                  : () => setState(() => _highPrecisionMode = true),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _buildPrimaryActions() {
    final bool canRecord = !_resourcesReleased &&
        !_finishingRecording &&
        !_assessing &&
        !_recordingActive;
    final bool canStop = _recordingActive && !_finishingRecording;
    final bool canScore = pronunciationScoringEnabled &&
        _recording != null &&
        _result == null &&
        !_recordingActive &&
        !_finishingRecording &&
        !_assessing &&
        !_resourcesReleased;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (canStop)
          _GradientShadowingButton(
            key: const ValueKey<String>('pronunciation-record-stop'),
            label: '停止录音',
            icon: Icons.stop_rounded,
            onPressed: () => unawaited(_stopRecording()),
          )
        else if (canScore)
          _GradientShadowingButton(
            key: const ValueKey<String>('pronunciation-score-button'),
            label: _assessing ? '正在评分…' : '获取评分',
            icon: _assessing ? null : Icons.fact_check_outlined,
            loading: _assessing,
            onPressed: canScore ? () => unawaited(_score()) : null,
          )
        else
          _GradientShadowingButton(
            key: const ValueKey<String>('pronunciation-record-start'),
            label: _recording == null ? '开始录音跟读' : '重新录制',
            icon: _recording == null ? Icons.mic_rounded : Icons.replay_rounded,
            onPressed:
                canRecord ? () => unawaited(_startRecording()) : null,
          ),
        if (_recordingPath != null && !_recordingActive) ...<Widget>[
          const SizedBox(height: 10),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: <Widget>[
              if (widget.target.videoSource.isNotEmpty)
                TextButton.icon(
                  key: const ValueKey<String>('pronunciation-reference-play'),
                  onPressed:
                      _reference?.path == null ||
                          _resourcesReleased ||
                          _recordingActive
                      ? null
                      : () => unawaited(_playLocalFile(_reference!.path)),
                  icon: const Icon(Icons.volume_up_outlined, size: 18),
                  label: const Text('听原声'),
                ),
              TextButton.icon(
                key: const ValueKey<String>('pronunciation-recording-play'),
                onPressed: _recordingPath == null || _recordingActive
                    ? null
                    : () => unawaited(_playLocalFile(_recordingPath)),
                icon: const Icon(Icons.graphic_eq, size: 18),
                label: const Text('回放录音'),
              ),
              if (_finishingRecording)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildWaveformExpansion(bool compact) {
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      initiallyExpanded: _waveformExpanded,
      onExpansionChanged: (bool open) =>
          setState(() => _waveformExpanded = open),
      title: Text(
        '波形对照（可选）',
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: AppDesignTokens.textSecondary,
        ),
      ),
      children: <Widget>[
        _buildComparison(compact),
      ],
    );
  }

  Widget _buildComparison(bool compact) {
    final Pcm16MonoAudio? own = _recordingActive ? _liveRecording : _recording;
    final int referenceMs = _reference?.audio.durationMs ?? 0;
    final int ownMs = own?.durationMs ?? 0;
    final int timelineMs = max(1000, max(referenceMs, ownMs));
    final List<double> ownWaveform = _recordingActive
        ? (own?.waveform ?? const <double>[])
        : _recordingWaveform;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Wrap(
          alignment: WrapAlignment.center,
          spacing: compact ? 16 : 40,
          runSpacing: 8,
          children: <Widget>[
            if (widget.target.videoSource.isNotEmpty) _buildLegend(
              label: '视频原声',
              color: _originalColor,
              audio: _reference?.audio,
              playKey: 'pronunciation-reference-play-wave',
              path: _reference?.path,
            ),
            _buildLegend(
              label: '我的录音',
              color: _ownColor,
              audio: own,
              playKey: 'pronunciation-recording-play-wave',
              path: _recordingPath,
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (_loadingReference) const LinearProgressIndicator(minHeight: 2),
        RepaintBoundary(
          child: SizedBox(
            key: const ValueKey<String>('pronunciation-overlaid-waveforms'),
            height: compact ? 180 : 240,
            child: CustomPaint(
              painter: _ComparisonWaveformPainter(
                reference: _referenceWaveform,
                own: ownWaveform,
                referenceMs: referenceMs,
                ownMs: ownMs,
                timelineMs: timelineMs,
                positionMs: _playingPath == null ? null : _previewPositionMs,
                playingOwn:
                    _playingPath != null && _playingPath == _recordingPath,
              ),
              child: ownMs == 0
                  ? Align(
                      alignment: Alignment.bottomCenter,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: Text(
                          _recordingActive
                              ? '正在聆听，开口后显示波形…'
                              : '点击开始录音，将你的声音叠在原声上',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Color(0xFFD6E3EC),
                            fontSize: 13,
                          ),
                        ),
                      ),
                    )
                  : null,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            const Text(
              '0 秒 · 声音起点',
              style: TextStyle(color: Color(0xFFD6E3EC), fontSize: 11),
            ),
            Text(
              _formatDuration(timelineMs),
              style: const TextStyle(color: Color(0xFFD6E3EC), fontSize: 11),
            ),
          ],
        ),
        const SizedBox(height: 16),
        const Text(
          '已自动对齐声音起点 · 保留真实语速与句中停顿',
          textAlign: TextAlign.center,
          style: TextStyle(color: Color(0xFFE4EDF3), fontSize: 12),
        ),
        const SizedBox(height: 6),
        const Text(
          pronunciationScoringEnabled
              ? '叠加波形对照节奏与停顿；发音评分依据字幕和标准读音。'
              : '叠加波形对照节奏与停顿，可分别回放原声和你的录音。',
          textAlign: TextAlign.center,
          style: TextStyle(color: Color(0xFFD6E3EC), fontSize: 12, height: 1.5),
        ),
        if (_referenceError != null) ...<Widget>[
          const SizedBox(height: 10),
          Text(
            _referenceError!,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFFFFCF99), fontSize: 12),
          ),
        ],
      ],
    );
  }

  Widget _buildLegend({
    required String label,
    required Color color,
    required Pcm16MonoAudio? audio,
    required String playKey,
    required String? path,
  }) => Row(
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[
      Container(width: 16, height: 3, color: color),
      const SizedBox(width: 8),
      Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
      const SizedBox(width: 8),
      if (audio != null && audio.bytes.isNotEmpty)
        Text(
          _formatDuration(audio.durationMs),
          style: const TextStyle(color: Color(0xFFD6E3EC), fontSize: 12),
        ),
      IconButton(
        key: ValueKey<String>(playKey),
        tooltip: '播放$label',
        color: color,
        onPressed:
            path == null ||
                _resourcesReleased ||
                _recordingActive ||
                _finishingRecording
            ? null
            : () => unawaited(_playLocalFile(path)),
        icon: const Icon(Icons.play_arrow_rounded),
      ),
    ],
  );

  Widget _buildResult(PronunciationAssessmentResult result) {
    final int? matchScore =
        result.scoreForReference(widget.target.text) ?? result.suggestedScore?.round();
    final String heard = result.learnerTranscript();
    final String? summary = result.shadowingMatchSummary();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            ShadowingScoreRing(score: matchScore),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  if (summary != null)
                    Text(
                      summary,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        height: 1.4,
                        color: AppDesignTokens.textPrimary,
                      ),
                    ),
                  if (heard.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 8),
                    Text(
                      '你读到的: $heard',
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.35,
                        color: AppDesignTokens.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
        if (result.words.isNotEmpty) ...<Widget>[
          const SizedBox(height: 16),
          Semantics(
            label: '逐词结果',
            child: ShadowingWordChips(words: result.words),
          ),
        ],
        const SizedBox(height: 8),
        PronunciationPhoneDetails(result: result),
        if (_result != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              '已评分',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: AppDesignTokens.textSecondary,
              ),
            ),
          ),
      ],
    );
  }
}

class _ModeChip extends StatelessWidget {
  const _ModeChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppDesignTokens.appWhite : Colors.transparent,
      borderRadius: BorderRadius.circular(20),
      elevation: selected ? 1 : 0,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: selected
                  ? AppDesignTokens.textPrimary
                  : AppDesignTokens.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _GradientShadowingButton extends StatelessWidget {
  const _GradientShadowingButton({
    required this.label,
    this.icon,
    this.onPressed,
    this.loading = false,
    super.key,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final bool enabled = onPressed != null;
    return Opacity(
      opacity: enabled ? 1 : 0.55,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: <Color>[
              AppDesignTokens.isDark
                  ? const Color(0xFF6B5CE7)
                  : const Color(0xFF7C5CFF),
              AppDesignTokens.isDark
                  ? const Color(0xFFC44FD4)
                  : const Color(0xFFE879F9),
            ],
          ),
          borderRadius: BorderRadius.circular(28),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(28),
            onTap: onPressed,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 20),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  if (loading)
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  else if (icon != null) ...<Widget>[
                    Icon(icon, color: AppDesignTokens.onAccent, size: 20),
                    const SizedBox(width: 8),
                  ],
                  Text(
                    label,
                    style: const TextStyle(
                      color: AppDesignTokens.onAccent,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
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
}

class _ComparisonWaveformPainter extends CustomPainter {
  const _ComparisonWaveformPainter({
    required this.reference,
    required this.own,
    required this.referenceMs,
    required this.ownMs,
    required this.timelineMs,
    required this.positionMs,
    required this.playingOwn,
  });

  final List<double> reference;
  final List<double> own;
  final int referenceMs;
  final int ownMs;
  final int timelineMs;
  final int? positionMs;
  final bool playingOwn;

  @override
  void paint(Canvas canvas, Size size) {
    final double center = size.height / 2;
    canvas.drawLine(
      Offset(0, center),
      Offset(size.width, center),
      Paint()
        ..color = const Color(0x38D6E3EC)
        ..strokeWidth = 1,
    );
    void drawWave(
      List<double> samples,
      int durationMs,
      Color color, {
      required bool foreground,
    }) {
      if (samples.isEmpty || durationMs == 0) return;
      final double width = size.width * (durationMs / timelineMs).clamp(0, 1);
      // Every bar contains measured energy. Aggregate only when the viewport
      // is narrow; the shared horizontal scale always remains actual seconds.
      final int count = min(samples.length, max(1, (width / 4).floor()));
      final double stride = samples.length / count;
      final double peak = max(0.01, samples.reduce(max));
      final Paint bars = Paint()
        ..color = color.withValues(alpha: foreground ? 0.95 : 0.72)
        ..strokeWidth = min(foreground ? 1.6 : 3.0, width / count * 0.72)
        ..strokeCap = StrokeCap.round;
      for (int i = 0; i < count; i++) {
        final int start = (i * stride).floor();
        final int end = min(samples.length, ((i + 1) * stride).ceil());
        double amplitude = 0;
        for (int j = start; j < end; j++) {
          amplitude = max(amplitude, samples[j]);
        }
        final double height =
            (amplitude / peak).clamp(0, 1) * size.height * 0.35;
        if (height < 0.8) continue;
        final double x = width * (i + 0.5) / count;
        canvas.drawLine(
          Offset(x, center - height),
          Offset(x, center + height),
          bars,
        );
      }
    }

    drawWave(
      reference,
      referenceMs,
      const Color(0xFF93E7FF),
      foreground: false,
    );
    drawWave(own, ownMs, const Color(0xFFFFB878), foreground: true);
    if (positionMs != null) {
      final int activeMs = playingOwn ? ownMs : referenceMs;
      final double x = size.width * positionMs!.clamp(0, activeMs) / timelineMs;
      final Color color = playingOwn
          ? const Color(0xFFFFB878)
          : const Color(0xFF93E7FF);
      canvas
        ..drawLine(
          Offset(x, 8),
          Offset(x, size.height - 8),
          Paint()
            ..color = color
            ..strokeWidth = 1.5,
        )
        ..drawCircle(Offset(x, 8), 3, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(covariant _ComparisonWaveformPainter oldDelegate) =>
      reference != oldDelegate.reference ||
      own != oldDelegate.own ||
      referenceMs != oldDelegate.referenceMs ||
      ownMs != oldDelegate.ownMs ||
      timelineMs != oldDelegate.timelineMs ||
      positionMs != oldDelegate.positionMs ||
      playingOwn != oldDelegate.playingOwn;
}

String _formatDuration(int milliseconds) {
  return '${(max(0, milliseconds) / 1000).toStringAsFixed(2)} 秒';
}

String _formatVideoPosition(int milliseconds) {
  final int bounded = milliseconds.clamp(0, 999999999);
  final int minutes = bounded ~/ 60000;
  final int seconds = bounded ~/ 1000 % 60;
  final int fraction = bounded % 1000;
  return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}.${fraction.toString().padLeft(3, '0')}';
}
