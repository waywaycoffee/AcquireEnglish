import 'package:flutter/material.dart';
import '../../data/grammar_level_models.dart';
import 'grammar_lesson_text.dart';

typedef _Slide = ({
  String title,
  String label,
  String text,
  String translation,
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
        (char == '\n' || (line.length >= 48 && '。！？；'.contains(char)))) {
      if (line.toString().trim().isNotEmpty) yield line.toString().trim();
      line.clear();
    }
  }
  if (line.toString().trim().isNotEmpty) yield line.toString().trim();
}

List<_Slide> _pages(TeachCard card) {
  final List<_Slide> pages = <_Slide>[];
  final String title = card.title;
  for (final String part in _sections(card.bodyMd)) {
    pages.add((title: title, label: '讲解', text: part, translation: ''));
  }
  for (final ({String en, String zh}) ex in card.examples) {
    if (ex.en.trim().isEmpty && ex.zh.trim().isEmpty) continue;
    pages.add((
      title: title,
      label: '例句',
      text: ex.en.trim().isEmpty ? ex.zh : ex.en,
      translation: ex.en.trim().isEmpty ? '' : ex.zh.trim(),
    ));
  }
  for (final String part in _sections(card.pitfall ?? '')) {
    pages.add((title: title, label: '易错点', text: part, translation: ''));
  }
  if (pages.isEmpty) {
    pages.add((
      title: card.title,
      label: '讲解',
      text: '点右上角的书本查看知识讲解。',
      translation: '',
    ));
  }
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
            padding: EdgeInsets.all(wide ? 42 : 22),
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
                  margin: const EdgeInsets.symmetric(vertical: 20),
                  width: 52,
                  height: 3,
                  color: const Color(0xffffdf93),
                ),
                GrammarLessonText(
                  page.text,
                  style: TextStyle(
                    fontSize:
                        (wide ? 24.0 : 19.0) + (page.label == '例句' ? 6 : 0),
                    height: 1.65,
                    color: page.label == '易错点'
                        ? const Color(0xffffc5ad)
                        : Colors.white,
                  ),
                ),
                if (page.translation.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 16),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xffa3e8cc),
                    ),
                    onPressed: () => setState(() => reveal = !reveal),
                    icon: const Icon(Icons.translate_rounded),
                    label: Text(reveal ? '收起译文' : '查看译文'),
                  ),
                  if (reveal)
                    Text(
                      page.translation,
                      style: const TextStyle(
                        fontSize: 18,
                        height: 1.5,
                        color: Colors.white,
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
