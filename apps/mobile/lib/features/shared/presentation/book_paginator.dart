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
      // 跳过页首空白，避免新页开头空一行。
      while (start < body.length && _isBlank(body.codeUnitAt(start))) {
        start++;
      }
      if (start >= body.length) break;

      int end = _fitEnd(
        body: body,
        start: start,
        style: style,
        maxWidth: maxWidth,
        maxHeight: maxHeight,
        textScaler: textScaler,
      );
      if (end <= start) end = start + 1;
      if (end < body.length) {
        end = _snapBack(body, start, end);
      }
      out.add(TextRange(start: start, end: end));
      start = end;
    }
    return out.isEmpty ? <TextRange>[TextRange(start: 0, end: body.length)] : out;
  }

  /// 二分：找到「高度不超过一页」的最远位置。
  static int _fitEnd({
    required String body,
    required int start,
    required TextStyle style,
    required double maxWidth,
    required double maxHeight,
    required TextScaler textScaler,
  }) {
    int lo = start + 1;
    int hi = body.length;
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
