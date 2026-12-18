part of 'reading_companion_screen.dart';

/// Retained only while this lesson is mounted. Never put previous cards in the
/// next tutor request; the learner can still revisit and save any bubble.
class DailyClassLog {
  bool hideChat = false;
  final _cards = <String, List<_ChatMsg>>{};
  List<_ChatMsg> get _all => _cards.values.expand((list) => list).toList();
  String? _origin(_ChatMsg msg) =>
      _cards.entries.where((e) => e.value.contains(msg)).firstOrNull?.key;
  int get turns => _all.where((m) => m.role == 'child').length;
  int get errors => _all.where((m) => m.mistake != null).length;
}

class DailyClassCard {
  const DailyClassCard({
    required this.teaching,
    required this.log,
    required this.clock,
    required this.index,
    required this.total,
    required this.saving,
    required this.notice,
    required this.finish,
    required this.skip,
    required this.rate,
  });
  final DailyTeaching teaching;
  final DailyClassLog log;
  final TutorLessonClock clock;
  final int index, total;
  final bool saving;
  final String? notice;
  final VoidCallback finish, skip;
  final ValueChanged<fsrs.Rating> rate;
}

class _DailyBoard extends StatelessWidget {
  const _DailyBoard({
    required this.card,
    required this.blocked,
    required this.hint,
    required this.reveal,
    required this.listen,
    required this.advance,
    required this.zoom,
    required this.toggleZoom,
  });
  final DailyClassCard card;
  final bool blocked, zoom;
  final VoidCallback hint, reveal, listen, toggleZoom;
  final ValueChanged<fsrs.Rating?> advance;
  @override
  Widget build(BuildContext context) {
    final state = card.teaching;
    final item = state.item;
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surface,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          LinearProgressIndicator(
            value: (card.index + 1) / card.total,
            minHeight: 3,
          ),
          Expanded(
            child: ListView(
              key: ValueKey((state.shown, state.hinted, state.finished)),
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 16),
              children: [
                Row(
                  children: [
                    Icon(
                      state.shown
                          ? Icons.record_voice_over_outlined
                          : Icons.psychology_outlined,
                      color: colors.primary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '${item.badge} · ${state.finished
                            ? "回顾"
                            : state.shown
                            ? "换个场景说"
                            : "先试着回忆"}',
                        style: TextStyle(
                          color: colors.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: zoom ? '还原课件' : '放大课件',
                      onPressed: toggleZoom,
                      icon: Icon(zoom ? Icons.zoom_out : Icons.zoom_in),
                    ),
                  ],
                ),
                if (!state.shown) ...[
                  Text(
                    item.prompt,
                    style: TextStyle(
                      fontSize: zoom ? 28 : 21,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (state.hinted)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(
                        item.hint,
                        style: TextStyle(color: colors.primary),
                      ),
                    ),
                ] else ...[
                  Align(
                    alignment: Alignment.centerLeft,
                    child: InkWell(
                      onTap: blocked ? null : listen,
                      borderRadius: BorderRadius.circular(20),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 240),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          border: Border.all(color: colors.primary, width: 2),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          item.text,
                          style: TextStyle(
                            fontSize: zoom ? 30 : 22,
                            fontWeight: FontWeight.w700,
                            color: colors.primary,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (item.gloss.isNotEmpty) Text(item.gloss),
                  if (item.example.isNotEmpty && !item.correction)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text.rich(
                        TextSpan(
                          children: [
                            for (final w in item.example.split(' '))
                              TextSpan(
                                text: '$w ',
                                style: TextStyle(
                                  decoration:
                                      w.toLowerCase().replaceAll(
                                            RegExp('[^a-z]'),
                                            '',
                                          ) ==
                                          item.text.toLowerCase()
                                      ? TextDecoration.underline
                                      : null,
                                ),
                              ),
                          ],
                        ),
                        style: TextStyle(fontSize: zoom ? 24 : 17),
                      ),
                    ),
                  if (item.correction && item.correctionNote.isNotEmpty)
                    Text(item.correctionNote),
                  if (!state.finished)
                    Text(
                      item.practice,
                      style: TextStyle(color: colors.primary),
                    ),
                  if (state.object != null) Text('实物挑战 · ${state.object}'),
                ],
                if (card.notice != null)
                  Text(card.notice!, style: TextStyle(color: colors.error)),
                Text(
                  item.sourceLabel,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          if (card.saving)
            const LinearProgressIndicator()
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  if (state.shown) ...[
                    IconButton(
                      tooltip: '听老师示范',
                      onPressed: blocked ? null : listen,
                      icon: const Icon(Icons.volume_up_outlined),
                    ),
                    for (final entry in const {
                      fsrs.Rating.again: '忘记了',
                      fsrs.Rating.hard: '困难',
                      fsrs.Rating.good: '记得',
                      fsrs.Rating.easy: '轻松',
                    }.entries)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: FilledButton.tonal(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(52, 40),
                            padding: const EdgeInsets.symmetric(horizontal: 9),
                          ),
                          onPressed: blocked ? null : () => advance(entry.key),
                          child: Text(entry.value),
                        ),
                      ),
                  ] else ...[
                    TextButton(
                      onPressed: blocked ? null : hint,
                      child: Text(state.hinted ? '带我说' : '给我提示'),
                    ),
                    FilledButton(
                      onPressed: blocked ? null : reveal,
                      child: const Text('看答案并练习'),
                    ),
                  ],
                  TextButton(
                    onPressed: blocked ? null : () => advance(null),
                    child: const Text('跳过，不计分'),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
