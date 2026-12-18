import 'dart:async';
import 'package:hive_ce/hive.dart';
import 'package:flutter/material.dart';

class DailyRooms {
  static const scenes = [
    'studio.png',
    'greenhouse.webp',
    'coast.webp',
    'chalet.webp',
    'art.webp',
    'music.webp',
    'stars.webp',
    'library.webp',
    'garden.webp',
    'loft.webp',
  ];
  static final _remaining = <String>[];
  static String? _last;
  static String next() {
    final prefs = Hive.isBoxOpen('prefs') ? Hive.box<String>('prefs') : null;
    const key = 'dailyClass.lastRoom';
    _last ??= prefs?.get(key);
    if (_remaining.isEmpty) {
      _remaining.addAll(scenes);
      _remaining.shuffle();
      if (_remaining.last == _last)
        _remaining.insert(0, _remaining.removeLast());
    }
    final scene = _remaining.removeLast();
    _last = scene;
    if (prefs != null)
      unawaited(prefs.put(key, scene).catchError((Object _) {}));
    return scene;
  }
}

/// Both surfaces stay mounted through a swap or a visit to the transcript.
class DailyVideoPair extends StatefulWidget {
  const DailyVideoPair({
    super.key,
    this.room = 'studio.png',
    required this.teacher,
    this.learner,
    required this.label,
    required this.status,
    required this.caption,
    required this.toggleChat,
    this.history,
  });
  final Widget teacher, caption;
  final Widget? learner, history;
  final String room;
  final String label, status;
  final VoidCallback toggleChat;
  @override
  State<DailyVideoPair> createState() => _PairState();
}

class _PairState extends State<DailyVideoPair> {
  bool showSelf = false;
  @override
  void didUpdateWidget(DailyVideoPair oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.learner == null) showSelf = false;
  }

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(18),
    child: LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth, h = box.maxHeight;
        final size = (w * .41).clamp(48.0, 168.0);
        final small = Rect.fromLTWH(
          w - size - 8,
          8,
          size,
          (size * .78).clamp(0.0, h * .48),
        );
        final big = Rect.fromLTWH(0, 0, w, h);
        final surfaces = <Widget>[
          if (widget.learner != null)
            Positioned.fromRect(
              key: const ValueKey('self'),
              rect: showSelf ? big : small,
              child: widget.learner!,
            ),
          Positioned.fromRect(
            key: const ValueKey('teacher-surface'),
            rect: showSelf ? small : big,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Image.asset(
                    'design/daily_private_assets/${widget.room}',
                    fit: BoxFit.cover,
                    alignment: widget.room == "studio.png"
                        ? const Alignment(-.77, 0)
                        : Alignment.center,
                  ),
                  IgnorePointer(child: widget.teacher),
                ],
              ),
            ),
          ),
        ];
        return Stack(
          children: [
            ...showSelf ? surfaces : surfaces.reversed,
            Positioned.fill(
              child: Semantics(
                button: true,
                label: '查看课堂对话',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.toggleChat,
                  child: Stack(
                    children: [
                      Positioned(
                        top: 9,
                        left: 8,
                        child: Container(
                          constraints: BoxConstraints(
                            maxWidth:
                                w - (widget.learner == null ? 16 : size + 20),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xce133831),
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.forum_outlined,
                                size: 15,
                                color: Color(0xffb4f6d1),
                              ),
                              const SizedBox(width: 5),
                              Flexible(
                                child: Text(
                                  widget.status,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: widget.caption,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (widget.learner != null)
              Positioned.fromRect(
                rect: small,
                child: Semantics(
                  button: true,
                  label: showSelf ? '放大老师' : '放大我的画面',
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setState(() => showSelf = !showSelf),
                    child: Align(
                      alignment: Alignment.bottomRight,
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 2,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                showSelf ? '老师' : widget.label,
                                maxLines: 1,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                ),
                              ),
                            ),
                            const Icon(
                              Icons.swap_horiz,
                              color: Colors.white,
                              size: 16,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if (widget.history != null)
              Positioned.fill(
                child: Material(
                  color: Theme.of(context).colorScheme.surface,
                  child: Column(
                    children: [
                      Row(
                        children: [
                          const SizedBox(width: 12),
                          const Expanded(
                            child: Text(
                              '课堂对话',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: '返回视频',
                            onPressed: widget.toggleChat,
                            icon: const Icon(Icons.videocam_outlined),
                          ),
                        ],
                      ),
                      Expanded(child: widget.history!),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
}
