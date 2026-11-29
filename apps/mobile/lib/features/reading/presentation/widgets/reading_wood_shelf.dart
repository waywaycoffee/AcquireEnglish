import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../membership/domain/content_access.dart';
import '../../../membership/presentation/access_tier_badge.dart';
import '../../../shared/presentation/pad/app_design_tokens.dart';
import '../../domain/reading_doc.dart';
import '../reading_book_cover.dart';

/// Pencil 木制书架：橡木贴图层板 + 封面网格 + 导入槽。
class ReadingWoodShelf extends StatelessWidget {
  const ReadingWoodShelf({
    required this.books,
    required this.onOpenBook,
    required this.onLongPressBook,
    required this.onImport,
    this.maxBooks = 8,
    this.sliceBadges = const <String, String>{},
    super.key,
  });

  final List<ReadingDoc> books;
  final ValueChanged<ReadingDoc> onOpenBook;
  final ValueChanged<ReadingDoc> onLongPressBook;
  final VoidCallback onImport;
  final int maxBooks;

  /// docId → `12/48` serial-slice badge painted on the cover corner.
  final Map<String, String> sliceBadges;

  static const Color _ink = Color(0xFF3D2914);
  static const String _oakH = 'assets/img/bookshelf/oak_horizontal.jpg';
  static const String _oakV = 'assets/img/bookshelf/oak_vertical.jpg';

