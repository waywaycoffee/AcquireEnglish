import 'package:flutter/material.dart';

/// 按**实际渲染高度**切页，而不是按固定字数。
///
/// 固定字数切页在换字号、换屏幕宽度后会失效：字号调大，一页的字会溢出到屏幕外；
/// 调小则一页只剩半屏。这里用 [TextPainter] 先量出「这段文字在目标宽度下的高度」，
/// 再用二分找到刚好填满一页的位置，然后在段落/句子/单词边界回退。
///
/// 调用方只需要在字号、宽度、高度变化时重新调用一次，并把当前阅读位置（字符偏移）
/// 传给 [pageIndexForOffset] 找回对应的新页。
abstract final class BookPaginator {
  /// 返回每页在原文中的字符区间。
  static List<TextRange> ranges({
    required String text,
    required TextStyle style,
    required double maxWidth,
    required double maxHeight,
    TextScaler textScaler = TextScaler.noScaling,
  }) {
    final String body = text.replaceAll('\r\n', '\n');
    if (body.trim().isEmpty || maxWidth <= 0 || maxHeight <= 0) {
      return <TextRange>[TextRange(start: 0, end: body.length)];
    }

    final List<TextRange> out = <TextRange>[];
    int start = 0;
    while (start < body.length) {
      final int end = nextPageEnd(
        body,
        start,
        style: style,
        maxWidth: maxWidth,
        maxHeight: maxHeight,
        textScaler: textScaler,
      );
      out.add(TextRange(start: start, end: end));
      start = end;
    }
    return out.isEmpty ? <TextRange>[TextRange(start: 0, end: body.length)] : out;
  }

  /// 从 [start] 起算出一页的结束偏移，供调用方分片分页（长文不再一次性卡住首帧）。
  ///
  /// 与 [ranges] 的切页结果完全一致，只是把「一页」单独暴露出来。
  static int nextPageEnd(
    String text,
    int start, {
    required TextStyle style,
    required double maxWidth,
    required double maxHeight,
    TextScaler textScaler = TextScaler.noScaling,
  }) {
    final String body = text.replaceAll('\r\n', '\n');
    int from = start.clamp(0, body.length);
    // 跳过页首空白，避免新页开头空一行。
    while (from < body.length && _isBlank(body.codeUnitAt(from))) {
      from++;
    }
    if (from >= body.length) return body.length;
    if (maxWidth <= 0 || maxHeight <= 0) return body.length;

    int end = _fitEnd(
      body: body,
      start: from,
      style: style,
      maxWidth: maxWidth,
      maxHeight: maxHeight,
      textScaler: textScaler,
    );
    if (end <= from) end = from + 1;
    if (end < body.length) end = _snapBack(body, from, end);
    return end;
  }

  /// 按字号/宽度/一页高度估算一页大概能放多少字符，用于收窄二分的搜索窗口。
  ///
  /// 关键作用：长文里若不设窗口，二分会对「半本书那么长的子串」做 TextPainter
  /// 排版，单页成本随全文长度线性上升，整本排版就退化到卡死。
  static int _guessCharsPerPage(
    TextStyle style,
    double maxWidth,
    double maxHeight,
  ) {
    final double fontSize = (style.fontSize ?? 16).clamp(8.0, 72.0);
    final double lineHeight = fontSize * (style.height ?? 1.4);
    final double avgCharWidth = fontSize * 0.52;
    final int lines = (maxHeight / lineHeight).floor().clamp(1, 400);
    final int perLine = (maxWidth / avgCharWidth).ceil().clamp(8, 400);
    // 留 2 倍余量后仍可能不够（窄屏+大段落），所以窗口还能继续倍增。
    return (lines * perLine * 2).clamp(240, 20000);
  }

  /// 二分：找到「高度不超过一页」的最远位置。
  ///
  /// 先用估算窗口收窄范围，再在窗口内二分，避免对超长子串做重复排版。
  static int _fitEnd({
    required String body,
    required int start,
    required TextStyle style,
    required double maxWidth,
    required double maxHeight,
    required TextScaler textScaler,
  }) {
    int hi = start + _guessCharsPerPage(style, maxWidth, maxHeight);
    if (hi > body.length) hi = body.length;

    // 估算窗口装得下就倍增，直到窗口末端超出一页（或到文末）。
    while (hi < body.length) {
      final double h = measureHeight(
        body.substring(start, hi),
        style: style,
        maxWidth: maxWidth,
        textScaler: textScaler,
      );
      if (h > maxHeight) break;
      final int grown = start + (hi - start) * 2;
      hi = grown >= body.length ? body.length : grown;
    }

    int lo = start + 1;
    int best = start + 1;
    while (lo <= hi) {
      final int mid = (lo + hi) >> 1;
      final double h = measureHeight(
        body.substring(start, mid),
        style: style,
        maxWidth: maxWidth,
        textScaler: textScaler,
      );
      if (h <= maxHeight) {
        best = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return best;
  }

  /// 从二分结果往前回退到段落、句子或单词边界，避免把一个词切两半。
  static int _snapBack(String body, int start, int end) {
    final int floor = start + ((end - start) * 0.6).round();

    // 1) 段落边界
    final int para = body.lastIndexOf('\n\n', end);
    if (para > floor) return para + 1;

    // 2) 句子边界
    final RegExp sentence = RegExp(r'[.!?。！？]["”’)]?\s');
    final Iterable<RegExpMatch> sentences =
        sentence.allMatches(body.substring(floor, end));
    if (sentences.isNotEmpty) {
      final RegExpMatch last = sentences.last;
      return floor + last.end;
    }

    // 3) 单词边界
    final int space = body.lastIndexOf(' ', end);
    if (space > floor) return space + 1;

    return end;
  }

  /// 量一段文字在给定宽度下的高度。调用方也可以直接拿来算排版预算。
  static double measureHeight(
    String text, {
    required TextStyle style,
    required double maxWidth,
    TextScaler textScaler = TextScaler.noScaling,
  }) {
    if (text.isEmpty) return 0;
    final TextPainter painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
      maxLines: null,
    )..layout(maxWidth: maxWidth);
    final double height = painter.height;
    painter.dispose();
    return height;
  }

  /// 重新切页后，按字符偏移找回它落在哪一页。
  static int pageIndexForOffset(List<TextRange> ranges, int offset) {
    for (int i = 0; i < ranges.length; i++) {
      if (offset < ranges[i].end) return i;
    }
    return ranges.isEmpty ? 0 : ranges.length - 1;
  }

  static bool _isBlank(int code) =>
      code == 0x20 || code == 0x0A || code == 0x09 || code == 0x0D;
}
