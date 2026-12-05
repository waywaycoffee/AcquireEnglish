import 'package:flutter/material.dart';

/// Teaching cards use a small inline format: emphasis, mistakes and examples.
/// Preserve selectable prose/newlines while keeping formatting markers offscreen.
class GrammarLessonText extends StatelessWidget {
  const GrammarLessonText(this.text, {super.key, this.style});
  final String text;
  final TextStyle? style;
  static final RegExp _marks = RegExp(r'(\*\*|~~|`)([\s\S]+?)\1');

  @override
  Widget build(BuildContext context) {
    final List<InlineSpan> spans = <InlineSpan>[];
    int offset = 0;
    for (final RegExpMatch match in _marks.allMatches(text)) {
      if (match.start > offset) {
        spans.add(TextSpan(text: text.substring(offset, match.start)));
      }
      spans.add(
        TextSpan(
          text: match.group(2),
          style: switch (match.group(1)) {
            '**' => const TextStyle(fontWeight: FontWeight.w800),
            '~~' => const TextStyle(decoration: TextDecoration.lineThrough),
            _ => const TextStyle(fontFamily: 'monospace'),
          },
        ),
      );
      offset = match.end;
    }
    if (offset < text.length) spans.add(TextSpan(text: text.substring(offset)));
    return Text.rich(TextSpan(children: spans), style: style);
  }
}
