import 'package:flutter/material.dart';
import '../../data/grammar_level_models.dart';
import 'grammar_board.dart';
import 'grammar_lesson_text.dart';
import 'grammar_teacher.dart';
import '../../../shared/presentation/learning_motion.dart';

class GrammarClassroom extends StatefulWidget {
  const GrammarClassroom({
    super.key,
    required this.detail,
    required this.busy,
    required this.onDone,
  });
  final GrammarLevelDetail detail;
  final bool busy;
  final Future<void> Function() onDone;

  @override
  State<GrammarClassroom> createState() => _GrammarClassroomState();
}

class _GrammarClassroomState extends State<GrammarClassroom> {
  int index = 0;
  bool challenge = false;
  bool taught = false;
  bool finishedLecture = false;
  String? choice;

  @override
  Widget build(BuildContext context) {
    final cards = widget.detail.teachCards;
    final card = cards.isEmpty ? null : cards[index];
    final examples =
        card?.examples
            .where((e) => e.en.trim().isNotEmpty && e.zh.trim().isNotEmpty)
            .toList() ??
        <({String en, String zh})>[];
    final target = examples.isEmpty ? null : examples.last;
    final options = examples.map((e) => e.en).toSet().toList()..sort();
    final canQuiz =
        options.length > 1 &&
        examples.where((e) => e.zh == target?.zh).length == 1;
    final won = challenge && choice == target?.en;
    final last = index + 1 >= cards.length;
    final colors = Theme.of(context).colorScheme;
    final count = cards.isEmpty ? 1 : cards.length;
    final ready = challenge ? won || !canQuiz : taught || cards.isEmpty;
    final startQuiz =
        !challenge && (last || finishedLecture) && cards.isNotEmpty;
    return SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
            child: Row(
              children: [
                Icon(
                  won ? Icons.stars_rounded : Icons.flag_rounded,
                  color: colors.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  '第 ${index + 1} / $count 站 · ${challenge ? "随堂挑战" : "课堂讲解"}',
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: LinearProgressIndicator(
                    value:
                        (index +
                            (won
                                ? 1
                                : challenge
                                ? 0.75
                                : 0.25)) /
                        count,
                    minHeight: 8,
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ],
            ),
          ),
          if (!challenge && card != null)
            GrammarTeacher(
              key: ValueKey(index),
              script: [
                card.title,
                card.bodyMd,
                if (examples.isNotEmpty)
                  '比如，${examples.first.en} ${examples.first.zh}',
              ].join('。'),
              onFinished: () {
                if (mounted) setState(() => taught = true);
              },
            ),
          Expanded(
            child: card != null && (!challenge || !canQuiz)
                ? GrammarBoard(
                    key: ValueKey(index),
                    busy: widget.busy,
                    card: card,
                  )
                : LessonSwap(
                    child: ListView(
                      key: ValueKey((index, challenge)),
                      padding: const EdgeInsets.all(20),
                      children: [
                        Text(
                          card?.title ?? widget.detail.pointTitle,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 16),
                        if (card == null)
                          GrammarLessonText(widget.detail.summary)
                        else ...[
                          Text(
                            '哪一句能表达下面的意思？',
                            style: Theme.of(
                              context,
                            ).textTheme.titleMedium?.copyWith(fontSize: 18),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            child: Text(
                              target!.zh,
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                          ),
                          for (final en in options)
                            Card(
                              color: choice != en
                                  ? null
                                  : won
                                  ? colors.primaryContainer
                                  : colors.errorContainer,
                              child: ListTile(
                                title: Text(
                                  en,
                                  style: const TextStyle(
                                    fontSize: 20,
                                    height: 1.4,
                                  ),
                                ),
                                trailing: choice != en
                                    ? null
                                    : Icon(
                                        won
                                            ? Icons.check_circle
                                            : Icons.refresh,
                                      ),
                                onTap: won
                                    ? null
                                    : () => setState(() => choice = en),
                              ),
                            ),
                          if (choice != null) ...[
                            const SizedBox(height: 12),
                            AnimatedSwitcher(
                              duration: LearningMotion.feedback.of(context),
                              child: Text(
                                won ? '答对了！这一站完成啦！' : '再想一想，可以换个答案。',
                                key: ValueKey(won),
                                style: Theme.of(
                                  context,
                                ).textTheme.titleMedium?.copyWith(fontSize: 18),
                              ),
                            ),
                            if (card.pitfall?.isNotEmpty == true)
                              GrammarLessonText(
                                card.pitfall!,
                                style: TextStyle(
                                  color: colors.onSurface,
                                  height: 1.5,
                                ),
                              ),
                            if (!won)
                              TextButton(
                                onPressed: () => setState(() {
                                  taught = false;
                                  challenge = false;
                                  choice = null;
                                }),
                                child: const Text('回看讲解'),
                              ),
                          ],
                        ],
                      ],
                    ),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: SizedBox(
              width: double.infinity,
              height: 52,
              child: FilledButton(
                onPressed: widget.busy || !ready
                    ? null
                    : () {
                        if (!startQuiz && last) {
                          widget.onDone();
                          return;
                        }
                        setState(() {
                          if (startQuiz) {
                            if (!finishedLecture) index = 0;
                            finishedLecture = true;
                            challenge = true;
                          } else {
                            index++;
                          }
                          taught = false;
                          choice = null;
                        });
                      },
                child: Text(
                  widget.busy
                      ? '正在解锁…'
                      : startQuiz
                      ? '开始随堂挑战'
                      : last
                      ? '学会了，去练习'
                      : '前往下一站',
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
