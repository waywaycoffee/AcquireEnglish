import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../../ai_tutor/domain/tutor_focus_material.dart';
import '../../ai_tutor/domain/tutor_reply_audio.dart';
import '../../ai_tutor/presentation/companion_course_chrome.dart';
import '../../authentication/presentation/auth_session.dart';
import '../../digital_human/data/digital_human_catalog.dart';
import '../../digital_human/domain/coach_animation_timeline.dart';
import '../../digital_human/domain/coach_explain_style.dart';
import '../../digital_human/presentation/coach_explain_style_provider.dart';
import '../../digital_human/presentation/widgets/companion_dh_face.dart';
import '../../learn_loop/data/learn_loop_client.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../domain/tap_picture_book.dart';
import 'widgets/tap_page_image.dart';

class _Turn {
  const _Turn({required this.role, required this.text});

  final String role;
  final String text;
}

/// Picture-book companion: the page stays on screen, a square teacher
/// window can be dragged off the sentence, and chat sits in a bottom dock.
class TapbookCompanionScreen extends ConsumerStatefulWidget {
  const TapbookCompanionScreen({
    required this.book,
    required this.initialPageIndex,
    this.materialType = 'tapbook',
    super.key,
  });

  final String materialType;
  final TapPictureBookMedia book;
  final int initialPageIndex;

  @override
  ConsumerState<TapbookCompanionScreen> createState() =>
      _TapbookCompanionScreenState();
}

class _TapbookCompanionScreenState extends ConsumerState<TapbookCompanionScreen> {
  static const double _window = 132;

  late int _pageIndex;
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final FocusNode _focus = FocusNode();
  final TutorReplyAudio _audio = TutorReplyAudio();
  final AudioRecorder _recorder = AudioRecorder();
  StreamSubscription<bool>? _playingSub;

  final List<_Turn> _turns = <_Turn>[];
  String? _sessionId;
  bool _busy = false;
  bool _speaking = false;
  bool _holding = false;
  bool _recording = false;
  String? _recordingPath;
  double? _windowLeft;
  double? _windowTop;

  @override
  void initState() {
    super.initState();
    final int last = widget.book.pages.length - 1;
    _pageIndex = widget.initialPageIndex.clamp(0, last < 0 ? 0 : last);
    _turns.add(_Turn(role: 'assistant', text: _greeting()));
    _playingSub = _audio.playing.listen((bool on) {
      if (mounted && _speaking != on) setState(() => _speaking = on);
    });
  }

  @override
  void dispose() {
    _playingSub?.cancel();
    unawaited(_audio.dispose());
    unawaited(_recorder.dispose());
    _input.dispose();
    _scroll.dispose();
    _focus.dispose();
    super.dispose();
  }

  TapPicturePage? get _page {
    if (widget.book.pages.isEmpty) return null;
    return widget.book.pages[_pageIndex.clamp(0, widget.book.pages.length - 1)];
  }

  String _greeting() {
    final TapPicturePage? page = _page;
    final String line = (page?.enText ?? '').trim();
    if (line.isEmpty) return '这一页没有英文。看图就行，想问什么直接说。';
    final String clip = line.length > 80 ? '${line.substring(0, 80)}…' : line;
    if (widget.materialType != 'tapbook') {
      return '想了解哪个词，或者哪句话？也可以说说你的理解。';
    }
    return '看这一页就行。这句话是：$clip\n想问插画、句子或者哪个词，直接说。';
  }

  void _goPage(int delta) {
    if (widget.book.pages.isEmpty || _busy) return;
    final int next = (_pageIndex + delta).clamp(0, widget.book.pages.length - 1);
    if (next == _pageIndex) return;
    setState(() {
      _pageIndex = next;
      _turns.add(
        _Turn(role: 'assistant', text: '翻到第 ${next + 1} 页了。${_greeting()}'),
      );
    });
    _scrollToEnd();
  }

  LearnLoopClient _loop() {
    final LearningSettingsState settings = ref.read(learningSettingsProvider);
    return LearnLoopClient(
      apiBaseUrl: settings.resolvedCloudApiBaseUrl,
      authToken: ref.read(authSessionProvider).accessToken,
    );
  }

  String get _voiceStyle {
    final CoachExplainStyle style = ref.read(coachExplainStyleProvider);
    return style == CoachExplainStyle.enTeacher ? 'en_teacher' : 'cn_teacher';
  }

