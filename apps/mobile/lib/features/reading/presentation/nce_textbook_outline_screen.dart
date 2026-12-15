import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../words/presentation/syllabus_book_browse_screen.dart';
import '../domain/nce_lesson_titles.dart';
import '../domain/nce_textbook_catalog.dart';
import 'reading_book_cover.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';

/// Unit / lesson outline for one 新概念英语 book (authorized text when ingested).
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
  NceLessonTitleIndex _titles = NceLessonTitleIndex.empty();
  bool _loadingTitles = true;

  @override
  void initState() {
    super.initState();
    _unitIndex = 1;
    unawaited(_loadTitles());
  }

  NceTextbookBook get book => widget.book;

  Future<void> _loadTitles() async {
    final NceLessonTitleIndex index = await loadNceLessonTitleIndex();
    if (!mounted) return;
    setState(() {
      _titles = index;
      _loadingTitles = false;
    });
  }

  List<NceTextbookLessonMeta> get _allLessons => book.lessons(_titles);

  List<NceTextbookLessonMeta> get _lessonsInUnit {
    return _allLessons
        .where((NceTextbookLessonMeta l) => l.unitIndex == _unitIndex)
        .toList(growable: false);
  }

  int get _withTextCount => _titles.withTextCount(book.bookNumber);

  Future<void> _openVocab() async {
    await context.push(syllabusBookBrowseRoute(book.syllabusBookId));
  }

  Future<void> _openBand() async {
    await context.push(syllabusBookBrowseRoute(book.bandId));
  }

  Future<void> _openLessonPlayer(NceTextbookLessonMeta lesson) async {
    final String title = Uri.encodeComponent(lesson.title);
    await context.push(
      '/reading/nce-player'
      '?docId=${Uri.encodeComponent(lesson.playerDocId)}'
      '&title=$title',
    );
  }

  void _onLesson(NceTextbookLessonMeta lesson) {
    if (lesson.hasText) {
      unawaited(_openLessonPlayer(lesson));
      return;
    }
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
                  'Unit ${lesson.unitIndex} · 本课正文尚未入库（源文件缺页或待补第三册）',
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
        leading: secondaryBackLeading(context),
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
                      '${book.lessonCount} 课 · ${book.unitCount} 单元 · ${book.level}'
                      '${_loadingTitles ? '' : ' · 已入库 $_withTextCount 课'}',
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
              kNceAuthorizedNotice,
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
                  onSelected: (_) =>
                      setState(() => _unitIndex = unit.unitIndex),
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
          if (_loadingTitles)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(child: CircularProgressIndicator()),
            )
          else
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
                    lesson.subtitle,
                    style: TextStyle(color: AppDesignTokens.textSecondary),
                  ),
                  trailing: Icon(
                    lesson.hasText
                        ? Icons.play_circle_outline_rounded
                        : Icons.chevron_right_rounded,
                    color: lesson.hasText
                        ? AppDesignTokens.navAccent
                        : AppDesignTokens.textSecondary,
                  ),
                  onTap: () => _onLesson(lesson),
                ),
              ),
        ],
      ),
    );
  }
}
