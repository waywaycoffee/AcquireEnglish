import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../domain/grammar_graph.dart';

/// 语法「课件模式」：固定版面、一页一个要点，不再把知识点挤成一段小字。
///
/// 设计约束：
/// - 每页只放一件事（本节要点一句话 / 一个例句），字号不随屏幕缩到看不清；
/// - 版面固定，页内不滚动，文字放不下时先自动缩字号，仍放不下就拆成下一张「续」；
/// - 翻页只有三种方式：左右滑动、左右按钮、键盘方向键，另外支持点击画面左右三分之一。
class GrammarCoursewareScreen extends StatefulWidget {
  const GrammarCoursewareScreen({
    super.key,
    required this.chapterTitle,
    required this.chapterNumber,
    this.brief = '',
    required this.sections,
    this.initialSectionIndex = 0,
  });

  final String chapterTitle;
  final int chapterNumber;
  final String brief;
  final List<GrammarGraphNode> sections;

  /// 打开时直接跳到某一节（单节课件入口用）。
  final int initialSectionIndex;

  @override
  State<GrammarCoursewareScreen> createState() =>
      _GrammarCoursewareScreenState();
}

class _GrammarCoursewareScreenState extends State<GrammarCoursewareScreen> {
  late final List<_Slide> _slides = _buildSlides();
  late final PageController _controller = PageController(
    initialPage: _firstPageOfSection(widget.initialSectionIndex),
  );
  late int _index = _controller.initialPage;

  int _firstPageOfSection(int sectionIndex) {
    if (sectionIndex <= 0) return 0;
    final int idx = _slides.indexWhere(
      (_Slide s) => s.sectionIndex == sectionIndex && s.isSectionStart,
    );
    return idx < 0 ? 0 : idx;
  }

  List<_Slide> _buildSlides() {
    final List<_Slide> slides = <_Slide>[];
    final List<GrammarGraphNode> sections = widget.sections;
    slides.add(
      _Slide(
        kind: _SlideKind.cover,
        chapterLabel: '第 ${widget.chapterNumber} 章',
        title: widget.chapterTitle,
        body: widget.brief,
        footnote: sections.isEmpty
            ? '本章暂时没有小节内容'
            : '本章 ${sections.length} 个小节 · 共 ${_countExamples(sections)} 条例证',
      ),
    );

    for (int i = 0; i < sections.length; i++) {
      final GrammarGraphNode section = sections[i];
      final List<String> chunks = _splitBody(section.definitionZh);
      if (chunks.isEmpty) {
        slides.add(
          _Slide(
            kind: _SlideKind.concept,
            sectionIndex: i,
            isSectionStart: true,
            sectionLabel: _sectionLabel(i, sections.length),
            title: section.titleZh,
            body: '这一节暂时只有例证，先看例句再回到练习。',
          ),
        );
      } else {
        for (int c = 0; c < chunks.length; c++) {
          slides.add(
            _Slide(
              kind: _SlideKind.concept,
              sectionIndex: i,
              isSectionStart: c == 0,
              sectionLabel: _sectionLabel(i, sections.length),
              title: c == 0 ? section.titleZh : '${section.titleZh}（续）',
              body: chunks[c],
              pageInSection: c + 1,
              pagesInSection: chunks.length,
            ),
          );
        }
      }

      final List<GrammarExample> examples = section.examples
          .where((GrammarExample e) => e.sentenceEn.trim().isNotEmpty)
          .take(8)
          .toList();
      for (int e = 0; e < examples.length; e++) {
        slides.add(
          _Slide(
            kind: _SlideKind.example,
            sectionIndex: i,
            sectionLabel: _sectionLabel(i, sections.length),
            title: section.titleZh,
            english: examples[e].sentenceEn,
            chinese: examples[e].sentenceZh,
            footnote: '例证 ${e + 1} / ${examples.length}',
          ),
        );
      }
    }

    if (sections.isNotEmpty) {
      slides.add(
        _Slide(
          kind: _SlideKind.recap,
          chapterLabel: '第 ${widget.chapterNumber} 章',
          title: '本章要点回看',
          bullets: <String>[
            for (final GrammarGraphNode s in sections) s.titleZh,
          ],
          footnote: '看完就用练习检验一遍，错的地方会自动回到对应小节',
        ),
      );
    }
    return slides;
  }

