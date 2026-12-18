part of 'reading_companion_screen.dart';

/// Retained only while this lesson is mounted. Never put previous cards in the
/// next tutor request; the learner can still revisit and save any bubble.
class DailyClassLog {
  final room = DailyRooms.next();
  bool hideChat = true;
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
    final bus =
        RegExp(
          r'\b(bus|buses|school bus|bus driver)\b',
          caseSensitive: false,
        ).hasMatch(item.passage) ||
        item.text.toLowerCase() == 'driver';
    const green = Color(0xff006e59);
    final accent = colors.brightness == Brightness.dark
        ? const Color(0xff94e7c7)
        : green;
    final title = state.shown ? item.text : item.prompt.split('\n').first;
    final lines = state.shown
        ? item.gloss
        : item.prompt.split('\n').skip(1).join('\n');
    return Material(
      color: colors.surface,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, box) {
          final illustrated = bus && !zoom && box.maxWidth >= 410;
          final size = zoom ? 26.0 : 18.0;
          return Column(
            children: [
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (illustrated)
                      Expanded(
                        flex: 42,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Image.asset(
                              'design/daily_private_assets/school_bus.png',
                              fit: BoxFit.cover,
                              alignment: const Alignment(-.63, 0),
                            ),
                            Positioned(
                              top: 10,
                              left: 10,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xfffffef4),
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: const Text(
                                  '情境练习 · 上学路上',
                                  style: TextStyle(
                                    color: Color(0xff183932),
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    Expanded(
                      flex: 58,
                      child: ListView(
                        key: ValueKey((
                          state.shown,
                          state.hinted,
                          state.finished,
                        )),
                        padding: const EdgeInsets.symmetric(horizontal: 13),
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${item.badge} · ${state.finished
                                      ? "回顾"
                                      : state.shown
                                      ? "换个场景说"
                                      : "先试着回忆"}',
                                  style: TextStyle(
                                    color: accent,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: zoom ? '还原课件' : '放大课件',
                                onPressed: toggleZoom,
                                icon: Icon(
                                  zoom ? Icons.zoom_out : Icons.zoom_in,
                                  size: 20,
                                ),
                                visualDensity: VisualDensity.compact,
                              ),
                            ],
                          ),
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  title,
                                  style: TextStyle(
                                    fontSize: state.shown && title.length < 14
                                        ? size + 10
                                        : size,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              if (state.shown)
                                IconButton(
                                  tooltip: '听老师示范',
                                  onPressed: blocked ? null : listen,
                                  icon: Icon(
                                    Icons.volume_up_outlined,
                                    color: accent,
                                  ),
                                  visualDensity: VisualDensity.compact,
                                ),
                            ],
                          ),
                          if (lines.isNotEmpty)
                            Text(
                              lines,
                              style: TextStyle(
                                fontSize: state.shown ? size - 4 : size,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          if (!state.shown && state.hinted)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(
                                item.hint,
                                style: TextStyle(color: accent),
                              ),
                            ),
                          if (state.shown) ...[
                            if (!item.correction &&
                                item.example.isNotEmpty &&
                                item.example != title)
                              Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: Text(
                                  item.example,
                                  style: TextStyle(
                                    fontSize: size,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            if (item.correction &&
                                item.correctionNote.isNotEmpty)
                              Text(item.correctionNote),
                            const Divider(height: 16),
                            Text(
                              state.finished ? '这次回忆有多难？' : item.practice,
                              style: TextStyle(
                                color: accent,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (state.object != null)
                              Text('实物挑战 · ${state.object}'),
                          ],
                          if (card.notice != null)
                            Text(
                              card.notice!,
                              style: TextStyle(color: colors.error),
                            ),
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Text(
                              item.sourceLabel,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (card.saving)
                const LinearProgressIndicator()
              else
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(6, 0, 6, 4),
                  child: Row(
                    children: [
                      if (state.shown) ...[
                        for (final (grade, label, color) in const [
                          (fsrs.Rating.again, '忘记了', 0xfffbe6de),
                          (fsrs.Rating.hard, '困难', 0xfffaeecf),
                          (fsrs.Rating.good, '记得', 0xffddf3e6),
                          (fsrs.Rating.easy, '轻松', 0xffe2effa),
                        ])
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            child: FilledButton(
                              style: FilledButton.styleFrom(
                                backgroundColor: Color(color),
                                foregroundColor: const Color(0xff143c33),
                                minimumSize: const Size(56, 38),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              onPressed: blocked ? null : () => advance(grade),
                              child: Text(label),
                            ),
                          ),
                      ] else ...[
                        TextButton(
                          onPressed: blocked ? null : hint,
                          child: Text(state.hinted ? '带我说' : '给我提示'),
                        ),
                        FilledButton(
                          style: FilledButton.styleFrom(backgroundColor: green),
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
          );
        },
      ),
    );
  }
}

class _DailyCaption extends StatelessWidget {
  const _DailyCaption({required this.text, required this.zh});
  final String text, zh;
  @override
  Widget build(BuildContext context) {
    if (text.isEmpty) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(9, 26, 9, 10),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x00271a29), Color(0xba452338), Color(0xe6391b32)],
          stops: [0, .45, 1],
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            text,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w600,
              fontSize: 16,
              height: 1.2,
              shadows: [Shadow(blurRadius: 4, color: Colors.black)],
            ),
          ),
          if (zh.isNotEmpty)
            Text(
              zh,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xfffff6f9), fontSize: 13),
            ),
        ],
      ),
    );
  }
}
