import 'dart:io';

import 'package:flutter/material.dart';

import '../../../../constants/strings.dart';
import '../../../shared/presentation/study_motion.dart';
import '../../domain/scene_word_label.dart';
import '../../domain/scene_word_label_layout.dart';

/// Live-style photo overlay with floating word chips (word / IPA / Chinese).
class ScenePhotoSheet extends StatefulWidget {
  const ScenePhotoSheet({
    required this.imagePath,
    required this.labels,
    required this.savedWords,
    required this.onAddWord,
    required this.onShareWithCoach,
    required this.onRetake,
    required this.onRefine,
    this.busy = false,
    this.refining = false,
    this.refined = false,
    this.statusHint = '',
    super.key,
  });

  final String imagePath;
  final List<SceneWordLabel> labels;
  final Set<String> savedWords;
  final Future<void> Function(SceneWordLabel label) onAddWord;
  final Future<void> Function() onShareWithCoach;
  final VoidCallback onRetake;
  final Future<void> Function() onRefine;
  final bool busy;
  final bool refining;
  final bool refined;
  final String statusHint;

  @override
  State<ScenePhotoSheet> createState() => _ScenePhotoSheetState();
}

class _ScenePhotoSheetState extends State<ScenePhotoSheet> {
  bool _showLabels = true;
  bool _showPhonetic = true;
  String? _savingWord;
  late Set<String> _saved;
  final Map<String, Offset> _labelPositions = <String, Offset>{};

  @override
  void initState() {
    super.initState();
    _saved = <String>{...widget.savedWords};
  }

