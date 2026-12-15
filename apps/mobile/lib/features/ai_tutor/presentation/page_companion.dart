import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../digital_human/presentation/guided_lesson_layer.dart';
import '../../reading/domain/companion_review.dart';
import '../../reading/domain/tap_picture_book.dart';
import '../../reading/presentation/tapbook_companion_screen.dart';
import '../../reading/presentation/reading_companion_screen.dart';

/// Media and card screens supply the current unit, including non-text content.
abstract interface class CompanionSource {
  Future<CompanionPassage> prepareCompanion();
}

class CompanionPassage {
  const CompanionPassage(
    this.title,
    this.text, {
    this.type = 'chunk',
    this.id = '',
    this.page,
    this.book,
    this.bookIndex = 0,
    this.level = '',
  });
  final String title;
  final String text;
  final String type;
  final String id;
  final CompanionPage? page;
  final TapPictureBookMedia? book;
  final int bookIndex;
  final String level;
}

/// Only inspect the active page when the user asks for a lesson. The learner
/// reviews the excerpt locally before anything is sent to a tutor.
Future<CompanionPassage> currentCompanionPassage(BuildContext page) async {
  final Object? owner = ModalRoute.of(page)?.settings.arguments;
  if (owner is CompanionSource) return owner.prepareCompanion();
  CompanionSource? source;
  final Map<String, Offset> lines = <String, Offset>{};
  final Rect screen = Offset.zero & MediaQuery.sizeOf(page);
  final RegExp english = RegExp(r'[a-zA-Z]{2,}');
  final RegExp privateText = RegExp(
    r'@|https?://|www\.|\d{7,}|用户\d+|^Good (morning|afternoon|evening),',
    caseSensitive: false,
  );
  void visit(Element element) {
    if (source != null) return;
    final Widget widget = element.widget;
    if (widget is EditableText ||
        widget is TextField ||
        widget is NavigationBar ||
        widget is BottomNavigationBar ||
        widget is Offstage && widget.offstage ||
        widget is Opacity && widget.opacity == 0 ||
        widget is TickerMode && !widget.enabled ||
        widget is ModalBarrier) {
      return;
    }
    if (widget is Visibility && !widget.visible) return;
    if (element is StatefulElement && element.state is CompanionSource) {
      source = element.state as CompanionSource;
      return;
    }
    if (widget is RichText) {
      final RenderObject? render = element.findRenderObject();
      if (render is! RenderParagraph || !render.attached || !render.hasSize) {
        return;
      }
      final Rect bounds = render.localToGlobal(Offset.zero) & render.size;
      if (!bounds.overlaps(screen)) return;
      final String text = widget.text
          .toPlainText(
            includeSemanticsLabels: false,
            includePlaceholders: false,
          )
          .trim();
      if (!english.hasMatch(text) ||
          privateText.hasMatch(text) ||
          text == 'AE' ||
          text == 'AcquireEnglish' ||
          text == "Let's keep building your English edge.")
        return;
      // A single scrolling paragraph may contain an entire chapter.
      final int start = bounds.top < 0
          ? render.getPositionForOffset(Offset(0, -bounds.top)).offset
          : 0;
      final int end = bounds.bottom > screen.bottom
          ? render
                .getPositionForOffset(
                  Offset(render.size.width, screen.bottom - bounds.top),
                )
                .offset
          : text.length;
      if (start >= end || start >= text.length) return;
      final String line = text
          .substring(start, end.clamp(start, text.length))
          .trim();
      if (line.isNotEmpty) lines.putIfAbsent(line, () => bounds.topLeft);
      return;
    }
    element.visitChildElements(visit);
  }

  page.visitChildElements(visit);
  if (source != null) return source!.prepareCompanion();
  final entries = lines.entries.toList()
    ..sort((a, b) => a.value.dy.compareTo(b.value.dy));
  return CompanionPassage('当前页面', entries.map((e) => e.key).join('\n'));
}

enum _Lesson { ask, talk, guide, practice }

Future<void> showPageCompanion(BuildContext page) async {
  final CompanionPassage material;
  try {
    material = await currentCompanionPassage(page);
  } catch (_) {
    if (page.mounted)
      ScaffoldMessenger.maybeOf(
        page,
      )?.showSnackBar(const SnackBar(content: Text('暂时无法读取当前内容，请稍后再试')));
    return;
  }
  if (!page.mounted || ModalRoute.of(page)?.isCurrent == false) return;
  final choice = await showModalBottomSheet<(_Lesson, String)>(
    context: page,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _LessonPicker(material),
  );
  if (choice == null || !page.mounted) return;
  final (mode, text) = choice;
  final String id = companionKey([material.type, material.id, text]);
  if (mode == _Lesson.ask) {
    final original = material.book;
    final current = TapPicturePage(
      index: material.page?.number ?? 1,
      imageUrl: material.page?.imageUrl ?? '',
      enText: text,
      zhText: '',
      words: const [],
    );
    final pages = original == null ? [current] : [...original.pages];
    pages[material.bookIndex] = current;
    await Navigator.of(page).push<void>(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/companion/practice'),
        builder: (_) => TapbookCompanionScreen(
          materialType: material.type,
          initialPageIndex: material.bookIndex,
          book: TapPictureBookMedia(
            bookId: original?.bookId ?? id,
            title: material.title,
            level: material.level,
            coverUrl: original?.coverUrl ?? '',
            pages: pages,
          ),
        ),
      ),
    );
  } else if (mode == _Lesson.guide) {
    await showGuidedLessonLayer(
      page,
      materialType: material.type,
      materialId: id,
      words: companionWords(text).take(12).toList(),
      extraContext:
          '围绕下面的学习材料，用简短中文讲解一个要点，示范英文并邀请跟读，再根据原文提问。单词或短语请配生活例句。\n$text',
    );
  } else {
    await openCompanionPractice(
      page,
      material.id,
      material.title,
      text,
      type: material.type,
      page: material.page,
      level: material.level,
      conversation: mode == _Lesson.talk,
    );
  }
}

class _LessonPicker extends StatefulWidget {
  const _LessonPicker(this.material);
  final CompanionPassage material;
  @override
  State<_LessonPicker> createState() => _LessonPickerState();
}

class _LessonPickerState extends State<_LessonPicker> {
  late String text = String.fromCharCodes(
    widget.material.text.trim().runes.take(2000),
  );
  @override
  Widget build(BuildContext context) {
    Widget action(_Lesson mode, IconData icon, String title, String detail) =>
        ListTile(
          leading: Icon(icon),
          title: Text(title),
          subtitle: Text(detail),
          enabled: text.trim().isNotEmpty,
          onTap: () => Navigator.pop(context, (mode, text.trim())),
        );
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '数字人伴读 · ${widget.material.title}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              TextFormField(
                initialValue: text,
                minLines: 2,
                maxLines: 4,
                maxLength: 2000,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  labelText: '学习内容',
                  hintText: '输入想学的单词、句子或文章',
                ),
                onChanged: (value) => setState(() => text = value),
              ),
              action(
                _Lesson.ask,
                Icons.question_answer_outlined,
                '随时问伴读',
                '边看原文边提问，拖动老师窗口调整位置',
              ),
              action(
                _Lesson.talk,
                Icons.forum_outlined,
                '和外教一起读',
                '自由提问、说想法，不打分',
              ),
              action(
                _Lesson.guide,
                Icons.record_voice_over_outlined,
                '数字人精讲',
                '听讲解、跟读、做练习',
              ),
              action(
                _Lesson.practice,
                Icons.school_outlined,
                '外教练习',
                '口述或打字作答，听反馈、练发音',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
