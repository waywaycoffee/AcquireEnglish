import 'package:common_learn_english/features/shared/presentation/book_paginator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 阅读器分页：长文必须能快速切页，且分片入口 nextPageEnd 与整本 ranges 结果一致。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const TextStyle style = TextStyle(
    fontSize: 18,
    height: 1.6,
    fontFamily: 'Georgia',
  );
  const double width = 360;
  const double height = 620;

  String buildSample(int paragraphs) {
    final StringBuffer buffer = StringBuffer();
    for (int i = 0; i < paragraphs; i++) {
      buffer.writeln(
        'Paragraph $i. The quick brown fox jumps over the lazy dog while the '
        'candle flickers on the wooden table beside the window.\n',
      );
    }
    return buffer.toString();
  }

  test('nextPageEnd 与 ranges 切出的页边界一致', () {
    final String text = buildSample(120);
    final List<TextRange> ranges = BookPaginator.ranges(
      text: text,
      style: style,
      maxWidth: width,
      maxHeight: height,
    );
    expect(ranges.length, greaterThan(1));

    final List<int> ends = <int>[];
    int start = 0;
    while (start < text.length) {
      final int end = BookPaginator.nextPageEnd(
        text,
        start,
        style: style,
        maxWidth: width,
        maxHeight: height,
      );
      expect(end, greaterThan(start));
      ends.add(end);
      start = end;
    }
    expect(ends.length, ranges.length);
    for (int i = 0; i < ranges.length; i++) {
      expect(ends[i], ranges[i].end, reason: '第 $i 页结束位置不一致');
    }
  });

  test('长文整本切页不再退化成秒级阻塞', () {
    // 约 6 万字符，接近一本长篇小说的量级。
    final String text = buildSample(500);
    final Stopwatch watch = Stopwatch()..start();
    final List<TextRange> ranges = BookPaginator.ranges(
      text: text,
      style: style,
      maxWidth: width,
      maxHeight: height,
    );
    watch.stop();
    expect(ranges, isNotEmpty);
    // 逐页只测量「一页量级」的文本，成本应与页数线性相关而非随全文平方增长。
    expect(
      watch.elapsedMilliseconds,
      lessThan(4000),
      reason: '整本切页耗时 ${watch.elapsedMilliseconds}ms，疑似搜索窗口未收敛',
    );
  });
}