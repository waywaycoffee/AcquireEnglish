import 'package:flutter/material.dart';
import '../../data/grammar_level_models.dart';
import 'grammar_lesson_text.dart';

typedef _Example = ({String en, String zh});

class _Slide {
  _Slide(this.title, this.text);
  final String title;
  final String text;
  final List<_Example> examples = <_Example>[];
  String note = '';
  String get label => text.isNotEmpty
      ? '讲解'
      : examples.isNotEmpty
      ? '例句'
      : '易错点';
  int get weight =>
      _weight(text) +
      examples.fold<int>(0, (int n, _Example e) => n + _weight(e.en) + 18);
}

// English occupies less horizontal space. Charge short lines at least one row.
int _weight(String text) => text.isEmpty
    ? 0
    : text.split('\n').fold<int>(0, (int n, String line) {
        final int units = line.runes.fold<int>(
          0,
          (int sum, int c) => sum + (c < 128 ? 1 : 2),
        );
        return n + (units < 26 ? 26 : units);
      });

Iterable<String> _sections(String body) sync* {
  final StringBuffer line = StringBuffer();
  String marker = '';
  for (final RegExpMatch token in RegExp(
    r'\*\*|~~|\x60|[\s\S]',
    unicode: true,
  ).allMatches(body)) {
    final String char = token[0]!;
    line.write(char);
    if (const <String>['**', '~~', '`'].contains(char)) {
      if (marker.isEmpty) {
        marker = char;
      } else if (marker == char) {
        marker = '';
      }
    }
    if (marker.isEmpty &&
        (char == '\n' || (line.length >= 80 && '。！？'.contains(char)))) {
      if (line.toString().trim().isNotEmpty) yield line.toString().trim();
      line.clear();
    }
  }
  if (line.toString().trim().isNotEmpty) yield line.toString().trim();
}

List<_Slide> _pages(TeachCard card) {
  final List<_Slide> pages = <_Slide>[];
  final List<String> lines = <String>[];
  void flush() {
    if (lines.isEmpty) return;
    pages.add(_Slide(card.title, lines.join('\n')));
    lines.clear();
  }

  // Keep short introductions with their list, and start a fresh board
  // for a new heading with its own examples.
  final RegExp bullet = RegExp(r'^(?:[-•]|\d+[.、])\s*');
  final RegExp heading = RegExp(r'^\*\*\d+[.、]');
  for (final String paragraph in card.bodyMd.split(
    RegExp(r'\r?\n[ \t]*\r?\n'),
  )) {
    final List<String> group = _sections(paragraph).toList();
    if (group.isEmpty) continue;
    final bool introduced =
        lines.isNotEmpty && RegExp(r'[:：]$').hasMatch(lines.last);
    if (!introduced &&
        (heading.hasMatch(group.first) ||
            (group.length > 1 &&
                !bullet.hasMatch(group.first) &&
                group.first.startsWith('**')) ||
            _weight(lines.join('\n')) + _weight(group.join('\n')) > 210)) {
      flush();
    }
    for (final String part in group) {
      if (lines.length >= 2 &&
          !RegExp(r'[:：]$').hasMatch(lines.last) &&
          _weight(lines.join('\n')) + _weight(part) > 235) {
        flush();
      }
      lines.add(part);
    }
  }
  flush();
  final List<_Example> examples = card.examples
      .where((_Example e) => e.en.trim().isNotEmpty || e.zh.trim().isNotEmpty)
      .toList();
  for (final _Example ex in examples) {
    final String en = ex.en.trim();
    final String zh = ex.zh.trim();
    final _Example example = (
      en: en.isEmpty ? zh : en,
      zh: en.isEmpty ? '' : zh,
    );
    if (pages.isEmpty ||
        pages.last.examples.length >= 3 ||
        pages.last.weight + _weight(example.en) + 18 > 220) {
      pages.add(_Slide(card.title, ''));
    }
    pages.last.examples.add(example);
  }
  final String note = card.pitfall?.trim() ?? '';
  if (note.isNotEmpty && !note.startsWith('TODO')) {
    if (pages.isEmpty || pages.last.weight + _weight(note) > 260) {
      pages.add(_Slide(card.title, ''));
    }
    pages.last.note = note;
  }
  if (pages.isEmpty) pages.add(_Slide(card.title, '点右上角的书本查看知识讲解。'));
  return pages;
}

class GrammarBoard extends StatefulWidget {
  const GrammarBoard({super.key, required this.card, required this.busy});
  final TeachCard card;
  final bool busy;

  @override
  State<GrammarBoard> createState() => _GrammarBoardState();
}

