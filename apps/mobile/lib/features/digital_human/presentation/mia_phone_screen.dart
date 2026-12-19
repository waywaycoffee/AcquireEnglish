import 'dart:async';
import '../../reading/presentation/widgets/daily_self_view.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ai_tutor/presentation/tutor_duration.dart';
import '../../authentication/presentation/auth_session.dart';
import '../../shared/presentation/coach_overlay_gate.dart';
import '../data/mia_phone_call.dart';
import '../domain/coach_animation_timeline.dart';
import 'widgets/coach_avatar_stage.dart';

/// No microphone until an explicit call. The active route owns the whole call.
class MiaPhoneScreen extends ConsumerStatefulWidget {
  const MiaPhoneScreen({super.key, this.cafe = false, this.vision = false});

  final bool cafe, vision;

  @override
  ConsumerState<MiaPhoneScreen> createState() => _MiaPhoneScreenState();
}

class _MiaPhoneScreenState extends ConsumerState<MiaPhoneScreen>
    with WidgetsBindingObserver {
  final MiaPhoneCall call = MiaPhoneCall();
  bool patient = false;
  static const Color _mint = Color(0xff8eeacf);
  static const Color _navy = Color(0xff10252d);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      call.finish('已离开通话，麦克风已关闭。');
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    call.dispose();
    super.dispose();
  }

  Future<void> dial() async {
    if (call.busy) {
      call.finish();
    } else {
      final minutes = ref.read(tutorMinutesProvider);
      if (widget.vision) {
        final consent = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('和 Mia 视频试练'),
            content: SingleChildScrollView(
              child: Text(
                '语音和前置画面将发送给通义千问。每 5 秒最多发送一张，变化小时跳过。未成年人请由家长确认。挂断即停止，最多 $minutes 分钟，不计复习评分。',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('同意共享并接通'),
              ),
            ],
          ),
        );
        if (consent != true ||
            !mounted ||
            WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed)
          return;
      }
      unawaited(
        call.start(
          ref.read(authSessionProvider).accessToken,
          patient: patient,
          minutes: minutes,
          cafe: widget.cafe,
          visual: widget.vision,
          lesson: widget.vision ? 'Describe what you can see' : null,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final minutes = ref.watch(tutorMinutesProvider);
    ref.listen(authSessionProvider, (previous, next) {
      if (!next.isLoggedIn ||
          previous?.loginGeneration != next.loginGeneration) {
        call.finish('登录状态已改变，请重新接通。');
      }
    });
    return CoachSurface(
      child: Scaffold(
        backgroundColor: _navy,
        body: SafeArea(
          child: ListenableBuilder(
            listenable: call,
            builder: (context, _) {
              final bool live = call.phase == MiaCallPhase.online;
              final String time =
                  '${(call.seconds ~/ 60).toString().padLeft(2, '0')}:${(call.seconds % 60).toString().padLeft(2, '0')}';
              final Widget portrait = RepaintBoundary(
                child: CoachAvatarStage(
                  key: const ValueKey('mia-on-call'),
                  pulse: const AlwaysStoppedAnimation<double>(0),
                  speaking: call.speaking,
                  listening: call.listening,
                  thinking: call.thinking && !call.speaking,
                  faceGridChar: 'mia',
                  speech: call.speech,
                  mouth: CoachViseme.closed,
                  label: call.status,
                  displayName: 'Mia',
                  immersive: true,
                ),
              );
              final stage = !widget.vision || !live || !call.visualReady
                  ? portrait
                  : Stack(
                      fit: StackFit.expand,
                      children: [
                        portrait,
                        Positioned(
                          right: 10,
                          top: 10,
                          width: MediaQuery.sizeOf(context).width * .39,
                          height: MediaQuery.sizeOf(context).height * .19,
                          child: DailySelfView(
                            share: !call.muted,
                            accepted: call.framesAccepted,
                            send: call.sendFrame,
                          ),
                        ),
                      ],
                    );
              return Column(
                children: [
                  SizedBox(
                    height: 52,
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: '返回',
                          onPressed: () {
                            call.finish();
                            Navigator.of(context).maybePop();
                          },
                          icon: const Icon(
                            Icons.arrow_back_rounded,
                            color: Colors.white,
                          ),
                        ),
                        Text(
                          widget.cafe ? '咖啡店点单' : 'Mia',
                          style: const TextStyle(
                            fontSize: 21,
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            widget.vision && live && !call.muted
                                ? (!call.visualReady
                                      ? '仅语音'
                                      : call.framesAccepted == 0
                                      ? '等待首帧'
                                      : '已转发 ${call.framesAccepted} 帧')
                                : call.status,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: _mint, fontSize: 14),
                          ),
                        ),
                        Text(
                          live
                              ? '$time / ${call.limitSeconds ~/ 60}分'
                              : '$minutes 分钟',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(width: 18),
                      ],
                    ),
                  ),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, box) {
                        // Keep the camera crop independent of subtitles and call state.
                        // Long transcripts scroll inside their slot, leaving hangup in place.
                        final scale =
                            MediaQuery.textScalerOf(context).scale(16) / 16;
                        final dock = (218 + 125 * (scale - 1).clamp(0.0, 1.0))
                            .clamp(0.0, box.maxHeight * .46);
                        final Widget controls = SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(18, 8, 18, 8),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (live)
                                SizedBox(
                                  height: (dock - (118 + 36 * (scale - 1)))
                                      .clamp(38.0, 142.0),
                                  child: SingleChildScrollView(
                                    reverse: true,
                                    primary: false,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        if (call.learner.isNotEmpty)
                                          _line(
                                            '我',
                                            call.learner,
                                            Colors.white70,
                                          ),
                                        if (call.teacher.isNotEmpty)
                                          _line(
                                            'Mia',
                                            call.teacher,
                                            Colors.white,
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              if (live)
                                Row(
                                  children: [
                                    Text(
                                      call.muted ? '静音' : '麦克风',
                                      style: const TextStyle(
                                        fontSize: 13,
                                        color: Colors.white70,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: ValueListenableBuilder<double>(
                                        valueListenable: call.input,
                                        builder: (context, power, _) =>
                                            LinearProgressIndicator(
                                              value: power,
                                              minHeight: 5,
                                              borderRadius:
                                                  BorderRadius.circular(3),
                                              color: _mint,
                                              backgroundColor: const Color(
                                                0xff34505a,
                                              ),
                                            ),
                                      ),
                                    ),
                                  ],
                                ),
                              if (!call.busy)
                                Row(
                                  children: [
                                    const Expanded(
                                      child: Text(
                                        '耐心等我说完',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 16,
                                        ),
                                      ),
                                    ),
                                    Switch(
                                      value: patient,
                                      activeThumbColor: _mint,
                                      onChanged: (value) =>
                                          setState(() => patient = value),
                                    ),
                                  ],
                                ),
                              const SizedBox(height: 8),
                              Text(
                                call.hint,
                                style: TextStyle(
                                  color: call.note == null
                                      ? Colors.white70
                                      : Colors.white,
                                  fontSize: 14,
                                  height: 1.45,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  if (live) ...[
                                    IconButton.filledTonal(
                                      tooltip: call.muted ? '打开麦克风' : '静音',
                                      onPressed: call.toggleMute,
                                      style: IconButton.styleFrom(
                                        backgroundColor: const Color(
                                          0xff28434b,
                                        ),
                                        foregroundColor: Colors.white,
                                        minimumSize: const Size(52, 52),
                                      ),
                                      icon: Icon(
                                        call.muted
                                            ? Icons.mic_off_rounded
                                            : Icons.mic_rounded,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                  ],
                                  Expanded(
                                    child: FilledButton.icon(
                                      style: FilledButton.styleFrom(
                                        minimumSize: const Size(0, 54),
                                        backgroundColor: call.busy
                                            ? const Color(0xffcb394d)
                                            : _mint,
                                        foregroundColor: call.busy
                                            ? Colors.white
                                            : _navy,
                                      ),
                                      icon: Icon(
                                        call.busy
                                            ? Icons.call_end_rounded
                                            : Icons.call_rounded,
                                      ),
                                      onPressed: dial,
                                      label: Text(
                                        call.busy
                                            ? live
                                                  ? '挂断'
                                                  : '取消连接'
                                            : '接通 Mia',
                                        style: const TextStyle(
                                          fontSize: 17,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              if (!call.busy) ...[
                                const SizedBox(height: 10),
                                if (widget.vision)
                                  const Text(
                                    '前摄画面和语音需确认后才共享给通义千问。',
                                    style: TextStyle(color: Colors.white70),
                                  )
                                else
                                  Text(
                                    'Jennifer 体验音色 · 每次最多 $minutes 分钟\n语音由云端实时处理，摄像头保持关闭。',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: Colors.white60,
                                      fontSize: 12,
                                      height: 1.45,
                                    ),
                                  ),
                              ],
                            ],
                          ),
                        );
                        if (box.maxWidth > box.maxHeight) {
                          return Row(
                            children: [
                              Expanded(child: stage),
                              Expanded(child: controls),
                            ],
                          );
                        }
                        return Column(
                          children: [
                            Expanded(child: stage),
                            SizedBox(height: dock, child: controls),
                          ],
                        );
                      },
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _line(String name, String text, Color color) => Padding(
    padding: const EdgeInsets.only(bottom: 5),
    child: Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '$name  ',
            style: const TextStyle(color: _mint, fontWeight: FontWeight.bold),
          ),
          TextSpan(text: text),
        ],
      ),
      style: TextStyle(color: color, fontSize: 16, height: 1.3),
    ),
  );
}