  int _countExamples(List<GrammarGraphNode> sections) {
    int n = 0;
    for (final GrammarGraphNode s in sections) {
      n += s.examples.where((GrammarExample e) => e.sentenceEn.trim().isNotEmpty).length;
    }
    return n;
  }

  String _sectionLabel(int index, int total) =>
      '小节 ${index + 1} / $total';

  /// 把一段定义拆成「一页两三句」的口语量；中文标点优先，英文句号兜底。
  List<String> _splitBody(String raw) {
    final String text = raw.trim();
    if (text.isEmpty) return const <String>[];
    final List<String> sentences = <String>[];
    final StringBuffer buf = StringBuffer();
    for (int i = 0; i < text.length; i++) {
      final String ch = text[i];
      buf.write(ch);
      final bool isBreak = ch == '。' || ch == '；' || ch == '！' || ch == '？';
      if (isBreak) {
        sentences.add(buf.toString().trim());
        buf.clear();
      }
    }
    final String tail = buf.toString().trim();
    if (tail.isNotEmpty) sentences.add(tail);

    final List<String> pages = <String>[];
    StringBuffer page = StringBuffer();
    for (final String s in sentences) {
      final bool wouldOverflow = page.length + s.length > 110;
      if (wouldOverflow && page.isNotEmpty) {
        pages.add(page.toString().trim());
        page = StringBuffer();
      }
      page.write(s);
    }
    if (page.isNotEmpty) pages.add(page.toString().trim());
    return pages.isEmpty ? <String>[text] : pages;
  }