class _GrammarBoardState extends State<GrammarBoard> {
  final PageController controller = PageController();
  int index = 0;
  late final List<_Slide> pages = _pages(widget.card);
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void move(int delta) {
    final int target = index + delta;
    if (MediaQuery.disableAnimationsOf(context)) {
      controller.jumpToPage(target);
      return;
    }
    controller.animateToPage(
      target,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool last = index == pages.length - 1;
    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 800),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
            child: Column(
              children: <Widget>[
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(22),
                    child: ColoredBox(
                      color: const Color(0xff103c36),
                      child: Column(
                        children: <Widget>[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(14, 4, 6, 0),
                            child: Row(
                              children: <Widget>[
                                const Icon(
                                  Icons.edit_outlined,
                                  color: Color(0xffa3e8cc),
                                  size: 18,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  pages[index].label,
                                  style: const TextStyle(
                                    color: Color(0xffa3e8cc),
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const Spacer(),
                                if (pages.length > 1)
                                  IconButton(
                                    tooltip: '上一页',
                                    color: Colors.white,
                                    disabledColor: Colors.white30,
                                    onPressed: index == 0 || widget.busy
                                        ? null
                                        : () => move(-1),
                                    icon: const Icon(Icons.chevron_left),
                                  ),
                                Text(
                                  '${index + 1} / ${pages.length}',
                                  style: const TextStyle(color: Colors.white70),
                                ),
                                if (pages.length > 1)
                                  IconButton(
                                    tooltip: '下一页',
                                    color: Colors.white,
                                    disabledColor: Colors.white30,
                                    onPressed: last || widget.busy
                                        ? null
                                        : () => move(1),
                                    icon: const Icon(Icons.chevron_right),
                                  ),
                              ],
                            ),
                          ),
                          Expanded(
                            child: PageView.builder(
                              controller: controller,
                              physics: widget.busy
                                  ? const NeverScrollableScrollPhysics()
                                  : null,
                              itemCount: pages.length,
                              onPageChanged: (int i) =>
                                  setState(() => index = i),
                              itemBuilder: (_, int i) => _Sheet(pages[i]),
                            ),
                          ),
                          LinearProgressIndicator(
                            value: (index + 1) / pages.length,
                            color: const Color(0xff91e6be),
                            backgroundColor: Colors.white12,
                            minHeight: 5,
                          ),
                        ],
                      ),
                    ),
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

class _Sheet extends StatefulWidget {
  const _Sheet(this.slide);
  final _Slide slide;
  @override
  State<_Sheet> createState() => _SheetState();
}

class _SheetState extends State<_Sheet> {
  bool reveal = false;
  @override
  Widget build(BuildContext context) {
    final _Slide page = widget.slide;
    final bool wide = MediaQuery.sizeOf(context).width >= 700;
    return LayoutBuilder(
      builder: (_, BoxConstraints bounds) => SingleChildScrollView(
        primary: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: bounds.maxHeight),
          child: Padding(
            padding: EdgeInsets.all(wide ? 32 : 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                GrammarLessonText(
                  page.title,
                  style: TextStyle(
                    color: const Color(0xffffdf93),
                    fontWeight: FontWeight.w800,
                    fontSize: wide ? 30 : 23,
                    height: 1.35,
                  ),
                ),
                Container(
                  margin: const EdgeInsets.symmetric(vertical: 12),
                  width: 52,
                  height: 3,
                  color: const Color(0xffffdf93),
                ),
                if (page.text.isNotEmpty)
                  GrammarLessonText(
                    page.text,
                    style: TextStyle(
                      fontSize: wide ? 23 : 18,
                      height: 1.5,
                      color: Colors.white,
                    ),
                  ),
                for (final _Example ex in page.examples)
                  Container(
                    margin: const EdgeInsets.only(top: 12),
                    padding: const EdgeInsets.only(left: 12),
                    decoration: const BoxDecoration(
                      border: Border(
                        left: BorderSide(color: Color(0xff78cbb4), width: 3),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        GrammarLessonText(
                          ex.en,
                          style: TextStyle(
                            fontSize: wide ? 24 : 20,
                            height: 1.35,
                            color: const Color(0xffcafaec),
                          ),
                        ),
                        if (reveal && ex.zh.isNotEmpty)
                          GrammarLessonText(
                            ex.zh,
                            style: const TextStyle(
                              fontSize: 16,
                              height: 1.5,
                              color: Colors.white70,
                            ),
                          ),
                      ],
                    ),
                  ),
                if (page.examples.any((_Example e) => e.zh.isNotEmpty))
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xffa3e8cc),
                    ),
                    onPressed: () => setState(() => reveal = !reveal),
                    icon: const Icon(Icons.translate_rounded, size: 18),
                    label: Text(reveal ? '收起译文' : '查看译文'),
                  ),
                if (page.note.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: GrammarLessonText(
                      '${page.label == "易错点" ? "" : "**易错点**  "}${page.note}',
                      style: TextStyle(
                        fontSize: wide ? 20 : 17,
                        height: 1.45,
                        color: const Color(0xffffc5ad),
                      ),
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
