import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../../../ai_tutor/presentation/companion_course_chrome.dart';
import '../../../learn_loop/data/learn_loop_client.dart';
import '../../../shared/presentation/pad/app_design_tokens.dart';

/// Collect a free-expression utterance for 拍照识物 (text and/or hold-to-talk).
Future<String?> showPhotoExpressSheet(
  BuildContext context, {
  required LearnLoopClient loop,
  required List<String> focusWords,
  bool chineseTeacher = true,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppDesignTokens.appWhite,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (BuildContext ctx) {
      return _PhotoExpressSheetBody(
        loop: loop,
        focusWords: focusWords,
        chineseTeacher: chineseTeacher,
      );
    },
  );
}

class _PhotoExpressSheetBody extends StatefulWidget {
  const _PhotoExpressSheetBody({
    required this.loop,
    required this.focusWords,
    required this.chineseTeacher,
  });

  final LearnLoopClient loop;
  final List<String> focusWords;
  final bool chineseTeacher;

  @override
  State<_PhotoExpressSheetBody> createState() => _PhotoExpressSheetBodyState();
}

class _PhotoExpressSheetBodyState extends State<_PhotoExpressSheetBody> {
  final TextEditingController _controller = TextEditingController();
  final AudioRecorder _recorder = AudioRecorder();
  bool _recording = false;
  bool _busyAsr = false;
  String? _recordingPath;

  @override
  void dispose() {
    _controller.dispose();
    unawaited(_recorder.dispose());
    super.dispose();
  }

  String get _hint {
    final String focus = widget.focusWords.take(4).join(', ');
    if (widget.chineseTeacher) {
      return focus.isEmpty
          ? '试着用英语说说眼前的东西；说得不地道没关系。不会的词直接用中文也行。'
          : '试着用英语说说：$focus。说得不地道没关系；不会的词用中文代替也行。';
    }
    return focus.isEmpty
        ? 'Try English about the photo. Awkward is fine; use Chinese if stuck.'
        : 'Try English about: $focus. Awkward is fine; Chinese is OK for gaps.';
  }

  Future<void> _holdStart() async {
    if (_busyAsr || _recording) {
      return;
    }
    if (!await _recorder.hasPermission()) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.chineseTeacher ? '需要麦克风权限才能语音输入' : 'Microphone permission needed',
          ),
          backgroundColor: CompanionCourseTokens.cardSolid,
        ),
      );
      return;
    }
    final Directory dir = await getTemporaryDirectory();
    final String path =
        '${dir.path}/photo-express-${DateTime.now().millisecondsSinceEpoch}.m4a';
    await _recorder.start(
      const RecordConfig(encoder: AudioEncoder.aacLc),
      path: path,
    );
    if (!mounted) {
      return;
    }
    setState(() {
      _recording = true;
      _recordingPath = path;
    });
  }

  Future<void> _holdEnd() async {
    if (!_recording) {
      return;
    }
    final String? recorded = await _recorder.stop();
    final String filePath = (recorded ?? _recordingPath ?? '').trim();
    setState(() {
      _recording = false;
      _recordingPath = null;
    });
    if (filePath.isEmpty || !File(filePath).existsSync()) {
      return;
    }
    final List<int> bytes = await File(filePath).readAsBytes();
    if (bytes.length < 256) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.chineseTeacher ? '录音太短，按住多说一会儿' : 'Too short — hold a bit longer',
          ),
          backgroundColor: CompanionCourseTokens.cardSolid,
        ),
      );
      return;
    }
    setState(() => _busyAsr = true);
    try {
      final Map<String, dynamic> asr = await widget.loop.transcribeTutorVoice(
        bytes: bytes,
        filename: 'photo-express.m4a',
      );
      final String text = '${asr['text'] ?? ''}'.trim();
      if (!mounted) {
        return;
      }
      if (text.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              widget.chineseTeacher
                  ? '没听清，请再说一次或改用打字'
                  : 'Could not hear you — try again or type',
            ),
            backgroundColor: CompanionCourseTokens.cardSolid,
          ),
        );
        return;
      }
      final String merged = _controller.text.trim().isEmpty
          ? text
          : '${_controller.text.trim()} $text';
      setState(() => _controller.text = merged);
    } catch (_) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.chineseTeacher
                ? '语音识别暂不可用，可改用打字'
                : 'Voice recognition unavailable — please type',
          ),
          backgroundColor: CompanionCourseTokens.cardSolid,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _busyAsr = false);
      }
    }
  }

  void _submit() {
    final String text = _controller.text.trim();
    if (text.isEmpty) {
      return;
    }
    Navigator.of(context).pop(text);
  }

  @override
  Widget build(BuildContext context) {
    final EdgeInsets pad = MediaQuery.viewInsetsOf(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 12, 16, 16 + pad.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: AppDesignTokens.borderGray,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            widget.chineseTeacher ? '用自己的话说' : 'Say it your way',
            style: TextStyle(
              color: AppDesignTokens.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _hint,
            style: TextStyle(
              color: AppDesignTokens.textSecondary,
              fontSize: 13,
              height: 1.4,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            minLines: 3,
            maxLines: 5,
            autofocus: true,
            style: TextStyle(
              color: AppDesignTokens.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
            decoration: InputDecoration(
              filled: true,
              fillColor: AppDesignTokens.softWhite,
              hintText: widget.chineseTeacher
                  ? '例如：This is a cat，它很可爱…'
                  : 'e.g. This is a cat, 它很可爱…',
              hintStyle: TextStyle(
                color: AppDesignTokens.textSecondary.withValues(alpha: 0.7),
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: AppDesignTokens.borderGray),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: AppDesignTokens.borderGray),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: CompanionCourseTokens.cyan),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Expanded(
                child: Listener(
                  onPointerDown: (_) => unawaited(_holdStart()),
                  onPointerUp: (_) => unawaited(_holdEnd()),
                  onPointerCancel: (_) => unawaited(_holdEnd()),
                  child: Container(
                    height: 48,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: _recording
                          ? CompanionCourseTokens.mintCta
                          : CompanionCourseTokens.pill,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: CompanionCourseTokens.cyan.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Text(
                      _busyAsr
                          ? (widget.chineseTeacher ? '识别中…' : 'Listening…')
                          : (_recording
                              ? (widget.chineseTeacher ? '松开结束' : 'Release')
                              : (widget.chineseTeacher
                                  ? '按住说话'
                                  : 'Hold to talk')),
                      style: TextStyle(
                        color: _recording
                            ? const Color(0xFF102010)
                            : CompanionCourseTokens.cyan,
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: CompanionLimeButton(
                  label: widget.chineseTeacher ? '交给老师改' : 'Ask teacher',
                  dense: true,
                  onPressed: _busyAsr ? null : _submit,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
