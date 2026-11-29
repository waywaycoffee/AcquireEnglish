import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../data/ear_grind_controller.dart';
import 'ear_polish_theme.dart';
import 'widgets/cd_ball_widget.dart';

class EarGrindPlayerScreen extends ConsumerStatefulWidget {
  const EarGrindPlayerScreen({super.key});

  @override
  ConsumerState<EarGrindPlayerScreen> createState() =>
      _EarGrindPlayerScreenState();
}

class _EarGrindPlayerScreenState extends ConsumerState<EarGrindPlayerScreen>
    with WidgetsBindingObserver {
  VideoController? _video;
  bool _panelExpanded = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final player = ref.read(earGrindProvider.notifier).player;
      if (player != null) {
        setState(() => _video = VideoController(player));
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final EarGrindController c = ref.read(earGrindProvider.notifier);
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      unawaited(c.onAppLifecycle(AppLifecycleHint.background));
    } else if (state == AppLifecycleState.resumed) {
      unawaited(c.onAppLifecycle(AppLifecycleHint.foreground));
      final player = c.player;
      if (player != null && _video == null) {
        setState(() => _video = VideoController(player));
      }
    }
  }

  String _fmt(Duration d) {
    final int m = d.inMinutes;
    final int s = d.inSeconds % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  Future<void> _end(BuildContext context) async {
    await ref.read(earGrindProvider.notifier).stopAndClose();
    if (context.mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final EarGrindState st = ref.watch(earGrindProvider);
    final EarGrindSession? session = st.session;
    if (session == null) {
      return Scaffold(
        backgroundColor: EarPolishTheme.bg,
        appBar: AppBar(
          backgroundColor: EarPolishTheme.bg,
          foregroundColor: EarPolishTheme.textPrimary,
          title: const Text('磨耳朵'),
        ),
        body: const Center(
          child: Text(
            '尚未选择媒体',
            style: TextStyle(color: EarPolishTheme.textSecondary),
          ),
        ),
      );
    }

    final bool showVideo = session.isVideo && !st.audioOnly && _video != null;
    final double maxMs =
        st.duration.inMilliseconds <= 0 ? 1 : st.duration.inMilliseconds.toDouble();
    final double progress = st.duration.inMilliseconds <= 0
        ? 0
        : st.position.inMilliseconds / st.duration.inMilliseconds;
    final CdBallPlaybackState ballState = st.playing
        ? CdBallPlaybackState.playing
        : CdBallPlaybackState.paused;
    final String kindLabel = session.isVideo ? '视频' : '音频';

    return Scaffold(
      backgroundColor: EarPolishTheme.bg,
      body: SafeArea(
        child: Stack(
          children: <Widget>[
            Column(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, 12, 8),
                  child: Row(
                    children: <Widget>[
                      IconButton(
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const Icon(
                          Icons.arrow_back_rounded,
                          color: EarPolishTheme.textPrimary,
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              '磨耳朵 · 后台播放',
                              style: TextStyle(
                                color: EarPolishTheme.lime,
                                fontWeight: FontWeight.w800,
                                fontSize: 13,
                              ),
                            ),
                            Text(
                              session.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: EarPolishTheme.textPrimary,
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () =>
                            setState(() => _panelExpanded = !_panelExpanded),
                        icon: Icon(
                          _panelExpanded
                              ? Icons.expand_more_rounded
                              : Icons.tune_rounded,
                          color: EarPolishTheme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 120),
                    children: <Widget>[
                      AspectRatio(
                        aspectRatio: 16 / 9,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Colors.black,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(16),
                            child: showVideo
                                ? Video(controller: _video!)
                                : Center(
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: <Widget>[
                                        const Text(
                                          '音频磨耳朵中 · 画面可息屏',
                                          style: TextStyle(
                                            color: EarPolishTheme.textPrimary,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        const SizedBox(height: 8),
                                        Text(
                                          st.audioOnly
                                              ? '仅声音模式 · 息屏可继续听'
                                              : '点 CD 球展开完整面板',
                                          style: const TextStyle(
                                            color: EarPolishTheme.textSecondary,
                                            fontSize: 13,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: EarPolishTheme.limeSoft,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          children: <Widget>[
                            Icon(
                              Icons.album_rounded,
                              color: EarPolishTheme.lime,
                              size: 18,
                            ),
                            const SizedBox(width: 10),
                            const Expanded(
                              child: Text(
                                '右下角 CD 球持续旋转 = 磨耳朵进行中，点开可调速 / 循环 / 切换素材',
                                style: TextStyle(
                                  color: EarPolishTheme.lime,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  height: 1.35,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (st.error != null) ...<Widget>[
                        const SizedBox(height: 10),
                        Text(
                          st.error!,
                          style: const TextStyle(color: EarPolishTheme.danger),
                        ),
                      ],
                      if (_panelExpanded) ...<Widget>[
                        const SizedBox(height: 28),
                        Center(
                          child: CdBallWidget(
                            state: ballState,
                            progress: progress,
                            size: 120,
                            onTap: () => unawaited(
                              ref.read(earGrindProvider.notifier).togglePlay(),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Center(
                          child: Text(
                            '$kindLabel · ${session.title}',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: EarPolishTheme.lime,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          '磨耳朵 · 循环本集音频',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: EarPolishTheme.textPrimary,
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${_fmt(st.position)} / ${_fmt(st.duration)}  ·  '
                          '${st.speed.toStringAsFixed(1)}x  ·  '
                          '${st.loop ? '单曲循环' : '播完即停'}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: EarPolishTheme.textSecondary,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(height: 18),
                        SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            activeTrackColor: EarPolishTheme.lime,
                            inactiveTrackColor: EarPolishTheme.border,
                            thumbColor: EarPolishTheme.lime,
                            overlayColor:
                                EarPolishTheme.lime.withValues(alpha: 0.15),
                            trackHeight: 6,
                          ),
                          child: Slider(
                            value: st.position.inMilliseconds
                                .clamp(0, maxMs.toInt())
                                .toDouble(),
                            max: maxMs,
                            onChanged: (double v) {
                              unawaited(
                                ref
                                    .read(earGrindProvider.notifier)
                                    .seek(Duration(milliseconds: v.round())),
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: <Widget>[
                            IconButton(
                              onPressed: () {
                                final Duration next = st.position -
                                    const Duration(seconds: 10);
                                unawaited(
                                  ref
                                      .read(earGrindProvider.notifier)
                                      .seek(next < Duration.zero
                                          ? Duration.zero
                                          : next),
                                );
                              },
                              icon: const Icon(
                                Icons.replay_10_rounded,
                                color: EarPolishTheme.textPrimary,
                                size: 30,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Material(
                              color: EarPolishTheme.lime,
                              shape: const CircleBorder(),
                              child: InkWell(
                                customBorder: const CircleBorder(),
                                onTap: () => unawaited(
                                  ref
                                      .read(earGrindProvider.notifier)
                                      .togglePlay(),
                                ),
                                child: SizedBox(
                                  width: 64,
                                  height: 64,
                                  child: Icon(
                                    st.playing
                                        ? Icons.pause_rounded
                                        : Icons.play_arrow_rounded,
                                    color: const Color(0xFF102000),
                                    size: 36,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            IconButton(
                              onPressed: () {
                                final Duration next = st.position +
                                    const Duration(seconds: 10);
                                final Duration capped =
                                    st.duration == Duration.zero
                                        ? next
                                        : (next > st.duration
                                            ? st.duration
                                            : next);
                                unawaited(
                                  ref
                                      .read(earGrindProvider.notifier)
                                      .seek(capped),
                                );
                              },
                              icon: const Icon(
                                Icons.forward_10_rounded,
                                color: EarPolishTheme.textPrimary,
                                size: 30,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          alignment: WrapAlignment.center,
                          children: <Widget>[
                            for (final double s in <double>[0.8, 0.9, 1.0, 1.25])
                              _SpeedChip(
                                label: '${s}x',
                                selected: (st.speed - s).abs() < 0.01,
                                onTap: () => unawaited(
                                  ref
                                      .read(earGrindProvider.notifier)
                                      .setSpeed(s),
                                ),
                              ),
                            _SpeedChip(
                              label: '循环',
                              selected: st.loop,
                              onTap: () => unawaited(
                                ref
                                    .read(earGrindProvider.notifier)
                                    .setLoop(!st.loop),
                              ),
                            ),
                            _SpeedChip(
                              label: '只听英',
                              selected: st.audioOnly,
                              onTap: () => unawaited(
                                ref
                                    .read(earGrindProvider.notifier)
                                    .setAudioOnly(!st.audioOnly),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 22),
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: _BottomAction(
                                icon: Icons.menu_book_rounded,
                                label: '切到图书',
                                onTap: () => context.push('/reading'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _BottomAction(
                                icon: Icons.forum_outlined,
                                label: '边听边聊',
                                onTap: () => context.push('/ai-tutor'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _BottomAction(
                                icon: Icons.close_rounded,
                                label: '结束磨耳朵',
                                danger: true,
                                onTap: () => _end(context),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            if (!_panelExpanded)
              Positioned(
                right: 18,
                bottom: 24,
                child: CdBallWidget(
                  state: ballState,
                  progress: progress,
                  onTap: () => setState(() => _panelExpanded = true),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SpeedChip extends StatelessWidget {
  const _SpeedChip({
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
      color: selected ? EarPolishTheme.limeSoft : EarPolishTheme.card,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? EarPolishTheme.lime : EarPolishTheme.border,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected
                  ? EarPolishTheme.lime
                  : EarPolishTheme.textSecondary,
              fontWeight: FontWeight.w800,
              fontSize: 13,
            ),
          ),
        ),
      ),
    );
  }
}

class _BottomAction extends StatelessWidget {
  const _BottomAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.danger = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final Color fg =
        danger ? EarPolishTheme.danger : EarPolishTheme.textPrimary;
    return Material(
      color: EarPolishTheme.card,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: danger
                  ? EarPolishTheme.danger.withValues(alpha: 0.45)
                  : EarPolishTheme.border,
            ),
          ),
          child: Column(
            children: <Widget>[
              Icon(icon, color: fg, size: 22),
              const SizedBox(height: 6),
              Text(
                label,
                style: TextStyle(
                  color: fg,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
