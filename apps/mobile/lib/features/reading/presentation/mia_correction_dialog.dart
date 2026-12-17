import 'package:flutter/material.dart';
import '../../exam/data/exam_error_book_store.dart';

/// Highlight the span between the shared prefix and suffix, including insertions.
TextSpan correctionSpan(String text, String other, Color color) {
  final List<String> a = text.trim().split(RegExp(r'\s+'));
  final List<String> b = other.trim().split(RegExp(r'\s+'));
  int first = 0, tail = 0;
  while (first < a.length && first < b.length && a[first] == b[first]) {
    first++;
  }
  while (tail < a.length - first &&
      tail < b.length - first &&
      a[a.length - 1 - tail] == b[b.length - 1 - tail]) {
    tail++;
  }
  return TextSpan(
    children: [
      for (int i = 0; i < a.length; i++)
        TextSpan(
          text: '${i == 0 ? "" : " "}${a[i]}',
          style: i >= first && i < a.length - tail
              ? TextStyle(
                  color: color,
                  fontWeight: FontWeight.w900,
                  decoration: TextDecoration.underline,
                  decorationColor: color,
                )
              : null,
        ),
    ],
  );
}

Future<void> showMiaCorrection(
  BuildContext context,
  ExamErrorItem item, {
  required bool saved,
}) async {
  await showDialog<void>(
    context: context,
    builder: (sheet) {
      Widget row(String label, String text, String other, Color color) =>
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(color: color, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                Text.rich(
                  correctionSpan(text, other, color),
                  style: const TextStyle(fontSize: 17, height: 1.4),
                ),
              ],
            ),
          );
      final bool dark = Theme.of(sheet).brightness == Brightness.dark;
      return AlertDialog(
        scrollable: true,
        title: const Text('这一处，换个说法'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            row(
              '你的回答',
              item.wrongAnswer,
              item.correctAnswer,
              dark ? Colors.redAccent.shade100 : Colors.red.shade800,
            ),
            row(
              '正确表达',
              item.correctAnswer,
              item.wrongAnswer,
              dark ? Colors.tealAccent : Colors.teal.shade800,
            ),
            if (item.note.isNotEmpty)
              Text(item.note, style: const TextStyle(height: 1.5)),
            const Divider(height: 26),
            Text(saved ? '✓ 已自动收藏到错题本' : '保存未完成，可点回答手动收藏'),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(sheet),
            child: const Text('明白了，继续'),
          ),
        ],
      );
    },
  );
}
