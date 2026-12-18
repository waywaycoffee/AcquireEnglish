import 'package:flutter/material.dart';

/// Move the two surfaces in one Stack so switching never restarts the camera.
class DailyVideoPair extends StatefulWidget {
  const DailyVideoPair({
    super.key,
    required this.teacher,
    required this.learner,
    required this.label,
    this.history,
  });
  final Widget teacher, learner;
  final String label;
  final Widget? history;
  @override
  State<DailyVideoPair> createState() => _PairState();
}

class _PairState extends State<DailyVideoPair> {
  bool showSelf = false;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final w = box.maxWidth, h = box.maxHeight;
      final side = w * (widget.history == null ? 0.32 : 0.46);
      final smallWidth = (side - 8).clamp(1.0, 154.0);
      final smallHeight = (smallWidth * .64).clamp(1.0, h * .48);
      final small = Rect.fromLTWH(
        (side - smallWidth) / 2,
        widget.history == null ? (h - smallHeight) / 2 : 3,
        smallWidth,
        smallHeight,
      );
      final large = Rect.fromLTRB(side, 0, w, h);
      return Stack(
        children: [
          Positioned.fromRect(
            rect: showSelf ? small : large,
            child: IgnorePointer(
              child: FittedBox(
                fit: BoxFit.contain,
                child: SizedBox(
                  width: large.width,
                  height: large.height,
                  child: widget.teacher,
                ),
              ),
            ),
          ),
          Positioned.fromRect(
            rect: showSelf ? large : small,
            child: Stack(
              fit: StackFit.expand,
              children: [
                widget.learner,
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      style: const TextStyle(color: Colors.white, fontSize: 11),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Positioned.fromRect(
            rect: small,
            child: Semantics(
              button: true,
              label: showSelf ? '放大老师' : '放大我的画面',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => showSelf = !showSelf),
                child: const Align(
                  alignment: Alignment.topRight,
                  child: CircleAvatar(
                    radius: 13,
                    backgroundColor: Colors.black54,
                    child: Icon(
                      Icons.swap_horiz,
                      size: 19,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (widget.history != null)
            Positioned(
              left: 0,
              width: side,
              top: small.bottom + 3,
              bottom: 0,
              child: widget.history!,
            ),
        ],
      );
    },
  );
}
