import 'package:flutter/material.dart';

import '../../../shared/presentation/pad/app_design_tokens.dart';
import 'tap_page_image.dart';
import '../../domain/tap_picture_book.dart' show TapPictureWord;

/// Reader metadata stays on device, separate from the conversation sent to ASR.
class CompanionPage {
  const CompanionPage({
    required this.title,
    required this.number,
    required this.total,
    this.imageUrl = '',
    this.unit = '页',
    this.words = const [],
  });
  final String title;
  final int number;
  final int total;
  final String imageUrl;
  final String unit;
  final List<TapPictureWord> words;

  bool get hasPicture {
    final url = Uri.tryParse(imageUrl);
    return url != null &&
        url.host.isNotEmpty &&
        (url.scheme == 'https' || url.scheme == 'http');
  }
}

/// The reader owns the book position. The expanded view only reports browsing.
@immutable
class CompanionBook {
  const CompanionBook({
    required this.index,
    required this.length,
    required this.pageAt,
    required this.textAt,
    required this.onPageChanged,
    this.isCreditsPage,
  });

  final int index;
  final int length;
  final CompanionPage Function(int) pageAt;
  final Future<String> Function(int) textAt;
  final ValueChanged<int> onPageChanged;

  /// Unknown pages, including illustrations, stay navigable. Never start OCR
  /// for other pages just to find out if the current one ends the story.
  final bool Function(int)? isCreditsPage;

  int? storyPageFrom(int from, {bool backwards = false}) {
    for (int i = from; i >= 0 && i < length; i += backwards ? -1 : 1) {
      if (isCreditsPage?.call(i) != true) return i;
    }
    return null;
  }
}

class CompanionPagePreview extends StatelessWidget {
  const CompanionPagePreview({
    super.key,
    this.page,
    required this.text,
    required this.onOpen,
    this.highlight,
  });
  final CompanionPage? page;
  final String text;
  final VoidCallback onOpen;
  final String? highlight;