  Future<void> _send([String? preset]) async {
    final String text = (preset ?? _input.text).trim();
    if (text.isEmpty || _busy) return;
    if (!ref.read(authSessionProvider).isLoggedIn) {
      _toast('请先登录');
      return;
    }
    final TapPicturePage? page = _page;
    setState(() {
      _busy = true;
      _turns.add(_Turn(role: 'user', text: text));
    });
    _input.clear();
    _scrollToEnd();

    final List<Map<String, String>> history = _turns
        .where((_Turn t) => t.role == 'user' || t.role == 'assistant')
        .map(
          (_Turn t) => <String, String>{'role': t.role, 'content': t.text},
        )
        .toList(growable: false);
    final String en = (page?.enText ?? '').trim();
    final String zh = (page?.zhText ?? '').trim();
    final String passage = <String>[
      if (en.isNotEmpty) en,
      if (zh.isNotEmpty) zh,
    ].join('\n');
    try {
      final Map<String, dynamic> res = await _loop().askTutor(
        message: text,
        sessionId: _sessionId ?? '',
        materialId: widget.book.bookId,
        materialType: widget.materialType,
        history: history.length > 1
            ? history.sublist(0, history.length - 1)
            : const <Map<String, String>>[],
        contextExcerpt: en.length > 400 ? en.substring(0, 400) : en,
        contextPassage: passage.length > 1600
            ? passage.substring(0, 1600)
            : passage,
        timeSeconds: widget.materialType == 'tapbook' ? _pageIndex.toDouble() : null,
        tutorVoiceStyle: _voiceStyle,
      );
      final String sid = '${res['session_id'] ?? ''}'.trim();
      if (sid.isNotEmpty) _sessionId = sid;
      final String reply = '${res['reply'] ?? ''}'.trim();
      final String shown = reply.isEmpty ? '请稍后重试' : reply;
      if (!mounted) return;
      setState(() {
        _busy = false;
        _turns.add(_Turn(role: 'assistant', text: shown));
      });
      _scrollToEnd();
      if (reply.isNotEmpty) {
        final String base =
            ref.read(learningSettingsProvider).resolvedCloudApiBaseUrl;
        unawaited(
          _audio.playReply(
            audioBase64: '${res['audio_base64'] ?? ''}',
            audioUrl: '${res['audio_url'] ?? ''}',
            apiBase: base,
          ),
        );
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _turns.add(const _Turn(role: 'assistant', text: '请稍后重试'));
      });
      _scrollToEnd();
    }
  }

  Future<void> _holdStart() async {
    if (_busy || _recording) return;
    await _audio.stop();
    if (!await _recorder.hasPermission()) {
      _toast('需要麦克风权限才能语音对话');
      return;
    }
    final Directory dir = await getTemporaryDirectory();
    final String path =
        '${dir.path}/tapbook-ask-${DateTime.now().millisecondsSinceEpoch}.m4a';
    await _recorder.start(const RecordConfig(), path: path);
    if (!mounted) return;
    setState(() {
      _holding = true;
      _recording = true;
      _recordingPath = path;
    });
  }

  Future<void> _holdEnd() async {
    if (!_recording) {
      if (mounted) setState(() => _holding = false);
      return;
    }
    final String? recorded = await _recorder.stop();
    final String filePath = (recorded ?? _recordingPath ?? '').trim();
    if (mounted) {
      setState(() {
        _holding = false;
        _recording = false;
        _recordingPath = null;
        _busy = true;
      });
    }
    if (filePath.isEmpty) {
      if (mounted) setState(() => _busy = false);
      return;
    }
    try {
      final List<int> bytes = await File(filePath).readAsBytes();
      final Map<String, dynamic> asr =
          await _loop().transcribeTutorVoice(bytes: bytes);
      final String text = '${asr['text'] ?? ''}'.trim();
      if (!mounted) return;
      setState(() => _busy = false);
      if (text.isEmpty) {
        _toast('没听清，请靠近麦克风再说一次');
        return;
      }
      await _send(text);
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      _toast('请稍后重试');
    }
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  void _dragWindow(Offset delta, Size stage) {
    final double maxLeft = _clampHi(stage.width - _window - 8, 8, stage.width);
    final double maxTop = _clampHi(stage.height - _window - 36, 8, stage.height);
    final double left = (_windowLeft ?? (stage.width - _window - 12)) + delta.dx;
    final double top = (_windowTop ?? 12) + delta.dy;
    setState(() {
      _windowLeft = _clampHi(left, 8, maxLeft);
      _windowTop = _clampHi(top, 8, maxTop);
    });
  }

  double _clampHi(double value, double low, double high) {
    if (high < low) return low;
    return value.clamp(low, high);
  }

  @override
  Widget build(BuildContext context) {
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    final Color canvas =
        dark ? const Color(0xFF1A1240) : AppDesignTokens.softWhite;
    final Color dock =
        dark ? CompanionCourseTokens.cardSolid : AppDesignTokens.appWhite;
    final Color fg = dark ? CompanionCourseTokens.text : AppDesignTokens.textPrimary;
    final Color muted =
        dark ? CompanionCourseTokens.muted : AppDesignTokens.textSecondary;
    final TapPicturePage? page = _page;
    final DigitalHumanPersona persona =
        ref.watch(learningSettingsProvider).selectedDigitalHuman;
    final String name = tutorPersonaDisplayName(persona.id, persona.displayName);
    final media = MediaQuery.of(context);
    final available = media.size.height - media.viewInsets.bottom - media.padding.vertical;
    final double dockH = (available * .38).clamp(150.0, 340.0)
        .clamp(0.0, available.clamp(0.0, double.infinity));

    return Scaffold(
      backgroundColor: canvas,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Expanded(
              child: LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  final Size stage = Size(
                    constraints.maxWidth,
                    constraints.maxHeight,
                  );
                  final double maxLeft =
                      _clampHi(stage.width - _window - 8, 8, stage.width);
                  final double maxTop =
                      _clampHi(stage.height - _window - 36, 8, stage.height);
                  final double left = _clampHi(
                    _windowLeft ?? (stage.width - _window - 12),
                    8,
                    maxLeft,
                  );
                  final double top = _clampHi(_windowTop ??
                      (page?.imageUrl.isEmpty == true ? maxTop : 12), 8, maxTop);
                  return Stack(
                    children: <Widget>[
                      Positioned.fill(child: _PageArt(page: page)),
                      if (page?.imageUrl.isNotEmpty == true) Positioned(
                        left: 12,
                        right: 12,
                        bottom: 10,
                        child: _SentenceStrip(
                          en: page?.enText ?? '',
                          zh: page?.zhText ?? '',
                          fg: Colors.white,
                          muted: Colors.white.withValues(alpha: 0.82),
                        ),
                      ),
                      if (stage.height >= _window) Positioned(
                        left: left,
                        top: top,
                        child: GestureDetector(
                          onPanUpdate: (DragUpdateDetails details) {
                            _dragWindow(details.delta, stage);
                          },
                          child: _TeacherWindow(
                            persona: persona,
                            name: name,
                            speaking: _speaking,
                            thinking: _busy,
                            listening: _holding,
                          ),
                        ),
                      ),
                      Positioned(
                        left: 4,
                        top: 4,
                        child: IconButton(
                          tooltip: '返回学习内容',
                          onPressed: () => Navigator.of(context).maybePop(),
                          icon: const Icon(Icons.arrow_back_ios_new_rounded),
                          color: Colors.white,
                          style: IconButton.styleFrom(
                            backgroundColor: Colors.black.withValues(alpha: 0.45),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            SizedBox(
              height: dockH,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: dock,
                  border: Border(
                    top: BorderSide(color: AppDesignTokens.borderGray),
                  ),
                ),
                child: Column(
                  children: <Widget>[
                    if (widget.book.pages.length > 1) _PageBar(
                      index: _pageIndex,
                      total: widget.book.pages.length,
                      muted: muted,
                      onPrev: () => _goPage(-1),
                      onNext: () => _goPage(1),
                    ),
                    Expanded(child: _Messages(turns: _turns, scroll: _scroll, fg: fg)),
                    _Composer(
                      controller: _input,
                      focus: _focus,
                      busy: _busy,
                      holding: _holding,
                      fg: fg,
                      muted: muted,
                      fill: dark
                          ? CompanionCourseTokens.pill
                          : AppDesignTokens.softWhite,
                      onSend: _send,
                      onHoldStart: _holdStart,
                      onHoldEnd: _holdEnd,
                      onMicTap: () => _toast('按住麦克风说话'),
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

class _PageArt extends StatelessWidget {
  const _PageArt({required this.page});

  final TapPicturePage? page;

  @override
  Widget build(BuildContext context) {
    final String url = page?.imageUrl ?? '';
    if (url.isEmpty) {
      final String passage = [page?.enText, page?.zhText]
          .whereType<String>().where((line) => line.trim().isNotEmpty).join('\n');
      return SingleChildScrollView(
        key: ValueKey(page?.index),
        padding: const EdgeInsets.fromLTRB(24, 64, 24, 44),
        child: SelectableText(
          passage.isEmpty ? '本页暂无文字' : passage,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontSize: 20, height: 1.65,
          ),
        ),
      );
    }
    return TapPageImage(url: url, fit: BoxFit.contain);
  }
}

class _SentenceStrip extends StatelessWidget {
  const _SentenceStrip({
    required this.en,
    required this.zh,
    required this.fg,
    required this.muted,
  });

  final String en;
  final String zh;
  final Color fg;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    if (en.trim().isEmpty && zh.trim().isEmpty) return const SizedBox.shrink();
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (en.trim().isNotEmpty)
              Text(
                en.trim(),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: fg,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  height: 1.25,
                ),
              ),
            if (zh.trim().isNotEmpty)
              Text(
                zh.trim(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: muted, fontSize: 13, height: 1.3),
              ),
          ],
        ),
      ),
    );
  }
}

class _TeacherWindow extends StatelessWidget {
  const _TeacherWindow({
    required this.persona,
    required this.name,
    required this.speaking,
    required this.thinking,
    required this.listening,
  });

  final DigitalHumanPersona persona;
  final String name;
  final bool speaking;
  final bool thinking;
  final bool listening;

  @override
  Widget build(BuildContext context) {
    final CoachMotion motion = speaking
        ? CoachMotion.speaking
        : thinking
            ? CoachMotion.thinking
            : listening
                ? CoachMotion.listening
                : CoachMotion.idle;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: _TapbookCompanionScreenState._window,
          height: _TapbookCompanionScreenState._window,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: CompanionCourseTokens.cyan, width: 2.5),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.35),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              CompanionDhFace(
                persona: persona,
                motion: motion,
                viseme: speaking ? CoachViseme.open : CoachViseme.closed,
              ),
              const Positioned(
                left: 6,
                top: 4,
                child: Icon(
                  Icons.drag_indicator_rounded,
                  color: Colors.white,
                  size: 18,
                  shadows: <Shadow>[Shadow(blurRadius: 4)],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            child: Text(
              name,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _PageBar extends StatelessWidget {
  const _PageBar({
    required this.index,
    required this.total,
    required this.muted,
    required this.onPrev,
    required this.onNext,
  });

  final int index;
  final int total;
  final Color muted;
  final VoidCallback onPrev;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 40,
      child: Row(
        children: <Widget>[
          TextButton(
            onPressed: index <= 0 ? null : onPrev,
            child: const Text('上一页'),
          ),
          Expanded(
            child: Text(
              total == 0 ? '没有页' : '第 ${index + 1}/$total 页',
              textAlign: TextAlign.center,
              style: TextStyle(color: muted, fontSize: 13),
            ),
          ),
          TextButton(
            onPressed: index >= total - 1 ? null : onNext,
            child: const Text('下一页'),
          ),
        ],
      ),
    );
  }
}

class _Messages extends StatelessWidget {
  const _Messages({
    required this.turns,
    required this.scroll,
    required this.fg,
  });

  final List<_Turn> turns;
  final ScrollController scroll;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      controller: scroll,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      itemCount: turns.length,
      itemBuilder: (BuildContext context, int i) {
        final _Turn turn = turns[i];
        final bool mine = turn.role == 'user';
        return Align(
          alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            margin: const EdgeInsets.only(bottom: 6),
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * 0.78,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: mine
                  ? CompanionCourseTokens.cyan.withValues(alpha: 0.22)
                  : AppDesignTokens.borderGray.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              turn.text,
              style: TextStyle(color: fg, fontSize: 14, height: 1.3),
            ),
          ),
        );
      },
    );
  }
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.focus,
    required this.busy,
    required this.holding,
    required this.fg,
    required this.muted,
    required this.fill,
    required this.onSend,
    required this.onHoldStart,
    required this.onHoldEnd,
    required this.onMicTap,
  });

  final TextEditingController controller;
  final FocusNode focus;
  final bool busy;
  final bool holding;
  final Color fg;
  final Color muted;
  final Color fill;
  final VoidCallback onSend;
  final VoidCallback onHoldStart;
  final VoidCallback onHoldEnd;
  final VoidCallback onMicTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
      child: Row(
        children: <Widget>[
          GestureDetector(
            onTap: onMicTap,
            onLongPressStart: (_) => onHoldStart(),
            onLongPressEnd: (_) => onHoldEnd(),
            onLongPressCancel: onHoldEnd,
            child: Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: holding ? CompanionCourseTokens.cyan : fill,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.mic_rounded,
                color: holding ? const Color(0xFF14203A) : fg,
                size: 22,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focus,
              enabled: !busy,
              style: TextStyle(color: fg, fontSize: 15),
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => onSend(),
              decoration: InputDecoration(
                hintText: holding ? '松开发送' : '说说这一页…',
                hintStyle: TextStyle(color: muted),
                filled: true,
                fillColor: fill,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(20),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: '发送',
            onPressed: busy ? null : onSend,
            style: IconButton.styleFrom(
              backgroundColor: CompanionCourseTokens.lime,
              foregroundColor: const Color(0xFF14203A),
              disabledBackgroundColor: fill,
            ),
            icon: busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.send_rounded),
          ),
        ],
      ),
    );
  }
}