  void _go(int delta) {
    final int next = (_index + delta).clamp(0, _slides.length - 1);
    if (next == _index) return;
    _controller.animateToPage(
      next,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color bg = isDark ? const Color(0xFF11130F) : const Color(0xFFF7F8F3);
    final Color card = isDark ? const Color(0xFF1B1E17) : Colors.white;

    return Shortcuts(
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.arrowRight): _NextIntent(),
        SingleActivator(LogicalKeyboardKey.arrowLeft): _PrevIntent(),
        SingleActivator(LogicalKeyboardKey.space): _NextIntent(),
        SingleActivator(LogicalKeyboardKey.escape): _CloseIntent(),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          _NextIntent: CallbackAction<_NextIntent>(
            onInvoke: (_) {
              _go(1);
              return null;
            },
          ),
          _PrevIntent: CallbackAction<_PrevIntent>(
            onInvoke: (_) {
              _go(-1);
              return null;
            },
          ),
          _CloseIntent: CallbackAction<_CloseIntent>(
            onInvoke: (_) {
              Navigator.of(context).maybePop();
              return null;
            },
          ),
        },
        child: Focus(
          autofocus: true,
          child: Scaffold(
            backgroundColor: bg,
            body: SafeArea(
              child: Column(
                children: <Widget>[
                  _DeckHeader(
                    index: _index,
                    total: _slides.length,
                    sectionLabel: _slides[_index].sectionLabel,
                    onClose: () => Navigator.of(context).maybePop(),
                  ),
                  Expanded(
                    child: PageView.builder(
                      controller: _controller,
                      itemCount: _slides.length,
                      onPageChanged: (int i) => setState(() => _index = i),
                      itemBuilder: (BuildContext context, int i) => Padding(
                        padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTapUp: (TapUpDetails d) {
                            final double w =
                                MediaQuery.sizeOf(context).width;
                            if (d.localPosition.dx < w * 0.33) {
                              _go(-1);
                            } else if (d.localPosition.dx > w * 0.67) {
                              _go(1);
                            }
                          },
                          child: _SlideView(
                            slide: _slides[i],
                            cardColor: card,
                            total: _slides.length,
                            pageIndex: i,
                          ),
                        ),
                      ),
                    ),
                  ),
                  _DeckFooter(
                    canBack: _index > 0,
                    canNext: _index < _slides.length - 1,
                    isLast: _index == _slides.length - 1,
                    onBack: () => _go(-1),
                    onNext: () => _go(1),
                    onFinish: () => Navigator.of(context).maybePop(),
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

class _NextIntent extends Intent {
  const _NextIntent();
}

class _PrevIntent extends Intent {
  const _PrevIntent();
}

class _CloseIntent extends Intent {
  const _CloseIntent();
}

enum _SlideKind { cover, concept, example, recap }

class _Slide {
  const _Slide({
    required this.kind,
    this.title = '',
    this.body = '',
    this.english = '',
    this.chinese = '',
    this.bullets = const <String>[],
    this.footnote = '',
    this.chapterLabel = '',
    this.sectionLabel = '',
    this.sectionIndex = -1,
    this.isSectionStart = false,
    this.pageInSection = 0,
    this.pagesInSection = 0,
  });

  final _SlideKind kind;
  final String title;
  final String body;
  final String english;
  final String chinese;
  final List<String> bullets;
  final String footnote;
  final String chapterLabel;
  final String sectionLabel;
  final int sectionIndex;
  final bool isSectionStart;
  final int pageInSection;
  final int pagesInSection;
}

class _DeckHeader extends StatelessWidget {
  const _DeckHeader({
    required this.index,
    required this.total,
    required this.sectionLabel,
    required this.onClose,
  });

  final int index;
  final int total;
  final String sectionLabel;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 8, 0),
      child: Row(
        children: <Widget>[
          Text(
            sectionLabel.isEmpty ? '本章课件' : sectionLabel,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: isDark ? Colors.white70 : Colors.black54,
            ),
          ),
          const Spacer(),
          Text(
            '${index + 1} / $total',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: isDark ? Colors.white70 : Colors.black54,
            ),
          ),
          IconButton(
            onPressed: onClose,
            icon: Icon(
              Icons.close_rounded,
              color: isDark ? Colors.white70 : Colors.black54,
            ),
          ),
        ],
      ),
    );
  }
}

class _DeckFooter extends StatelessWidget {
  const _DeckFooter({
    required this.canBack,
    required this.canNext,
    required this.isLast,
    required this.onBack,
    required this.onNext,
    required this.onFinish,
  });

  final bool canBack;
  final bool canNext;
  final bool isLast;
  final VoidCallback onBack;
  final VoidCallback onNext;
  final VoidCallback onFinish;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
      child: Row(
        children: <Widget>[
          OutlinedButton.icon(
            onPressed: canBack ? onBack : null,
            icon: const Icon(Icons.arrow_back_rounded, size: 18),
            label: const Text('上一页'),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              '左右滑动 / 方向键翻页',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).brightness == Brightness.dark
                    ? Colors.white38
                    : Colors.black38,
              ),
            ),
          ),
          const SizedBox(width: 12),
          FilledButton.icon(
            onPressed: isLast ? onFinish : (canNext ? onNext : null),
            icon: Icon(
              isLast ? Icons.check_rounded : Icons.arrow_forward_rounded,
              size: 18,
            ),
            label: Text(isLast ? '学完' : '下一页'),
          ),
        ],
      ),
    );
  }
}

class _SlideView extends StatelessWidget {
  const _SlideView({
    required this.slide,
    required this.cardColor,
    required this.total,
    required this.pageIndex,
  });

  final _Slide slide;
  final Color cardColor;
  final int total;
  final int pageIndex;

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color titleColor = isDark ? Colors.white : const Color(0xFF1A1C18);
    final Color bodyColor =
        isDark ? const Color(0xFFD9DDD2) : const Color(0xFF3C4038);
    final Color accent = isDark
        ? const Color(0xFFB7D96A)
        : const Color(0xFF6E9A1F);