  @override
  Widget build(BuildContext context) {
    final picture = page?.hasPicture == true;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Semantics(
      button: true,
      label: '打开原文',
      child: GestureDetector(
        onTap: onOpen,
        child: Transform.rotate(
          angle: .045,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: dark && !picture ? const Color(0xff243d45) : Colors.white,
              borderRadius: BorderRadius.circular(15),
              boxShadow: const [
                BoxShadow(
                  offset: Offset(0, 8),
                  blurRadius: 15,
                  color: Color(0x231e6960),
                ),
                BoxShadow(offset: Offset(0, 4), color: Color(0xffd4e3d9)),
              ],
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Padding(
                  padding: EdgeInsets.all(picture ? 7 : 14),
                  child: picture
                      ? ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: _MarkedPage(
                            key: ValueKey(page!.imageUrl),
                            page: page!,
                            highlight: highlight,
                          ),
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.auto_stories_rounded,
                              size: 21,
                              color: dark
                                  ? const Color(0xff8be3d0)
                                  : const Color(0xff0c7c70),
                            ),
                            const SizedBox(height: 6),
                            Expanded(
                              child: ClipRect(
                                child: Text(
                                  text,
                                  maxLines: 5,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'serif',
                                    fontSize: 15,
                                    height: 1.38,
                                    color: dark
                                        ? Colors.white
                                        : const Color(0xff223c40),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                ),
                const Positioned(
                  top: -5,
                  right: 12,
                  child: Icon(
                    Icons.bookmark_rounded,
                    color: Color(0xffffb647),
                    size: 26,
                    shadows: [Shadow(color: Color(0x19000000), blurRadius: 4)],
                  ),
                ),
                Positioned(
                  bottom: 6,
                  right: 6,
                  child: Container(
                    padding: const EdgeInsets.all(5),
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: Color(0xffe1f6f0),
                    ),
                    child: const Icon(
                      Icons.open_in_full_rounded,
                      size: 15,
                      color: Color(0xff146b62),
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

Future<void> showCompanionPage(
  BuildContext context, {
  required String source,
  required String text,
  CompanionPage? page,
  CompanionBook? book,
  ValueChanged<int>? onIndexChanged,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    enableDrag: false,
    backgroundColor: AppDesignTokens.appWhite,
    builder: (BuildContext context) => _PageSheet(
      source: source,
      text: text,
      page: page,
      book: book != null && book.length > 0 ? book : null,
      onIndexChanged: onIndexChanged,
    ),
  );
}

class _PageSheet extends StatefulWidget {
  const _PageSheet({
    required this.source,
    required this.text,
    required this.page,
    required this.book,
    required this.onIndexChanged,
  });

  final String source;
  final String text;
  final CompanionPage? page;
  final CompanionBook? book;
  final ValueChanged<int>? onIndexChanged;

  @override
  State<_PageSheet> createState() => _PageSheetState();
}

class _PageSheetState extends State<_PageSheet> {
  late final int _initial =
      widget.book?.index.clamp(0, widget.book!.length - 1) ?? 0;
  late int _index = _initial;
  late final PageController _pages = PageController(initialPage: _initial);
  final Map<int, Future<String>> _texts = <int, Future<String>>{};
  bool _zoomed = false;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _turn(int target) {
    if (MediaQuery.disableAnimationsOf(context)) {
      _pages.jumpToPage(target);
    } else {
      _pages.animateToPage(
        target,
        duration: const Duration(milliseconds: 210),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _changed(int index) {
    if (index == _index) return;
    setState(() {
      _index = index;
      _zoomed = false;
    });
    widget.onIndexChanged?.call(index);
  }

  Widget _bodyText(int index) {
    Widget paragraph(String value) => SelectableText(
      value,
      style: TextStyle(
        fontSize: 19,
        height: 1.55,
        color: AppDesignTokens.textPrimary,
      ),
    );
    if (index == _initial) return paragraph(widget.text);
    return FutureBuilder<String>(
      future: _texts.putIfAbsent(
        index,
        () => Future<String>.sync(() => widget.book!.textAt(index)),
      ),
      builder: (BuildContext context, AsyncSnapshot<String> snapshot) {
        if (snapshot.hasError) {
          return TextButton.icon(
            onPressed: () => setState(() {
              _texts.remove(index);
            }),
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('重新加载原文'),
          );
        }
        if (!snapshot.hasData) return const LinearProgressIndicator();
        return paragraph(snapshot.requireData);
      },
    );
  }

  Widget _content(int index, double height) {
    final CompanionPage? page = widget.book?.pageAt(index) ?? widget.page;
    return SingleChildScrollView(
      key: ValueKey<int>(index),
      primary: false,
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (page != null && page.hasPicture) ...<Widget>[
            SizedBox(
              height: height,
              child: _PagePicture(
                url: page.imageUrl,
                onZoom: (bool zoomed) {
                  if (index == _index && _zoomed != zoomed) {
                    setState(() => _zoomed = zoomed);
                  }
                },
              ),
            ),
            const SizedBox(height: 14),
          ],
          _bodyText(index),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final CompanionBook? book = widget.book;
    final CompanionPage? page = book?.pageAt(_index) ?? widget.page;
    final bool paged = book != null && book.length > 1;
    final double height = MediaQuery.sizeOf(context).height;
    final String title = paged && page!.title.isNotEmpty
        ? page.title
        : widget.source;
    final ButtonStyle navigation = IconButton.styleFrom(
      minimumSize: const Size(56, 48),
      foregroundColor: AppDesignTokens.brandTeal,
      backgroundColor: AppDesignTokens.selectedSurface,
    );
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: height * (paged || (page?.hasPicture ?? false) ? .92 : .8),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.only(left: 22, right: 6),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      title,
                      maxLines: paged ? 1 : 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: AppDesignTokens.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭原文',
                    onPressed: () => Navigator.pop(context),
                    icon: Icon(
                      Icons.close_rounded,
                      color: AppDesignTokens.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
            if (!paged)
              Flexible(child: _content(_initial, height * .68))
            else ...<Widget>[
              Expanded(
                child: LayoutBuilder(
                  builder: (BuildContext context, BoxConstraints constraints) =>
                      PageView.builder(
                        controller: _pages,
                        itemCount: book.length,
                        onPageChanged: _changed,
                        physics: _zoomed
                            ? const NeverScrollableScrollPhysics()
                            : null,
                        itemBuilder: (BuildContext context, int index) =>
                            _content(index, constraints.maxHeight * .81),
                      ),
                ),
              ),
              Divider(height: 1, color: AppDesignTokens.borderGray),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    IconButton.filledTonal(
                      style: navigation,
                      tooltip: '上一页',
                      onPressed: _index > 0 ? () => _turn(_index - 1) : null,
                      icon: const Icon(Icons.chevron_left_rounded),
                    ),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '${page!.number} / ${page.total > 0 ? page.total : book.length} 页',
                          style: TextStyle(
                            fontSize: 16,
                            color: AppDesignTokens.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    IconButton.filledTonal(
                      style: navigation,
                      tooltip: '下一页',
                      onPressed: _index < book.length - 1
                          ? () => _turn(_index + 1)
                          : null,
                      icon: const Icon(Icons.chevron_right_rounded),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PagePicture extends StatefulWidget {
  const _PagePicture({required this.url, required this.onZoom});

  final String url;
  final ValueChanged<bool> onZoom;

  @override
  State<_PagePicture> createState() => _PagePictureState();
}

class _PagePictureState extends State<_PagePicture> {
  final TransformationController _transform = TransformationController();

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => InteractiveViewer(
    transformationController: _transform,
    maxScale: 4,
    onInteractionUpdate: (ScaleUpdateDetails details) =>
        widget.onZoom(_transform.value.getMaxScaleOnAxis() > 1.01),
    child: TapPageImage(
      url: widget.url,
      fit: BoxFit.contain,
      backgroundColor: AppDesignTokens.appWhite,
    ),
  );
}

/// Highlight a verified token using the very same image dimensions as the reader.
/// No approximate object positions are inferred from language-model output.
class _MarkedPage extends StatefulWidget {
  const _MarkedPage({super.key, required this.page, this.highlight});
  final CompanionPage page;
  final String? highlight;
  @override
  State<_MarkedPage> createState() => _MarkedPageState();
}

class _MarkedPageState extends State<_MarkedPage> {
  double? aspect;
  @override
  Widget build(BuildContext context) {
    final target = widget.highlight?.trim().toLowerCase();
    final match = target == null || target.isEmpty
        ? null
        : widget.page.words
              .where(
                (w) =>
                    w.text.toLowerCase().replaceAll(
                      RegExp(r"^[^a-z]+|[^a-z]+$"),
                      '',
                    ) ==
                    target,
              )
              .firstOrNull;
    final b = match?.box;
    return Stack(
      fit: StackFit.expand,
      children: [
        TapPageImage(
          url: widget.page.imageUrl,
          fit: BoxFit.contain,
          backgroundColor: Colors.white,
          onAspect: (v) {
            if (v == aspect || !v.isFinite || v <= 0) return;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) setState(() => aspect = v);
            });
          },
        ),
        if (aspect != null &&
            b != null &&
            b.x >= 0 &&
            b.y >= 0 &&
            b.w > 0 &&
            b.h > 0 &&
            b.x + b.w <= 1.001 &&
            b.y + b.h <= 1.001)
          IgnorePointer(
            child: Center(
              child: AspectRatio(
                aspectRatio: aspect!,
                child: LayoutBuilder(
                  builder: (_, c) {
                    final x = b.x * c.maxWidth,
                        y = b.y * c.maxHeight,
                        w = b.w * c.maxWidth,
                        h = b.h * c.maxHeight;
                    return Stack(
                      children: [
                        Positioned(
                          left: x - 3,
                          top: y - 2,
                          width: w + 6,
                          height: h + 5,
                          child: TweenAnimationBuilder<double>(
                            key: ValueKey(target),
                            tween: Tween(begin: 0, end: 1),
                            duration: MediaQuery.disableAnimationsOf(context)
                                ? Duration.zero
                                : const Duration(milliseconds: 320),
                            builder: (_, v, child) =>
                                Opacity(opacity: v, child: child),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: const Color(0x33ffc400),
                                border: Border.all(
                                  color: const Color(0xffa037cc),
                                  width: 1.4,
                                ),
                                borderRadius: BorderRadius.circular(18),
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          left: x,
                          top: y + h + 1,
                          width: w,
                          height: 2,
                          child: const ColoredBox(color: Color(0xffa037cc)),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
      ],
    );
  }
}
