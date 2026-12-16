import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// A bounded video stage. The caller supplies the fitted video and owns the
/// camera controller, safe areas and the conversation controls below the stage.
class MiaCallStage extends StatefulWidget {
  const MiaCallStage({
    required this.teacher,
    required this.camera,
    required this.teacherName,
    required this.onFlipCamera,
    required this.onClose,
    super.key,
  });

  final Widget teacher;
  final Widget camera;
  final String teacherName;
  final VoidCallback onFlipCamera;
  final VoidCallback onClose;

  @override
  State<MiaCallStage> createState() => _MiaCallStageState();
}

class _MiaCallStageState extends State<MiaCallStage> {
  bool _cameraLarge = false;
  bool _dragging = false;
  bool _dockedLeft = false;
  // Fractions of the available travel, independent of rotation and keyboard.
  Offset _position = const Offset(1, 0);

  void _swap() => setState(() => _cameraLarge = !_cameraLarge);

  void _dock() {
    setState(() {
      _dragging = false;
      _dockedLeft = _position.dx < .5;
      _position = Offset(_dockedLeft ? 0 : 1, _position.dy < .5 ? 0 : 1);
    });
  }

  @override
  Widget build(BuildContext context) {
    final bool still = MediaQuery.disableAnimationsOf(context);
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) {
        final Size size = box.biggest;
        final double inset = math.min(12, size.shortestSide * .05);
        final double footer = math.min(44, size.height * .42);
        final bool vertical = size.width < 290 && size.height >= 100;
        final double available = size.width - 3 * inset;
        final double button = math.min(
          48,
          math.min(
            available / (vertical ? 2.4 : 3.25),
            (size.height - 2 * inset) / (vertical ? 2 : 1),
          ),
        );
        final double width = math.min(
          available - (vertical ? 1 : 2) * button,
          (size.width * .27).clamp(68, 136),
        );
        final double height = math.min(
          math.min(size.height - inset - footer, width * 1.32),
          (size.height * .46).clamp(60, 176),
        );
        final Size tile = Size(math.min(width, height * 1.24), height);
        final Offset travel = Offset(
          size.width - 2 * inset - tile.width,
          size.height - inset - footer - tile.height,
        );

        return TweenAnimationBuilder<Offset>(
          tween: Tween<Offset>(end: _position),
          duration: still || _dragging
              ? Duration.zero
              : const Duration(milliseconds: 210),
          curve: Curves.easeOutCubic,
          builder: (BuildContext context, Offset position, Widget? child) {
            final Rect pip =
                Offset(
                  inset + position.dx * travel.dx,
                  inset + position.dy * travel.dy,
                ) &
                tile;
            final Rect full = Offset.zero & size;
            return Stack(
              children: <Widget>[
                _feed(_cameraLarge, full, small: false),
                _feed(!_cameraLarge, pip, small: true),
                Positioned.fromRect(
                  rect: pip,
                  child: Semantics(
                    button: true,
                    label: _cameraLarge
                        ? '放大${widget.teacherName}的画面'
                        : '放大摄像头画面',
                    hint: '互换大小窗',
                    onTap: _swap,
                    excludeSemantics: true,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      dragStartBehavior: DragStartBehavior.down,
                      onTap: _swap,
                      onPanStart: (_) => setState(() {
                        _position = position;
                        _dragging = true;
                      }),
                      onPanUpdate: (DragUpdateDetails details) {
                        final Offset d = details.delta;
                        setState(() {
                          _position = Offset(
                            (_position.dx + d.dx / math.max(1, travel.dx))
                                .clamp(0, 1),
                            (_position.dy + d.dy / math.max(1, travel.dy))
                                .clamp(0, 1),
                          );
                        });
                      },
                      onPanEnd: (_) => _dock(),
                      onPanCancel: _dock,
                      child: const _ThumbnailFrame(),
                    ),
                  ),
                ),
                // Keep the actions opposite the dock, even on very short stages.
                Positioned(
                  top: inset,
                  left: _dockedLeft ? null : inset,
                  right: _dockedLeft ? inset : null,
                  child: Flex(
                    mainAxisSize: MainAxisSize.min,
                    direction: vertical ? Axis.vertical : Axis.horizontal,
                    children: <Widget>[
                      _action(
                        button,
                        '翻转摄像头',
                        Icons.cameraswitch_rounded,
                        widget.onFlipCamera,
                      ),
                      _action(
                        button,
                        '关闭摄像头',
                        Icons.videocam_off_rounded,
                        widget.onClose,
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // Put keys on direct Stack children so swapping paint order moves the
  // existing elements, including the teacher's tickers and the camera texture.
  Widget _feed(bool camera, Rect rect, {required bool small}) {
    final BorderRadius radius = BorderRadius.circular(small ? 14 : 0);
    return Positioned.fromRect(
      key: ValueKey<bool>(camera),
      rect: rect,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          color: const Color(0xff13212b),
          boxShadow: small
              ? const <BoxShadow>[
                  BoxShadow(
                    color: Color(0x42061525),
                    blurRadius: 12,
                    offset: Offset(0, 3),
                  ),
                ]
              : null,
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: ExcludeSemantics(
            excluding: small,
            child: RepaintBoundary(
              child: camera ? widget.camera : widget.teacher,
            ),
          ),
        ),
      ),
    );
  }

  Widget _action(
    double size,
    String label,
    IconData icon,
    VoidCallback action,
  ) {
    return SizedBox.square(
      dimension: size,
      child: Material(
        type: MaterialType.transparency,
        child: IconButton(
          tooltip: label,
          onPressed: action,
          padding: EdgeInsets.zero,
          icon: SizedBox.square(
            dimension: size * .84,
            child: DecoratedBox(
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Color(0xbe102331),
              ),
              child: Icon(icon, color: Colors.white, size: size * .45),
            ),
          ),
        ),
      ),
    );
  }
}

// CoachAvatarStage owns its bottom caption. Mark only the available action.
class _ThumbnailFrame extends StatelessWidget {
  const _ThumbnailFrame();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xcfffffff), width: 1.3),
      ),
      child: const Align(
        alignment: Alignment.topRight,
        child: Padding(
          padding: EdgeInsets.all(5),
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Color(0x99102331),
            ),
            child: Padding(
              padding: EdgeInsets.all(4),
              child: Icon(
                Icons.open_in_full_rounded,
                size: 13,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
