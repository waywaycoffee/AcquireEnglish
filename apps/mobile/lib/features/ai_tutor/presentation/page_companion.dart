import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../reading/presentation/reading_companion_screen.dart';

export '../../reading/presentation/widgets/companion_page.dart' show CompanionPage;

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
    this.level = '',
  });
  final String title;
  final String text;
  final String type;
  final String id;
  final CompanionPage? page;
  final CompanionBook? book;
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

/// Open the shared companion page: current content stays in the small card.
Future<void> openCompanionPassage(
  BuildContext context,
  CompanionPassage material,
) {
  final String text = material.text.trim();
  if (text.isEmpty && material.page?.hasPicture != true) {
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(const SnackBar(content: Text('这一页还没有可以一起读的内容')));
    return Future<void>.value();
  }
  return openCompanionPractice(
    context,
    material.id,
    material.title,
    text,
    type: material.type,
    page: material.page,
    book: material.book,
    level: material.level,
    conversation: true,
  );
}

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
  await openCompanionPassage(page, material);
}