  @override
  Widget build(BuildContext context) {
    final List<ReadingDoc> shown = books.take(maxBooks).toList();
    final List<_ShelfSlot> slots = <_ShelfSlot>[
      for (final ReadingDoc doc in shown) _ShelfSlot.book(doc),
      const _ShelfSlot.import(),
    ];

    final List<List<_ShelfSlot>> rows = <List<_ShelfSlot>>[];
    for (int i = 0; i < slots.length; i += 3) {
      rows.add(slots.sublist(i, i + 3 > slots.length ? slots.length : i + 3));
      if (rows.length >= 3) break;
    }
    if (rows.isEmpty) {
      rows.add(const <_ShelfSlot>[_ShelfSlot.import()]);
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: _ink.withValues(alpha: 0.35), width: 2),
          borderRadius: BorderRadius.circular(18),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: _ink.withValues(alpha: 0.28),
              blurRadius: 16,
              offset: const Offset(0, 8),
            ),
          ],
          image: const DecorationImage(
            image: AssetImage(_oakV),
            fit: BoxFit.cover,
            opacity: 0.92,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 14, 12, 10),
          child: Column(
            children: <Widget>[
              for (int r = 0; r < rows.length; r++) ...<Widget>[
                if (r > 0) const SizedBox(height: 8),
                _ShelfRow(
                  slots: rows[r],
                  onOpenBook: onOpenBook,
                  onLongPressBook: onLongPressBook,
                  onImport: onImport,
                  sliceBadges: sliceBadges,
                ),
                const SizedBox(height: 6),
                Container(
                  height: 12,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(4),
                    image: const DecorationImage(
                      image: AssetImage(_oakH),
                      fit: BoxFit.cover,
                    ),
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.35),
                        blurRadius: 4,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Row(
                children: <Widget>[
                  Expanded(child: Divider(color: _ink.withValues(alpha: 0.35))),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Text(
                      '${books.length} 本',
                      style: TextStyle(
                        color: _ink.withValues(alpha: 0.85),
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  Expanded(child: Divider(color: _ink.withValues(alpha: 0.35))),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ShelfSlot {
  const _ShelfSlot.book(this.doc) : isImport = false;
  const _ShelfSlot.import()
      : doc = null,
        isImport = true;

  final ReadingDoc? doc;
  final bool isImport;
}

class _ShelfRow extends StatelessWidget {
  const _ShelfRow({
    required this.slots,
    required this.onOpenBook,
    required this.onLongPressBook,
    required this.onImport,
    this.sliceBadges = const <String, String>{},
  });

  final List<_ShelfSlot> slots;
  final ValueChanged<ReadingDoc> onOpenBook;
  final ValueChanged<ReadingDoc> onLongPressBook;
  final VoidCallback onImport;
  final Map<String, String> sliceBadges;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 128,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          for (int i = 0; i < 3; i++) ...<Widget>[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: i < slots.length
                  ? (slots[i].isImport
                      ? _ImportSlot(onImport: onImport)
                      : _BookSlot(
                          doc: slots[i].doc!,
                          onOpen: onOpenBook,
                          onLongPress: onLongPressBook,
                          sliceBadge: sliceBadges[slots[i].doc!.id],
                        ))
                  : const SizedBox.shrink(),
            ),
          ],
        ],
      ),
    );
  }
}

class _BookSlot extends StatelessWidget {
  const _BookSlot({
    required this.doc,
    required this.onOpen,
    required this.onLongPress,
    this.sliceBadge,
  });

  final ReadingDoc doc;
  final ValueChanged<ReadingDoc> onOpen;
  final ValueChanged<ReadingDoc> onLongPress;
  final String? sliceBadge;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => onOpen(doc),
      onLongPress: () => onLongPress(doc),
      child: Align(
        alignment: Alignment.bottomCenter,
        child: AspectRatio(
          aspectRatio: 0.68,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(6),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.4),
                  blurRadius: 8,
                  offset: const Offset(2, 4),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  ReadingBookCover(
                    title: doc.displayTitle,
                    level: doc.level,
                    coverUrl: doc.coverUrl,
                  ),
                  Positioned(
                    left: 4,
                    top: 4,
                    child: AccessTierBadge(
                      tier: readingResourceTier(
                        docId: doc.id,
                        sourceType: doc.sourceType.name,
                        sourceLabel: doc.sourceLabel,
                      ),
                      compact: true,
                    ),
                  ),
                  if (sliceBadge != null)
                    Positioned(
                      right: 4,
                      bottom: 4,
                      child: ReadingSliceBadge(
                        text: sliceBadge!,
                        key: const Key('reading-shelf-slice-badge'),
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

/// Small coral `12/48` pill for serial-slice progress (cover corner).
class ReadingSliceBadge extends StatelessWidget {
  const ReadingSliceBadge({required this.text, super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppDesignTokens.navAccent,
        borderRadius: BorderRadius.circular(8),
        boxShadow: const <BoxShadow>[
          BoxShadow(color: Color(0x66000000), blurRadius: 4),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Text(
          text,
          style: const TextStyle(
            color: AppDesignTokens.onAccent,
            fontSize: 10,
            fontWeight: FontWeight.w900,
          ),
        ),
      ),
    );
  }
}

class _ImportSlot extends StatelessWidget {
  const _ImportSlot({required this.onImport});

  final VoidCallback onImport;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onImport,
        borderRadius: BorderRadius.circular(8),
        child: CustomPaint(
          painter: _DashedRectPainter(
            color: const Color(0xFF3D2914).withValues(alpha: 0.55),
          ),
          child: const Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Icon(
                  Icons.download_rounded,
                  color: Color(0xFF5C4030),
                  size: 28,
                ),
                SizedBox(height: 6),
                Text(
                  '导入',
                  style: TextStyle(
                    color: Color(0xFF5C4030),
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DashedRectPainter extends CustomPainter {
  _DashedRectPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    const double dash = 5;
    const double gap = 4;
    final RRect rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(1, 1, size.width - 2, size.height - 2),
      const Radius.circular(8),
    );
    final Path path = Path()..addRRect(rrect);
    for (final ui.PathMetric metric in path.computeMetrics()) {
      double dist = 0;
      while (dist < metric.length) {
        final double next = dist + dash;
        canvas.drawPath(
          metric.extractPath(dist, next.clamp(0, metric.length)),
          paint,
        );
        dist = next + gap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRectPainter oldDelegate) =>
      oldDelegate.color != color;
}
