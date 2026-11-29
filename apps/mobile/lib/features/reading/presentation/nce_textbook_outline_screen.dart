import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../words/presentation/syllabus_book_browse_screen.dart';
import '../domain/nce_textbook_catalog.dart';
import 'reading_book_cover.dart';

/// Unit / lesson outline for one 新概念英语 book (metadata only).
class NceTextbookOutlineScreen extends StatefulWidget {
  const NceTextbookOutlineScreen({
    required this.book,
    super.key,
  });

  final NceTextbookBook book;

  @override
  State<NceTextbookOutlineScreen> createState() =>
      _NceTextbookOutlineScreenState();
}

class _NceTextbookOutlineScreenState extends State<NceTextbookOutlineScreen> {
  late int _unitIndex;

  @override
  void initState() {
    super.initState();
    _unitIndex = 1;
  }

  NceTextbookBook get book => widget.book;

  List<NceTextbookLessonMeta> get _lessonsInUnit {
    return book.lessons
        .where((NceTextbookLessonMeta l) => l.unitIndex == _unitIndex)
        .toList(growable: false);
  }

  Future<void> _openVocab() async {
    await context.push(syllabusBookBrowseRoute(book.syllabusBookId));
  }

  Future<void> _openDemoPlayer() async {
    await context.push(
      '/reading/nce-player?demo=1&title=${Uri.encodeComponent(book.titleZh)}',
    );
  }

  Future<void> _openBand() async {
    await context.push(syllabusBookBrowseRoute(book.bandId));
  }

  void _onLesson(NceTextbookLessonMeta lesson) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppDesignTokens.appWhite,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (BuildContext sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '${book.titleZh} · ${lesson.title}',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                    color: AppDesignTokens.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Unit ${lesson.unitIndex} · 占位课次（无正文）',
                  style: TextStyle(
                    color: AppDesignTokens.textSecondary,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 16),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    Icons.menu_book_rounded,
                    color: AppDesignTokens.navAccent,
                  ),
                  title: const Text('打开配套词书'),
                  subtitle: const Text('Vault 词表 · 可背可复习'),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    unawaited(_openVocab());
                  },
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    Icons.graphic_eq_rounded,
                    color: AppDesignTokens.navAccent,
                  ),
                  title: const Text('句子点读演示'),
                  subtitle: const Text('通用 demo · 非官方课文'),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    unawaited(_openDemoPlayer());
                  },
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    Icons.upload_file_rounded,
                    color: AppDesignTokens.navAccent,
                  ),
                  title: const Text('去阅读导入课文'),
                  subtitle: const Text('导入你有权使用的 TXT / EPUB / PDF'),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    context.push('/reading');
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<NceTextbookUnit> units = book.units;
    final List<NceTextbookLessonMeta> lessons = _lessonsInUnit;

    return Scaffold(
      backgroundColor: AppDesignTokens.softWhite,
      appBar: AppBar(
        backgroundColor: AppDesignTokens.softWhite,
        title: Text(book.titleZh),
        actions: <Widget>[
          TextButton(
            onPressed: () => unawaited(_openVocab()),
            child: const Text('词书'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              SizedBox(
                width: 110,
                child: ReadingBookCover(
                  standing: true,
                  title: book.titleZh,
                  subtitle: book.volumeLabel,
                  level: book.level,
                  paletteIndex: book.bookNumber + 1,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      book.titleEn,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: AppDesignTokens.textPrimary,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${book.cefrHint}\n'
                      '${book.lessonCount} 课 · ${book.unitCount} 单元 · ${book.level}',
                      style: TextStyle(
                        color: AppDesignTokens.textSecondary,
                        height: 1.45,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: <Widget>[
                        FilledButton.tonal(
                          onPressed: () => unawaited(_openVocab()),
                          child: const Text('配套词书'),
                        ),
                        OutlinedButton(
                          onPressed: () => unawaited(_openBand()),
                          child: const Text('适配词表'),
                        ),
                        OutlinedButton(
                          onPressed: () => unawaited(_openDemoPlayer()),
                          child: const Text('点读演示'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppDesignTokens.appWhite,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppDesignTokens.borderGray),
            ),
            child: Text(
              kNceCopyrightNotice,
              style: TextStyle(
                fontSize: 12,
                height: 1.45,
                color: AppDesignTokens.textSecondary,
              ),
            ),
          ),
          const SizedBox(height: 18),
          Text(
            '单元',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              color: AppDesignTokens.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final NceTextbookUnit unit in units)
                ChoiceChip(
                  label: Text('${unit.label} · ${unit.rangeLabel}'),
                  selected: _unitIndex == unit.unitIndex,
                  onSelected: (_) => setState(() => _unitIndex = unit.unitIndex),
                ),
            ],
          ),
          const SizedBox(height: 18),
          Text(
            'Unit $_unitIndex · ${lessons.length} 课',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w900,
              color: AppDesignTokens.textPrimary,
            ),
          ),
          const SizedBox(height: 10),
          for (final NceTextbookLessonMeta lesson in lessons)
            Card(
              color: AppDesignTokens.appWhite,
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                title: Text(
                  lesson.title,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppDesignTokens.textPrimary,
                  ),
                ),
                subtitle: Text(
                  '占位 · 点开可跳转词书 / 点读演示 / 导入',
                  style: TextStyle(color: AppDesignTokens.textSecondary),
                ),
                trailing: Icon(
                  Icons.chevron_right_rounded,
                  color: AppDesignTokens.textSecondary,
                ),
                onTap: () => _onLesson(lesson),
              ),
            ),
        ],
      ),
    );
  }
}
