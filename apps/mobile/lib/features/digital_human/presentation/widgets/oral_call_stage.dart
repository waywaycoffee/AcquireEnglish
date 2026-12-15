import 'package:flutter/material.dart';

import '../../domain/mia_speech.dart';
import 'coach_avatar_stage.dart';
import 'oral_session_colors.dart';

/// Video-call style stage for standalone AI 外教 sessions only.
///
/// Large coach tile + self-camera PiP + bottom call chrome.
class OralCallStage extends StatelessWidget {
  const OralCallStage({
    required this.pulse,
    required this.speaking,
    required this.listening,
    required this.statusLabel,
    required this.displayName,
    required this.onHangUp,
    required this.onSwapCoach,
    required this.onToggleMic,
    required this.onToggleSelfCam,
    this.speech,
    this.imageAsset,
    this.spriteAsset,
    this.encouraging = false,
    this.thinking = false,
    this.selfPreview,
    this.selfCamOn = false,
    this.micMuted = false,
    this.swapCoachEnabled = true,
    this.micEnabled = true,
    super.key,
  });

  final Animation<double> pulse;
  final bool speaking;
  final bool listening;
  final String statusLabel;
  final String displayName;
  final MiaSpeech? speech;
  final String? imageAsset;
  final String? spriteAsset;
  final bool encouraging;
  final bool thinking;
  final Widget? selfPreview;
  final bool selfCamOn;
  final bool micMuted;
  final bool swapCoachEnabled;
  final bool micEnabled;
  final VoidCallback onHangUp;
  final VoidCallback? onSwapCoach;
  final VoidCallback? onToggleMic;
  final VoidCallback? onToggleSelfCam;

  @override
  Widget build(BuildContext context) {
    final c = OralSessionColors.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        final compact = box.maxHeight < 270;
        final pipWidth = (box.maxWidth * .21).clamp(54.0, 112.0);
        return ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: ColoredBox(
            color: c.surface,
            child: Column(
              children: [
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      CoachAvatarStage(
                        pulse: pulse,
                        speaking: speaking,
                        listening: listening,
                        speech: speech,
                        label: '$displayName · $statusLabel',
                        imageAsset: imageAsset,
                        spriteAsset: spriteAsset,
                        encouraging: encouraging,
                        thinking: thinking,
                        displayName: displayName,
                      ),
                      Positioned(
                        top: 8,
                        right: 8,
                        width: pipWidth,
                        height: selfCamOn && !compact ? pipWidth * 1.25 : 48,
                        child: GestureDetector(
                          onTap: onToggleSelfCam,
                          child: Container(
                            decoration: BoxDecoration(
                              color: selfCamOn ? c.ink : c.surface,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: selfCamOn ? c.accent : c.line,
                                width: 1.5,
                              ),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                if (selfCamOn && selfPreview != null)
                                  selfPreview!
                                else
                                  Align(
                                    alignment: const Alignment(0, -.60),
                                    child: Icon(
                                      selfCamOn
                                          ? Icons.videocam_rounded
                                          : Icons.videocam_off_rounded,
                                      color: c.subtle,
                                      size: 18,
                                    ),
                                  ),
                                Align(
                                  alignment: Alignment.bottomCenter,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 3,
                                      horizontal: 3,
                                    ),
                                    width: double.infinity,
                                    color: selfCamOn
                                        ? const Color(0xAA10232D)
                                        : null,
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        selfCamOn ? '我' : '摄像头关',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          color: selfCamOn
                                              ? Colors.white
                                              : c.subtle,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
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
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 6,
                  ),
                  child: Row(
                    children: [
                      _CallAction(
                        icon: selfCamOn
                            ? Icons.videocam_rounded
                            : Icons.videocam_off_rounded,
                        label: '视频',
                        onTap: onToggleSelfCam,
                        active: selfCamOn,
                        compact: compact,
                      ),
                      _CallAction(
                        icon: micMuted
                            ? Icons.mic_off_rounded
                            : Icons.mic_rounded,
                        label: micMuted ? '取消静音' : '静音',
                        onTap: micEnabled ? onToggleMic : null,
                        active: !micMuted,
                        compact: compact,
                      ),
                      _CallAction(
                        icon: Icons.swap_horiz_rounded,
                        label: '换教练',
                        onTap: swapCoachEnabled ? onSwapCoach : null,
                        compact: compact,
                      ),
                      _CallAction(
                        icon: Icons.call_end_rounded,
                        label: '挂断',
                        danger: true,
                        onTap: onHangUp,
                        compact: compact,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _CallAction extends StatelessWidget {
  const _CallAction({
    required this.icon,
    required this.label,
    this.onTap,
    this.danger = false,
    this.active = false,
    required this.compact,
  });
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool danger;
  final bool active;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final c = OralSessionColors.of(context);
    final fill = onTap == null
        ? c.canvas
        : danger
        ? const Color(0xFFBE3743)
        : active
        ? OralSessionColors.primary
        : c.tint;
    return Expanded(
      child: Tooltip(
        message: label,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: fill,
                child: Icon(
                  icon,
                  color: onTap == null
                      ? c.subtle
                      : (danger || active)
                      ? Colors.white
                      : c.accent,
                  size: 22,
                ),
              ),
              if (!compact) ...[
                const SizedBox(height: 4),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: c.ink,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