  @override
  void didUpdateWidget(covariant ScenePhotoSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imagePath != widget.imagePath) _labelPositions.clear();
    if (!_sameLabelWords(oldWidget.labels, widget.labels)) {
      _labelPositions.clear();
    }
    if (oldWidget.savedWords != widget.savedWords) {
      _saved = <String>{...widget.savedWords};
    }
  }

  bool _sameLabelWords(
    List<SceneWordLabel> a,
    List<SceneWordLabel> b,
  ) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i].word != b[i].word) return false;
    }
    return true;
  }

  void _moveLabel(
    SceneWordLabel label,
    Offset delta,
    Offset available,
    Offset fallback,
  ) {
    final Offset current = _labelPositions[label.word] ?? fallback;
    setState(() {
      _labelPositions[label.word] = Offset(
        available.dx > 0
            ? (current.dx + delta.dx / available.dx).clamp(0.0, 1.0)
            : current.dx,
        available.dy > 0
            ? (current.dy + delta.dy / available.dy).clamp(0.0, 1.0)
            : current.dy,
      );
    });
  }

  String get _footerHint {
    if (!widget.refining && widget.labels.isNotEmpty) {
      return '拖动标签调整位置，点标签收藏。';
    }
    if (widget.statusHint.trim().isNotEmpty) return widget.statusHint;
    if (widget.refining) return '云端识别中（Qwen-VL）…';
    if (widget.refined) {
      return widget.labels.isEmpty
          ? '没有可学词（已会词已隐藏），可重拍或仍交给数字人描述。'
          : '点标注收藏进生词本；云端会按图识物，已会词不显示。';
    }
    return widget.labels.isEmpty
        ? '暂无待学新词，可点「再识别一次」或重拍。'
        : '点标注可收藏；云端按图精修后更准。已会词已隐藏。';
  }

  @override
  Widget build(BuildContext context) {
    final bool blocked = widget.busy || widget.refining;
    return SafeArea(
      child: Material(
        color: const Color(0xFF0F0A24),
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 8, 4),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const Text(
                          Strings.photoChat,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          widget.refining
                              ? '端上快标 · 云端精修中'
                              : (widget.refined ? '云端精修完成' : '端上快标'),
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.65),
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(
                      Icons.close_rounded,
                      color: Colors.white70,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: LayoutBuilder(
                    builder: (BuildContext context, BoxConstraints constraints) {
                      final Size canvas = Size(
                        constraints.maxWidth,
                        constraints.maxHeight,
                      );
                      final List<PlacedSceneWordLabel> autoPlaced =
                          _showLabels && widget.labels.isNotEmpty
                              ? layoutSceneWordLabels(
                                  labels: widget.labels,
                                  canvasSize: canvas,
                                  measure: (SceneWordLabel label) =>
                                      _estimateFloatingChipSize(
                                    label,
                                    showPhonetic: _showPhonetic,
                                  ),
                                  gap: 8,
                                  padding: const EdgeInsetsLike(10, 10, 10, 10),
                                )
                              : const <PlacedSceneWordLabel>[];
                      final Map<String, Offset> autoCenters =
                          <String, Offset>{
                        for (final PlacedSceneWordLabel item in autoPlaced)
                          item.label.word: Offset(
                            (item.rect.center.dx / canvas.width)
                                .clamp(0.0, 1.0),
                            (item.rect.center.dy / canvas.height)
                                .clamp(0.0, 1.0),
                          ),
                      };
                      return Stack(
                        fit: StackFit.expand,
                        children: <Widget>[
                          Image.file(File(widget.imagePath), fit: BoxFit.cover),
                          if (_showLabels && autoPlaced.isNotEmpty)
                            CustomPaint(
                              painter: _SceneSheetLeaderPainter(
                                placed: autoPlaced,
                                overrides: _labelPositions,
                                canvasSize: canvas,
                              ),
                            ),
                          if (_showLabels)
                            ...widget.labels.indexed.map((
                              (int, SceneWordLabel) item,
                            ) {
                              final (int index, SceneWordLabel label) = item;
                              final bool saved = _saved.contains(label.word);
                              final Offset position =
                                  _labelPositions[label.word] ??
                                  autoCenters[label.word] ??
                                  Offset(label.anchorX, label.anchorY);
                              return Align(
                                key: ValueKey((widget.imagePath, label.word)),
                                alignment: Alignment(
                                  position.dx.clamp(0.0, 1.0) * 2 - 1,
                                  position.dy.clamp(0.0, 1.0) * 2 - 1,
                                ),
                                child: LabelReveal(
                                  index: index,
                                  child: Builder(
                                    builder: (BuildContext chipContext) =>
                                        GestureDetector(
                                          onPanUpdate: blocked
                                              ? null
                                              : (DragUpdateDetails details) {
                                                  final Size chipSize =
                                                      chipContext.size!;
                                                  _moveLabel(
                                                    label,
                                                    details.delta,
                                                    Offset(
                                                      constraints.maxWidth -
                                                          chipSize.width,
                                                      constraints.maxHeight -
                                                          chipSize.height,
                                                    ),
                                                    position,
                                                  );
                                                },
                                          child: _FloatingWordChip(
                                            label: label,
                                            showPhonetic: _showPhonetic,
                                            saved: saved,
                                            saving: _savingWord == label.word,
                                            onTap: blocked
                                                ? null
                                                : () async {
                                                    setState(
                                                      () => _savingWord =
                                                          label.word,
                                                    );
                                                    try {
                                                      await widget.onAddWord(
                                                        label,
                                                      );
                                                      if (mounted &&
                                                          chipContext.mounted) {
                                                        if (!saved) {
                                                          showFavoriteFlight(
                                                            chipContext,
                                                            label.word,
                                                          );
                                                        }
                                                        setState(
                                                          () => _saved.add(
                                                            label.word,
                                                          ),
                                                        );
                                                      }
                                                    } catch (_) {
                                                      // The caller reports save failures.
                                                    } finally {
                                                      if (mounted) {
                                                        setState(
                                                          () => _savingWord =
                                                              null,
                                                        );
                                                      }
                                                    }
                                                  },
                                          ),
                                        ),
                                  ),
                                ),
                              );
                            }),
                          if (blocked)
                            ColoredBox(
                              color: const Color(0x66000000),
                              child: Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    const CircularProgressIndicator(),
                                    if (widget.refining) ...<Widget>[
                                      const SizedBox(height: 12),
                                      Text(
                                        '云端精修中…',
                                        style: TextStyle(
                                          color: Colors.white.withValues(
                                            alpha: 0.9,
                                          ),
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            _CorpusStrip(labels: widget.labels),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: <Widget>[
                  _ToolChip(
                    label: '标注',
                    active: _showLabels,
                    onTap: () => setState(() => _showLabels = !_showLabels),
                  ),
                  _ToolChip(
                    label: '音标',
                    active: _showPhonetic,
                    onTap: () => setState(() => _showPhonetic = !_showPhonetic),
                  ),
                  _ToolChip(
                    label: widget.refined ? '再识别一次' : '云端精修',
                    onTap: blocked ? null : () => widget.onRefine(),
                  ),
                  _ToolChip(
                    label: '重拍',
                    onTap: blocked ? null : widget.onRetake,
                  ),
                  _ToolChip(
                    label: '聊这个场景',
                    emphasized: true,
                    onTap: blocked ? null : () => widget.onShareWithCoach(),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
              child: Text(
                _footerHint,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.72),
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Size _estimateFloatingChipSize(
  SceneWordLabel label, {
  required bool showPhonetic,
}) {
  double width = 12 + 10 + 8 + 20;
  double height = 8 + 8;
  width += (label.word.length * 9.5).clamp(40, 160);
  height += 18;
  if (showPhonetic && label.phonetic.isNotEmpty) {
    width = width < 12 + 10 + label.phonetic.length * 6.5 + 28
        ? 12 + 10 + label.phonetic.length * 6.5 + 28
        : width;
    height += 14;
  }
  if (label.chinese.isNotEmpty) {
    width = width < 12 + 10 + label.chinese.length * 12 + 28
        ? 12 + 10 + label.chinese.length * 12 + 28
        : width;
    height += 15;
  }
  height += 13;
  return Size(width.clamp(88, 220), height.clamp(56, 110));
}

class _SceneSheetLeaderPainter extends CustomPainter {
  const _SceneSheetLeaderPainter({
    required this.placed,
    required this.overrides,
    required this.canvasSize,
  });

  final List<PlacedSceneWordLabel> placed;
  final Map<String, Offset> overrides;
  final Size canvasSize;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = const Color(0xCCF97316)
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;
    final Paint dot = Paint()..color = const Color(0xCCF97316);
    for (final PlacedSceneWordLabel item in placed) {
      final Offset? override = overrides[item.label.word];
      final Offset center = override == null
          ? item.rect.center
          : Offset(
              override.dx * canvasSize.width,
              override.dy * canvasSize.height,
            );
      final double dx = center.dx - item.anchor.dx;
      final double dy = center.dy - item.anchor.dy;
      if (dx * dx + dy * dy <= 28 * 28) continue;
      canvas.drawLine(item.anchor, center, paint);
      canvas.drawCircle(item.anchor, 2.4, dot);
    }
  }

  @override
  bool shouldRepaint(covariant _SceneSheetLeaderPainter oldDelegate) {
    return oldDelegate.placed != placed ||
        oldDelegate.overrides != overrides ||
        oldDelegate.canvasSize != canvasSize;
  }
}

class _FloatingWordChip extends StatelessWidget {
  const _FloatingWordChip({
    required this.label,
    required this.showPhonetic,
    required this.saved,
    required this.saving,
    this.onTap,
  });

  final SceneWordLabel label;
  final bool showPhonetic;
  final bool saved;
  final bool saving;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      elevation: 6,
      shadowColor: const Color(0x44000000),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    label.word,
                    style: const TextStyle(
                      color: Color(0xFF111827),
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (showPhonetic && label.phonetic.isNotEmpty)
                    Text(
                      label.phonetic,
                      style: const TextStyle(
                        color: Color(0xFF6B7280),
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  if (label.chinese.isNotEmpty)
                    Text(
                      label.chinese,
                      style: const TextStyle(
                        color: Color(0xFF374151),
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  Text(
                    saved ? '已收藏' : '点击收藏',
                    style: TextStyle(
                      color: saved
                          ? const Color(0xFFD97706)
                          : const Color(0xFF6D28D9),
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 8),
              if (saving)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                Icon(
                  saved ? Icons.star_rounded : Icons.star_border_rounded,
                  size: 20,
                  color: saved
                      ? const Color(0xFFF59E0B)
                      : const Color(0xFF9CA3AF),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CorpusStrip extends StatelessWidget {
  const _CorpusStrip({required this.labels});

  final List<SceneWordLabel> labels;

  List<Map<String, dynamic>> _cards() {
    final List<Map<String, dynamic>> out = <Map<String, dynamic>>[];
    for (final SceneWordLabel label in labels) {
      if (!label.hasCorpus) continue;
      final List<dynamic> examples =
          (label.corpus['video_examples'] as List<dynamic>?) ?? const [];
      if (examples.isEmpty) continue;
      final List<dynamic> related =
          (label.corpus['video_related'] as List<dynamic>?) ?? const [];
      out.add(<String, dynamic>{
        'label': label,
        'examples': examples,
        'related': related,
      });
      if (out.length >= 2) break;
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final List<Map<String, dynamic>> cards = _cards();
    if (cards.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 116,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        itemCount: cards.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (BuildContext context, int index) {
          final Map<String, dynamic> card = cards[index];
          final SceneWordLabel label = card['label'] as SceneWordLabel;
          final List<dynamic> examples =
              card['examples'] as List<dynamic>;
          final List<dynamic> related =
              card['related'] as List<dynamic>;
          final Map<String, dynamic> first =
              examples.first is Map
                  ? Map<String, dynamic>.from(examples.first as Map)
                  : const <String, dynamic>{};
          final String en = '${first['en'] ?? ''}'.trim();
          final String zh = '${first['zh'] ?? ''}'.trim();
          final String media = '${first['media'] ?? ''}'.trim();
          final double start =
              (first['start'] as num?)?.toDouble() ?? 0.0;
          final String relatedText = related
              .map((dynamic r) => r is Map ? '${r['item_tag'] ?? ''}'.trim() : '')
              .where((String w) => w.isNotEmpty)
              .take(3)
              .join(' / ');
          return Container(
            width: 250,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.16),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  label.chinese.isEmpty
                      ? label.word
                      : '${label.word} · ${label.chinese}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                if (en.isNotEmpty)
                  Text(
                    zh.isEmpty ? en : '$en（$zh）',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.9),
                      fontSize: 12,
                      height: 1.35,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                const SizedBox(height: 4),
                if (media.isNotEmpty)
                  Text(
                    start > 0 ? '$media · ${start.toStringAsFixed(0)}s' : media,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.55),
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                if (relatedText.isNotEmpty)
                  Text(
                    '同场景：$relatedText',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.65),
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _ToolChip extends StatelessWidget {
  const _ToolChip({
    required this.label,
    this.onTap,
    this.active = false,
    this.emphasized = false,
  });

  final String label;
  final VoidCallback? onTap;
  final bool active;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final Color bg = emphasized
        ? const Color(0xFF6D28D9)
        : (active
              ? const Color(0xFF4C1D95)
              : Colors.white.withValues(alpha: 0.12));
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Text(
              label,
              style: TextStyle(
                color: Colors.white.withValues(
                  alpha: onTap == null ? 0.45 : 0.95,
                ),
                fontWeight: FontWeight.w800,
                fontSize: 13,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