    return Container(
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(22),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.05),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(28, 26, 28, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (slide.chapterLabel.isNotEmpty)
            Text(
              slide.chapterLabel,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.2,
                color: accent,
              ),
            ),
          if (slide.chapterLabel.isNotEmpty) const SizedBox(height: 10),
          Expanded(
            child: _buildContent(context, titleColor, bodyColor, accent),
          ),
          if (slide.footnote.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Text(
                slide.footnote,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.4,
                  color: bodyColor.withValues(alpha: 0.7),
                ),
              ),
            ),
          const SizedBox(height: 6),
          Text(
            '${pageIndex + 1}',
            style: TextStyle(
              fontSize: 12,
              color: bodyColor.withValues(alpha: 0.35),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildContent(
    BuildContext context,
    Color titleColor,
    Color bodyColor,
    Color accent,
  ) {
    switch (slide.kind) {
      case _SlideKind.cover:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Spacer(flex: 2),
            _FitText(
              text: slide.title,
              maxFontSize: 40,
              minFontSize: 26,
              weight: FontWeight.w900,
              height: 1.25,
              color: titleColor,
            ),
            const SizedBox(height: 18),
            if (slide.body.trim().isNotEmpty)
              _FitText(
                text: slide.body,
                maxFontSize: 22,
                minFontSize: 16,
                height: 1.6,
                color: bodyColor,
              ),
            const Spacer(flex: 3),
          ],
        );
      case _SlideKind.concept:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            _FitText(
              text: slide.title,
              maxFontSize: 32,
              minFontSize: 22,
              weight: FontWeight.w900,
              height: 1.3,
              color: titleColor,
            ),
            if (slide.pagesInSection > 1)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '${slide.pageInSection} / ${slide.pagesInSection}',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: accent,
                  ),
                ),
              ),
            const SizedBox(height: 20),
            Expanded(
              child: Align(
                alignment: Alignment.topLeft,
                child: _FitText(
                  text: slide.body,
                  maxFontSize: 24,
                  minFontSize: 17,
                  height: 1.75,
                  color: bodyColor,
                ),
              ),
            ),
          ],
        );
      case _SlideKind.example:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              slide.title,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: accent,
              ),
            ),
            const SizedBox(height: 18),
            Expanded(
              child: Align(
                alignment: Alignment.topLeft,
                child: _FitText(
                  text: slide.english,
                  maxFontSize: 28,
                  minFontSize: 18,
                  weight: FontWeight.w800,
                  height: 1.55,
                  color: titleColor,
                ),
              ),
            ),
            if (slide.chinese.trim().isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  slide.chinese,
                  style: TextStyle(fontSize: 18, height: 1.5, color: bodyColor),
                ),
              ),
          ],
        );
      case _SlideKind.recap:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            _FitText(
              text: slide.title,
              maxFontSize: 32,
              minFontSize: 22,
              weight: FontWeight.w900,
              height: 1.3,
              color: titleColor,
            ),
            const SizedBox(height: 18),
            Expanded(
              child: ListView.builder(
                physics: const NeverScrollableScrollPhysics(),
                itemCount: slide.bullets.length,
                itemBuilder: (BuildContext context, int i) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '${i + 1}.',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: accent,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          slide.bullets[i],
                          style: TextStyle(
                            fontSize: 20,
                            height: 1.5,
                            color: bodyColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
    }
  }
}

/// 固定版面里的自适应字号：从 [maxFontSize] 往下试，直到这段文字能完整放进
/// 给定高度；到 [minFontSize] 仍放不下就按最小字号显示（内容已经在建页时拆过）。
class _FitText extends StatelessWidget {
  const _FitText({
    required this.text,
    required this.maxFontSize,
    required this.minFontSize,
    required this.height,
    required this.color,
    this.weight = FontWeight.w500,
  });

  final String text;
  final double maxFontSize;
  final double minFontSize;
  final double height;
  final Color color;
  final FontWeight weight;

  @override
  Widget build(BuildContext context) {
    final TextStyle base = TextStyle(
      fontSize: maxFontSize,
      height: height,
      fontWeight: weight,
      color: color,
    );
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double maxWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width - 56;
        final double maxHeight = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : double.infinity;

        double size = maxFontSize;
        if (maxHeight.isFinite) {
          while (size > minFontSize) {
            final TextPainter painter = TextPainter(
              text: TextSpan(text: text, style: base.copyWith(fontSize: size)),
              textDirection: TextDirection.ltr,
              textAlign: TextAlign.left,
            )..layout(maxWidth: maxWidth);
            final bool fits = painter.height <= maxHeight;
            painter.dispose();
            if (fits) break;
            size -= 1;
          }
        }
        return Text(
          text,
          style: base.copyWith(fontSize: size.clamp(minFontSize, maxFontSize)),
        );
      },
    );
  }
}
