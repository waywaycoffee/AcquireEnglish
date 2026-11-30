import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/ear_grind_controller.dart';
import '../ear_polish_theme.dart';
import 'cd_ball_widget.dart';

/// Mini CD 播放器面板（Pencil `ear_polish_cd_ball` / Mt2aV 确认稿）。
class EarPolishPlayerPanel extends ConsumerWidget {
  const EarPolishPlayerPanel({
    super.key,
    this.compact = false,
    this.showLockHint = false,
    this.onEnd,
  });

  final bool compact;
  final bool showLockHint;
  final VoidCallback? onEnd;

  String _fmt(Duration d) {
    final int m = d.inMinutes;
    final int s = d.inSeconds % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final EarGrindState st = ref.watch(earGrindProvider);
    final EarGrindSession? session = st.session;
    if (session == null) {
      return const SizedBox.shrink();
    }

    final EarGrindController ctrl = ref.read(earGrindProvider.notifier);
    final double maxMs =
        st.duration.inMilliseconds <= 0 ? 1 : st.duration.inMilliseconds.toDouble();
    final double progress = st.duration.inMilliseconds <= 0
        ? 0
        : st.position.inMilliseconds / st.duration.inMilliseconds;
    final CdBallPlaybackState ballState = st.playing
        ? CdBallPlaybackState.playing
        : CdBallPlaybackState.paused;
    final String kindLabel = session.isVideo ? '视频' : '音频';
    final double ballSize = compact ? 104 : 140;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, compact ? 8 : 12, 20, compact ? 12 : 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (showLockHint) ...<Widget>[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: EarPolishTheme.limeSoft,
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Row(
                children: <Widget>[
                  Icon(Icons.lock_open_rounded,
                      color: EarPolishTheme.lime, size: 18),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '锁屏 / 息屏仍会继续播放 · 通知栏可暂停',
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
            const SizedBox(height: 20),
          ],
          Center(
            child: CdBallWidget(
              state: ballState,
              progress: progress,
              size: ballSize,
              onTap: () => unawaited(ctrl.togglePlay()),
            ),
          ),
          SizedBox(height: compact ? 14 : 22),
          Text(
            '$kindLabel · ${session.title}',
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: EarPolishTheme.lime,
              fontSize: 13,
              fontWeight: FontWeight.w700,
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
          if (st.error != null) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              st.error!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: EarPolishTheme.danger, fontSize: 12),
            ),
          ],
          const SizedBox(height: 18),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: EarPolishTheme.lime,
              inactiveTrackColor: EarPolishTheme.border,
              thumbColor: EarPolishTheme.lime,
              overlayColor: EarPolishTheme.lime.withValues(alpha: 0.15),
              trackHeight: 6,
            ),
            child: Slider(
              value: st.position.inMilliseconds
                  .clamp(0, maxMs.toInt())
                  .toDouble(),
              max: maxMs,
              onChanged: (double v) {
                unawaited(ctrl.seek(Duration(milliseconds: v.round())));
              },
            ),
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              IconButton(
                onPressed: () => unawaited(ctrl.seek(Duration.zero)),
                icon: const Icon(
                  Icons.skip_previous_rounded,
                  color: EarPolishTheme.textPrimary,
                  size: 28,
                ),
              ),
              IconButton(
                onPressed: () {
                  final Duration next =
                      st.position - const Duration(seconds: 10);
                  unawaited(
                    ctrl.seek(next < Duration.zero ? Duration.zero : next),
                  );
                },
                icon: const Icon(
                  Icons.replay_10_rounded,
                  color: EarPolishTheme.textPrimary,
                  size: 30,
                ),
              ),
              const SizedBox(width: 4),
              Material(
                color: EarPolishTheme.lime,
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => unawaited(ctrl.togglePlay()),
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
              const SizedBox(width: 4),
              IconButton(
                onPressed: () {
                  final Duration next =
                      st.position + const Duration(seconds: 10);
                  final Duration capped = st.duration == Duration.zero
                      ? next
                      : (next > st.duration ? st.duration : next);
                  unawaited(ctrl.seek(capped));
                },
                icon: const Icon(
                  Icons.forward_10_rounded,
                  color: EarPolishTheme.textPrimary,
                  size: 30,
                ),
              ),
              IconButton(
                onPressed: () {
                  if (st.duration > Duration.zero) {
                    unawaited(ctrl.seek(st.duration));
                  }
                },
                icon: const Icon(
                  Icons.skip_next_rounded,
                  color: EarPolishTheme.textPrimary,
                  size: 28,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: <Widget>[
              for (final double s in <double>[0.8, 0.9, 1.0])
                _SpeedChip(
                  label: '${s}x',
                  selected: (st.speed - s).abs() < 0.01,
                  onTap: () => unawaited(ctrl.setSpeed(s)),
                ),
              _SpeedChip(
                label: '循环',
                selected: st.loop,
                onTap: () => unawaited(ctrl.setLoop(!st.loop)),
              ),
              _SpeedChip(
                label: '只听英',
                selected: st.audioOnly,
                onTap: () => unawaited(ctrl.setAudioOnly(!st.audioOnly)),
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
                  onTap: onEnd ??
                      () => unawaited(ref.read(earGrindProvider.notifier).stopAndClose()),
                ),
              ),
            ],
          ),
        ],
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
              color:
                  selected ? EarPolishTheme.lime : EarPolishTheme.textSecondary,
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