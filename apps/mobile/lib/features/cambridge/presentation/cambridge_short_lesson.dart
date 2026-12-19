import 'package:flutter/material.dart';

import '../../daily_path/domain/guided_plan.dart';
import '../domain/cambridge_mock.dart';

class CambridgeShortLesson extends StatefulWidget {
  const CambridgeShortLesson(this.paper, {this.onMissed, super.key});
  final MockPaper paper;
  final ValueChanged<List<int>>? onMissed;
  @override
  State<CambridgeShortLesson> createState() => _QuizState();
}

class _QuizState extends State<CambridgeShortLesson> {
  late final List<MockItem> items = widget.paper.items
      .where((MockItem q) => !q.listening)
      .toList();
  int index = 0;
  int right = 0;
  int? chosen;
  final List<int> missed = <int>[];
  @override
  Widget build(BuildContext context) {
    final MockItem q = items[index];
    return Scaffold(
      appBar: AppBar(title: Text('短练习 · ${index + 1}/${items.length}')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: <Widget>[
          Text(q.prompt, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 16),
          for (final (int i, String option) in q.options.indexed)
            Card(
              child: ListTile(
                title: Text(option),
                trailing: chosen == null
                    ? null
                    : i == q.key
                    ? const Icon(Icons.check_circle, color: Colors.green)
                    : chosen == i
                    ? const Icon(Icons.cancel, color: Colors.red)
                    : null,
                onTap: chosen != null
                    ? null
                    : () => setState(() {
                        chosen = i;
                        if (i == q.key) {
                          right++;
                        } else {
                          missed.add(index);
                        }
                      }),
              ),
            ),
          if (chosen != null) ...<Widget>[
            const SizedBox(height: 12),
            Text(q.reason),
            FilledButton(
              onPressed: () {
                if (index + 1 == items.length) {
                  widget.onMissed?.call(missed);
                  Navigator.pop(
                    context,
                    PartScore(right, items.length, items.length),
                  );
                } else {
                  setState(() {
                    index++;
                    chosen = null;
                  });
                }
              },
              child: Text(index + 1 == items.length ? '完成并返回' : '下一题'),
            ),
          ],
        ],
      ),
    );
  }
}
