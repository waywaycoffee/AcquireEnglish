import 'package:flutter/material.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';
import '../data/tap_picture_book_export_service.dart';
import '../domain/tap_picture_book.dart';
import '../domain/tap_picture_book_export.dart';

/// Bottom sheet: 导出绘本 / 导出知识点 / 导出题目 (no subtitle export).
Future<void> showTapPictureBookExportSheet({
  required BuildContext context,
  required TapPictureBookMedia book,
  TapPictureBookExportService? service,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppDesignTokens.appWhite,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (BuildContext ctx) {
      return _TapPictureBookExportSheet(
        book: book,
        service: service ?? TapPictureBookExportService(),
      );
    },
  );
}

class _TapPictureBookExportSheet extends StatefulWidget {
  const _TapPictureBookExportSheet({
    required this.book,
    required this.service,
  });

  final TapPictureBookMedia book;
  final TapPictureBookExportService service;

  @override
  State<_TapPictureBookExportSheet> createState() =>
      _TapPictureBookExportSheetState();
}

class _TapPictureBookExportSheetState extends State<_TapPictureBookExportSheet> {
  TapPictureBookExportKind? _busyKind;

  Future<void> _export(TapPictureBookExportKind kind) async {
    if (_busyKind != null) return;
    setState(() => _busyKind = kind);
    try {
      final TapPictureBookExportFile file =
          await widget.service.build(widget.book, kind);
      if (!mounted) return;
      final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
      final RenderBox? box = context.findRenderObject() as RenderBox?;
      await widget.service.share(
        file,
        origin: box == null
            ? null
            : box.localToGlobal(Offset.zero) & box.size,
        subject: '${kind.label} · ${widget.book.title}',
      );
      if (!mounted) return;
      Navigator.of(context).maybePop();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            '已准备${kind.label}',
            style: TextStyle(color: AppDesignTokens.textPrimary),
          ),
          backgroundColor: AppDesignTokens.appWhite,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '导出失败：$e',
            style: TextStyle(color: AppDesignTokens.textPrimary),
          ),
          backgroundColor: AppDesignTokens.appWhite,
        ),
      );
    } finally {
      if (mounted) setState(() => _busyKind = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              '导出',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: AppDesignTokens.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '从本绘本生成可分享文件，不导出字幕时间轴。',
              style: TextStyle(
                fontSize: 13,
                height: 1.4,
                color: AppDesignTokens.textSecondary,
              ),
            ),
            const SizedBox(height: 12),
            for (final TapPictureBookExportKind kind
                in TapPictureBookExportKind.values)
              _ExportOptionTile(
                kind: kind,
                prepared: widget.book.preparedCourse != null,
                busy: _busyKind == kind,
                enabled: _busyKind == null,
                onTap: () => _export(kind),
              ),
            const SizedBox(height: 8),
            TextButton(
              onPressed:
                  _busyKind == null ? () => Navigator.of(context).pop() : null,
              child: Text(
                '收起',
                style: TextStyle(color: AppDesignTokens.textSecondary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ExportOptionTile extends StatelessWidget {
  const _ExportOptionTile({
    required this.kind,
    required this.prepared,
    required this.onTap,
    required this.busy,
    required this.enabled,
  });

  final TapPictureBookExportKind kind;
  final bool prepared;
  final VoidCallback onTap;
  final bool busy;
  final bool enabled;

  IconData get _icon => switch (kind) {
        TapPictureBookExportKind.book => Icons.menu_book_rounded,
        TapPictureBookExportKind.knowledge => Icons.lightbulb_outline_rounded,
        TapPictureBookExportKind.quiz => Icons.quiz_outlined,
      };

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: AppDesignTokens.softGray,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: enabled ? onTap : null,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
            child: Row(
              children: <Widget>[
                Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppDesignTokens.navAccentSoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: busy
                      ? SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppDesignTokens.navAccent,
                          ),
                        )
                      : Icon(_icon, color: AppDesignTokens.navAccent, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        prepared && kind == TapPictureBookExportKind.knowledge
                            ? '导出整本教案与知识点'
                            : kind.label,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppDesignTokens.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        prepared && kind == TapPictureBookExportKind.knowledge
                            ? '双语提问 · 原文提示 · 课后复述 · PDF / TXT'
                            : kind.subtitle,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.35,
                          color: AppDesignTokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  color: AppDesignTokens.textSecondary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
